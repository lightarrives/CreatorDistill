import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:uuid/uuid.dart';

import 'creator_expert_workflow.dart';
import 'creator_media_transcriber.dart';
import 'channels/xiaohongshu/xhs_session_verifier.dart';
import 'core/creator_work_collector.dart';
import 'core/creator_channel_adapter.dart';
import 'core/creator_platform.dart';
import 'creator_remote_media.dart';
import 'creator_subtitles.dart';
import 'channels/douyin/douyin_channel_adapter.dart';
import 'video_covers.dart';
import 'channels/xiaohongshu/xhs_channel_adapter.dart';

part 'video_insights.dart';

typedef VideoInput = ({List<String> links, int skipped, int duplicates});

VideoInput parseVideoLinks(String input) {
  final text = input.replaceAllMapped(RegExp(r'(https?)\\?:\\?/\\?/'), (m) => '${m[1]}://');
  final seen = <String>{};
  var skipped = 0, duplicates = 0;
  for (final match in RegExp(r'https?://[^\s<>",;，。；、]+').allMatches(text)) {
    try {
      final raw = match[0]!;
      final platform = CreatorPlatform.detectFromText(raw);
      if (platform == CreatorPlatform.xiaohongshu) {
        final normalized = XhsCreatorService.normalizeLink(raw);
        final uri = Uri.parse(normalized);
        if (uri.pathSegments.contains('profile')) {
          skipped++;
          continue;
        }
        if (!seen.add(normalized)) duplicates++;
        continue;
      }
      final uri = Uri.parse(DouyinCreatorService.normalizeLink(raw));
      if (uri.pathSegments.any((p) => p == 'user' || p == 'note')) {
        skipped++;
        continue;
      }
      final link = uri.host == 'www.douyin.com'
          ? 'https://www.douyin.com/video/${uri.pathSegments.where((e) => e.isNotEmpty).last}'
          : uri.toString();
      if (!seen.add(link)) duplicates++;
    } on CreatorChannelException {
      skipped++;
    } on FormatException {
      skipped++;
    }
  }
  return (links: seen.toList(), skipped: skipped, duplicates: duplicates);
}

class VideoTask {
  VideoTask(this.link, this.batch, this.index, {String? key}) : key = key ?? const Uuid().v4();
  final String link, key;
  final int batch, index;
  CreatorPlatform get platform =>
      CreatorPlatform.detectFromText(link) ?? CreatorPlatform.douyin;
  String title = '', author = '', status = '等待解析';
  bool busy = true, needsLogin = false;
  final info = VideoInfo();
  File? video;
  bool get hasVideo => video != null;
  bool musicOnly = false;
  bool promptEcho = false;

  void setTranscript(List<CreatorSubtitle> raw) {
    final clean = raw
        .where((c) => c.text.trim().isNotEmpty && !isCreatorPromptEcho(c.text))
        .toList()
      ..sort((a, b) => a.startMs.compareTo(b.startMs));
    promptEcho = clean.isEmpty && raw.any((c) => isCreatorPromptEcho(c.text));
    musicOnly = clean.isNotEmpty && clean.every((c) => isCreatorMusicMarker(c.text));
    cues = musicOnly ? [] : clean;
  }

  String get resultStatus => complete
      ? '已完成'
      : musicOnly
          ? '仅检测到音乐'
          : promptEcho
              ? '转写异常'
              : '未识别到语音，可重试';
  List<CreatorSubtitle> cues = [];
  String get label {
    final first = title.trim().split(RegExp(r'[\r\n#。！？]')).first.trim();
    if (first.isEmpty) return '视频 ${index + 1}';
    // Douyin's title often contains the whole post after the opening phrase.
    final phrase =
        RegExp(r'^(.{6,30}?)\s+(?=[\u4e00-\u9fff].{6,})', unicode: true).firstMatch(first);
    if (phrase != null) return phrase[1]!;
    return first.characters.length > 30 ? '${first.characters.take(30)}…' : first;
  }

  String get text => cues.map((c) => c.text).join('\n');
  bool get complete => hasVideo && cues.isNotEmpty;
  Map<String, dynamic> toJson() => {
        'link': link,
        'info': info,
        'batch': batch,
        'index': index,
        'title': title,
        'author': author,
        'status': busy ? '上次解析中断，可重试' : status,
        'login': needsLogin,
        if (musicOnly) 'musicOnly': true,
        if (promptEcho) 'promptEcho': true,
        'cues': [
          for (final c in cues) [c.startMs, c.endMs, c.text]
        ],
      };
}

/// Only opaque locally generated keys become file names. Session cookies and
/// signed media URLs are never persisted. Each task is independently recoverable.
class VideoAnalysis extends ChangeNotifier {
  VideoAnalysis(
      {VideoCovers? covers,
      required this.root,
      required this.mediaRoots,
      required this.session,
      required this.adapter,
      this.platformSession,
      this.platformAdapter,
      required this.remote,
      required this.transcriber,
      required this.pause})
      : covers = covers ?? VideoCovers();
  final VideoCovers covers;
  final Directory root;
  final List<Directory> mediaRoots;
  final Future<String> Function() session;
  final DouyinCreatorService Function() adapter;
  final Future<String> Function(CreatorPlatform)? platformSession;
  final CreatorChannelAdapter Function(CreatorPlatform)? platformAdapter;
  final CreatorRemoteMedia Function() remote;
  final CreatorMediaTranscriber Function() transcriber;
  final Duration Function() pause;

  Future<String> sessionFor(CreatorPlatform platform) =>
      platformSession != null ? platformSession!(platform) : session();

  CreatorChannelAdapter adapterFor(CreatorPlatform platform) =>
      platformAdapter != null
          ? platformAdapter!(platform)
          : (platform == CreatorPlatform.xiaohongshu
              ? XhsCreatorService()
              : adapter());
  final tasks = <VideoTask>[];
  final _cancel = CancelToken();
  bool _disposed = false;
  Future<void> _queue = Future.value();
  Future<void> get settled => _queue;
  Directory get _history => Directory('${root.path}/video-analysis');
  File _target(Directory dir, VideoTask task) => File('${dir.path}/video-analysis/${task.key}.mp4');
  Future<File?> findVideo(VideoTask task) async {
    for (final dir in mediaRoots) {
      final f = _target(dir, task);
      if (await f.exists()) return f;
    }
    return null;
  }

  Future<void> load() async {
    if (!await _history.exists()) return;
    await for (final file in _history.list(followLinks: false)) {
      if (file is! File) continue;
      final name = file.uri.pathSegments.last;
      if (!RegExp(r'^[0-9a-f-]{36}\.json$').hasMatch(name)) continue;
      try {
        final data = jsonDecode(await file.readAsString()) as Map;
        final task = VideoTask(data['link'] as String, data['batch'] as int, data['index'] as int,
            key: name.substring(0, 36))
          ..busy = false
          ..title = data['title'] as String
          ..author = data['author'] as String
          ..needsLogin = data['login'] == true
          ..status = data['status'] as String
          ..setTranscript([
            for (final c in data['cues'] as List)
              (startMs: c[0] as int, endMs: c[1] as int, text: c[2] as String)
          ]);
        task.info.restore(data['info']);
        task.video = await findVideo(task);
        if (task.cues.isEmpty) {
          task.musicOnly |= data['musicOnly'] == true;
          task.promptEcho |= data['promptEcho'] == true;
          if (task.musicOnly || task.promptEcho || task.status == '已完成') {
            task.status = task.resultStatus;
          }
        }
        if (!task.hasVideo && (task.cues.isNotEmpty || task.musicOnly || task.promptEcho)) {
          task.status = '原视频文件缺失，可重新获取';
        }
        tasks.add(task);
      } catch (_) {
        // Ignore an unreadable record without losing unrelated batches.
      }
    }
    tasks.sort(
        (a, b) => a.batch == b.batch ? a.index.compareTo(b.index) : b.batch.compareTo(a.batch));
  }

  void _insightChanged() {
    if (!_disposed) notifyListeners();
  }

  final _readers = <CreatorChannelAdapter>{};
  Future<void> _writes = Future.value();
  Future<void> _save(VideoTask task) {
    final write = _writes.then((_) => _write(task));
    _writes = write.catchError((Object _) {});
    return write;
  }

  Future<void> _write(VideoTask task) async {
    await _history.create(recursive: true);
    final dest = '${_history.path}/${task.key}.json';
    final temp = File('$dest.tmp');
    await temp.writeAsString(jsonEncode(task), flush: true);
    await temp.rename(dest);
  }

  int submit(List<String> links) {
    final batch = DateTime.now().microsecondsSinceEpoch;
    final added = [for (final (i, link) in links.indexed) VideoTask(link, batch, i)];
    tasks.insertAll(0, added);
    notifyListeners();
    _enqueue(added);
    return batch;
  }

  void retry(VideoTask task) {
    if (task.busy || task.info.loading.isNotEmpty) return;
    task.info.breakdown = null;
    task.busy = true;
    task.promptEcho = false;
    task.musicOnly = false;
    task.status = '等待重试';
    notifyListeners();
    _enqueue([task]);
  }

  Future<void> _persistBatch(List<VideoTask> added) async {
    for (final t in added) {
      try {
        await _save(t);
      } on FileSystemException {
        t.busy = false;
        t.status = '无法保存记录，请检查存储空间';
      }
    }
    if (!_disposed) notifyListeners();
  }

  void _enqueue(List<VideoTask> added) {
    // Persist now even when a previous batch is still transcribing.
    final persisted = _persistBatch(added);
    _queue = _queue.then((_) async {
      await persisted;
      for (final t in added) {
        if (_disposed) return;
        if (!t.busy) continue;
        if (t != added.first) {
          await waitCreatorReadPause(pause(), _cancel.whenCancel);
        }
        if (_disposed) return;
        await _process(t);
      }
      if (!_disposed) notifyListeners();
    });
  }

  Future<void> _process(VideoTask t) async {
    final client = adapterFor(t.platform);
    final media = remote();
    final speech = transcriber();
    void progress(String status) {
      if (_disposed) return;
      t.status = status;
      notifyListeners();
    }

    void shutdown() {
      client.close();
      media.close();
      speech.dispose();
    }

    _shutdown = shutdown;
    t.needsLogin = false;
    try {
      var video = await findVideo(t);
      t.video = video;
      if (video == null) {
        progress('正在读取视频');
        final cookie = await sessionFor(t.platform);
        if (cookie.isEmpty) {
          throw CreatorChannelException('请先登录${t.platform.label}',
              code: 'auth_required');
        }
        final result =
            await client.readVideo(cookie: cookie, link: t.link, onStatus: (_, m) => progress(m));
        final work = result['work'];
        if (work is! Map || (work['images'] as List?)?.isNotEmpty == true) {
          throw const FormatException('请使用单条视频链接，暂不支持主页或图文');
        }
        t.info.capture(work);
        t.title = '${work["title"] ?? ""}'.trim();
        t.author = '${result["author"]?["name"] ?? ""}';
        final url = '${work["media_url"] ?? ""}';
        final subtitle = '${work["subtitle_url"] ?? ""}';
        if (subtitle.isNotEmpty && t.cues.isEmpty) {
          try {
            t.setTranscript(await media.readSubtitles(subtitle, _cancel));
          } on Exception {
            // Fall back to local transcription when captions are unavailable.
          }
        }
        await _save(t);
        if (url.isEmpty) throw const FormatException('该视频没有可用的原片地址');
        progress('正在下载原视频');
        video = _target(mediaRoots.first, t);
        await media.downloadVideo(url, video, _cancel);
        t.video = video;
        progress('原视频已保存');
      }
      if (t.cues.isEmpty && !_disposed) {
        progress('正在提取逐字稿');
        t.setTranscript((await speech.transcribe(media: video.path, progress: progress)).cues);
      }
      t.status = t.resultStatus;
    } catch (e) {
      t.needsLogin = e is CreatorChannelException && e.requiresLogin;
      t.status = switch (e) {
        CreatorChannelException(:final message) => message,
        XhsSessionCheckException(:final message) => message,
        CreatorWorkflowException(:final message) => message,
        FormatException(:final message) => message,
        FileSystemException() => '无法保存，请检查存储位置和可用空间',
        _ => t.hasVideo ? '转写失败，已保留原视频' : '读取失败，请检查链接或网络',
      };
    } finally {
      _shutdown?.call();
      _shutdown = null;
      t.busy = false;
      if (!_disposed) {
        try {
          await _save(t);
        } on FileSystemException {
          t.status = '记录保存失败，请检查磁盘空间';
        }
        if (!_disposed) notifyListeners();
      }
    }
  }

  VoidCallback? _shutdown;
  @override
  void dispose() {
    _disposed = true;
    for (final service in _readers) {
      service.close();
    }
    covers.dispose();
    _cancel.cancel();
    _shutdown?.call();
    _shutdown = null;
    super.dispose();
  }
}
