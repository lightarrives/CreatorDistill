import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'creator_transcription_runtime.dart';

typedef VideoCover = ({Uint8List jpeg, Duration? duration});

/// Extract only visible thumbnails, serially, with the same FFmpeg used for
/// local transcription. A missing decoder must not prevent video playback.
class VideoCovers {
  VideoCovers({CreatorTranscriptionRuntime? runtime})
      : _runtime = runtime ?? CreatorTranscriptionRuntime();

  final CreatorTranscriptionRuntime _runtime;
  final _cache = <String, Future<VideoCover?>>{};
  Future<void> _tail = Future.value();
  bool _closed = false;
  Process? _process;

  Future<VideoCover?> load(File video) {
    return at(video, null);
  }

  Future<VideoCover?> at(File video, int? ms) {
    return _cache.putIfAbsent('${video.path}@$ms', () {
      if (_cache.length >= 48) _cache.remove(_cache.keys.first);
      final next = _tail.then((_) => _extract(video, ms));
      _tail = next.then((_) {});
      return next;
    });
  }

  void dispose() {
    _closed = true;
    _process?.kill();
    _cache.clear();
  }

  Future<VideoCover?> _extract(File video, int? ms) async {
    try {
      if (_closed || !await video.exists()) return null;
      final executable = await _runtime.ffmpeg((_) {});
      if (_closed) return null;
      final process = await Process.start(executable, [
        '-nostdin',
        '-hide_banner',
        '-protocol_whitelist',
        'file',
        '-format_whitelist',
        'mov,matroska,webm',
        '-threads',
        '1',
        if (ms != null) ...['-ss', (ms / 1000).toStringAsFixed(3)],
        '-i',
        video.absolute.path,
        '-map',
        '0:v:0',
        '-an',
        '-vf',
        ms != null
            ? 'scale=512:512:force_original_aspect_ratio=decrease,setsar=1'
            : 'scale=384:216:force_original_aspect_ratio=increase,crop=384:216,thumbnail=32',
        '-frames:v',
        '1',
        '-threads',
        '1',
        '-c:v',
        'mjpeg',
        '-f',
        'image2pipe',
        'pipe:1'
      ]);
      _process = process;
      if (_closed) process.kill();
      final bytes = process.stdout.fold(BytesBuilder(), (b, part) => b..add(part));
      final log = process.stderr.transform(const Utf8Decoder(allowMalformed: true)).join();
      final code = await process.exitCode.timeout(const Duration(seconds: 15), onTimeout: () {
        process.kill();
        return -1;
      });
      final jpeg = (await bytes).takeBytes();
      final timing = RegExp(r'Duration: (\d+):(\d+):(\d+)(?:\.(\d+))?').firstMatch(await log);
      if (_closed || code != 0 || jpeg.isEmpty) return null;
      return (
        jpeg: jpeg,
        duration: timing == null
            ? null
            : Duration(
                hours: int.parse(timing[1]!),
                minutes: int.parse(timing[2]!),
                seconds: int.parse(timing[3]!),
                milliseconds: int.parse((timing[4] ?? '').padRight(3, '0').substring(0, 3)))
      );
    } catch (_) {
      return null;
    } finally {
      _process = null;
    }
  }
}
