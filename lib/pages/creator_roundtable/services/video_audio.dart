import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../../config/client_assets.dart';
import 'creator_component_installer.dart';
import 'creator_expert_workflow.dart';
import 'creator_runtime_sources.dart';
import 'creator_transcription_runtime.dart';
import 'channels/douyin/douyin_creator_runtime.dart';

enum VideoAudioTrack {
  original('视频原声', 'original'),
  music('背景音乐', 'music'),
  voice('纯人声', 'voice');

  const VideoAudioTrack(this.label, this.id);
  final String label, id;
}

typedef AudioProgress = void Function(String message);

/// One user-initiated export. Keep the separation environment independent of
/// the Douyin adapter and never send local media to the package installer.
class VideoAudioExport {
  VideoAudioExport({Directory? supportDirectory})
      : _support = supportDirectory,
        _runtime = CreatorTranscriptionRuntime(supportDirectory: supportDirectory);

  final Directory? _support;
  final CreatorTranscriptionRuntime _runtime;
  Process? _process;
  bool _cancelled = false;

  void cancel() {
    _cancelled = true;
    _process?.kill();
  }

  void _check() {
    if (_cancelled) throw const CreatorWorkflowException('已取消音频导出');
  }

  Future<int> _run(String command, List<String> args, Directory dir,
      {Map<String, String>? environment,
      void Function(String)? onLine,
      Duration timeout = const Duration(minutes: 15)}) async {
    _check();
    final process =
        await Process.start(command, args, workingDirectory: dir.path, environment: environment);
    _process = process;
    if (_cancelled) process.kill();
    final output = process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .forEach((line) => onLine?.call(line));
    final errors = process.stderr.drain<void>();
    try {
      final code = await process.exitCode.timeout(timeout);
      await Future.wait([output, errors]);
      _check();
      return code;
    } on TimeoutException {
      process.kill();
      await Future.wait([output, errors]);
      throw const CreatorWorkflowException('音频处理超时，请重试。');
    } finally {
      _process = null;
    }
  }

  Future<String> _preparePython(Directory support, AudioProgress progress) async {
    final tools = DouyinCreatorRuntime.toolsDirectory(support);
    final root = Directory('${support.path}/creator-audio');
    await root.create(recursive: true);
    final version = Abi.current() == Abi.macosX64 ? '2.2.2' : '2.8.0';
    final env = '${root.path}/env-$version';
    final python = Platform.isWindows ? '$env/Scripts/python.exe' : '$env/bin/python';
    final marker = File('$env/ready');
    if (await marker.exists() && await File(python).exists()) return python;
    progress('首次使用，正在准备本机音频组件…');
    final uv = await DouyinCreatorRuntime.prepareUv(support, progress);
    final vars = {
      'UV_PYTHON_INSTALL_DIR': '${tools.path}/python',
      'UV_CACHE_DIR': '${root.path}/cache',
      'UV_HTTP_TIMEOUT': '90',
      'UV_NO_MODIFY_PATH': '1',
    };
    if (!await File(python).exists()) {
      for (final mirror in CreatorRuntimeSources.pythonInstallMirrors) {
        final code = await _run(
            uv,
            [
              '--no-config',
              'venv',
              '--no-project',
              '--managed-python',
              '--python',
              CreatorRuntimeSources.pythonVersion,
              env
            ],
            root,
            environment: {...vars, if (mirror != null) 'UV_PYTHON_INSTALL_MIRROR': mirror});
        if (code == 0) break;
      }
    }
    if (!await File(python).exists()) {
      throw const CreatorWorkflowException('无法准备本机运行环境，请检查网络后重试。');
    }
    final indexes = CreatorRuntimeSources.douyinPypiIndexes.reversed;
    for (final index in indexes) {
      progress('首次使用，正在安装音频分离组件…');
      final code = await _run(
          uv,
          [
            '--no-config',
            'pip',
            'install',
            '--only-binary',
            ':all:',
            '--python',
            python,
            '--default-index',
            index,
            'torch==$version',
            'torchaudio==$version',
            'numpy==1.26.4'
          ],
          root,
          environment: vars);
      if (code == 0) {
        final ok = await _run(
            python, ['-I', '-c', 'from torchaudio.models import hdemucs_high; import numpy'], root);
        if (ok != 0) throw const CreatorWorkflowException('本机音频组件加载失败，请检查系统兼容性。');
        await marker.writeAsString(version, flush: true);
        return python;
      }
    }
    throw const CreatorWorkflowException('音频组件安装失败，请检查网络和磁盘空间后重试。');
  }

  Future<void> _separate(Directory dir, String ffmpeg, AudioProgress progress) async {
    final support = _support ?? await getApplicationSupportDirectory();
    final python = await _preparePython(support, progress);
    _check();
    const spec = CreatorRuntimeSources.audioModel;
    final model =
        await CreatorComponentInstaller('creator-audio', supportDirectory: support).prepare(
            label: '分离模型（约 319 MB）',
            url: spec.url,
            digest: spec.digest,
            output: 'hdemucs_high_trained.pt',
            maxBytes: 340 * 1024 * 1024,
            progress: (message) {
              _check();
              progress(message);
            });
    _check();
    final worker = await rootBundle.loadString(ClientAssets.path('assets/tools/separate_audio.py'));
    progress('正在加载本机分离模型…');
    var peaks = <double>[];
    final code = await _run(python, ['-I', '-X', 'utf8', '-c', worker, model], dir,
        timeout: const Duration(hours: 2), onLine: (line) {
      if (line.startsWith('progress ')) progress('正在分离背景音乐与人声 · ${line.substring(9)}%');
      if (line.startsWith('peaks ')) peaks = line.split(' ').skip(1).map(double.parse).toList();
    });
    if (code != 0 || peaks.length != 2 || peaks.any((p) => !p.isFinite)) {
      throw const CreatorWorkflowException('本机音频分离失败，请检查可用内存和磁盘空间。');
    }
    progress('正在保存两条音轨…');
    for (final (i, track) in [VideoAudioTrack.music, VideoAudioTrack.voice].indexed) {
      // Leave headroom while lifting quiet backing music by at most 12 dB.
      final gain =
          math.min(track == VideoAudioTrack.music ? 4.0 : 1.0, .88 / math.max(1e-6, peaks[i]));
      final result = await _run(
          ffmpeg,
          [
            '-nostdin',
            '-v',
            'error',
            '-f',
            'f32le',
            '-ar',
            '44100',
            '-ac',
            '2',
            '-i',
            '${track.id}.f32',
            '-af',
            'volume=$gain',
            '-c:a',
            'aac',
            '-b:a',
            '224k',
            '${track.id}.m4a'
          ],
          dir);
      if (result != 0) throw const CreatorWorkflowException('无法编码音频，请检查可用磁盘空间。');
    }
  }

  Future<Directory> _cache(File video) async {
    final info = await video.stat();
    if (info.type != FileSystemEntityType.file || info.size == 0) {
      throw const CreatorWorkflowException('找不到原视频，请重新获取。');
    }
    final key = sha256.convert(utf8.encode(
        'v1|${video.uri.pathSegments.last}|${info.size}|${info.modified.microsecondsSinceEpoch}'));
    return Directory('${video.parent.path}/audio/$key');
  }

  Future<File?> cached(File video, VideoAudioTrack track) async {
    final dir = await _cache(video);
    final file = File('${dir.path}/${track.id}.m4a');
    return await file.exists() && await file.length() > 0 ? file : null;
  }

  Future<File> extract(File video, VideoAudioTrack track, AudioProgress progress) async {
    _check();
    final hit = await cached(video, track);
    if (hit != null) return hit;
    final cache = await _cache(video);
    await cache.create(recursive: true);
    final ffmpeg = await _runtime.ffmpeg(progress);
    final dir = await cache.createTemp('export-');
    try {
      progress('正在提取视频原声…');
      final input = [
        '-nostdin',
        '-v',
        'error',
        '-y',
        '-protocol_whitelist',
        'file',
        '-format_whitelist',
        'mov,matroska,webm',
        '-i',
        video.absolute.path,
        '-map',
        '0:a:0',
        '-vn',
        '-map_metadata',
        '-1'
      ];
      final raw = track == VideoAudioTrack.original;
      int code = await _run(
          ffmpeg,
          [
            ...input,
            if (raw) ...[
              '-c:a',
              'copy',
              'original.m4a'
            ] else ...[
              '-ac',
              '2',
              '-ar',
              '44100',
              '-f',
              'f32le',
              'mix.f32'
            ]
          ],
          dir);
      if (raw && code != 0) {
        code = await _run(ffmpeg, [...input, '-c:a', 'aac', '-b:a', '224k', 'original.m4a'], dir);
      }
      final decoded = File('${dir.path}/${raw ? 'original.m4a' : 'mix.f32'}');
      if (code != 0 || !await decoded.exists() || await decoded.length() == 0) {
        throw const CreatorWorkflowException('没有可读取的音轨，或无法解码原视频。');
      }
      if (!raw) await _separate(dir, ffmpeg, progress);
      _check();
      if ((await _cache(video)).path != cache.path) {
        throw const CreatorWorkflowException('原视频已更换，请重新导出。');
      }
      for (final item in raw ? [track] : [VideoAudioTrack.music, VideoAudioTrack.voice]) {
        final name = '${item.id}.m4a';
        await File('${dir.path}/$name').rename('${cache.path}/$name');
      }
      return File('${cache.path}/${track.id}.m4a');
    } finally {
      await dir.delete(recursive: true);
    }
  }
}
