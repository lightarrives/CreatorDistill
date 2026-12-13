import 'dart:io';
import 'dart:ffi';
import 'package:creator_roundtable/pages/creator_roundtable/services/creator_runtime_sources.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/video_audio.dart';
import 'package:creator_roundtable/pages/creator_roundtable/services/creator_expert_workflow.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('原片丢失或任务取消时不启动分离、不写入缓存', () async {
    final dir = await Directory.systemTemp.createTemp('audio-cache-');
    addTearDown(() => dir.delete(recursive: true));
    final video = File('${dir.path}/原片.mp4');
    final job = VideoAudioExport();
    await expectLater(
        job.cached(video, VideoAudioTrack.music), throwsA(isA<CreatorWorkflowException>()));
    await video.writeAsString('test');
    expect(await job.cached(video, VideoAudioTrack.voice), isNull);
    job.cancel();
    await expectLater(job.extract(video, VideoAudioTrack.music, (_) {}),
        throwsA(isA<CreatorWorkflowException>()));
    expect(dir.listSync().length, 1);
  });

  test('原声复用缓存，不下载模型，转码失败保留源视频并清理临时文件', () async {
    final dir = await Directory.systemTemp.createTemp('audio-export-');
    addTearDown(() => dir.delete(recursive: true));
    final spec = CreatorRuntimeSources.ffmpegWheelFor(Abi.current())!;
    final ffmpeg = File('${dir.path}/creator-transcription/${spec.digest}/ffmpeg');
    await ffmpeg.create(recursive: true);
    await ffmpeg.writeAsString(r'''#!/bin/sh
for arg in "$@"; do
  if [ "$arg" = "copy" ]; then exit 1; fi
done
printf 'sample' > original.m4a
''');
    await Process.run('/bin/chmod', ['700', ffmpeg.path]);
    final video = await File('${dir.path}/测试.mp4').writeAsString('video');
    final job = VideoAudioExport(supportDirectory: dir);
    final raw = await job.extract(video, VideoAudioTrack.original, (_) {});
    expect(await raw.readAsString(), 'sample');
    expect(await Directory('${dir.path}/creator-audio').exists(), isFalse);
    expect(
        (await job.extract(video, VideoAudioTrack.original, (_) => fail('应复用原声'))).path, raw.path);
    expect(await job.cached(video, VideoAudioTrack.voice), isNull);
    await video.writeAsString('new video');
    expect(await job.cached(video, VideoAudioTrack.original), isNull);
    await ffmpeg.writeAsString('#!/bin/sh\nexit 1\n');
    await expectLater(job.extract(video, VideoAudioTrack.music, (_) {}),
        throwsA(isA<CreatorWorkflowException>()));
    expect(await video.readAsString(), 'new video');
    expect(dir.listSync(recursive: true).where((f) => f.path.contains('/export-')), isEmpty);
  }, skip: !Platform.isMacOS);

  final source = Platform.environment['ROUNDTABLE_AUDIO_SAMPLE'];
  final support = Platform.environment['ROUNDTABLE_AUDIO_SUPPORT'];
  test('实际 FFmpeg 和 HDemucs 导出 M4A，第二条音轨直接复用，临时 PCM 清理', () async {
    final dir = await Directory.systemTemp.createTemp('audio-live-');
    addTearDown(() => dir.delete(recursive: true));
    final video = await File(source!).copy('${dir.path}/测试 原片.mp4');
    final job = VideoAudioExport(supportDirectory: Directory(support!));
    final messages = <String>[];
    final raw = await job.extract(video, VideoAudioTrack.original, messages.add);
    final music = await job.extract(video, VideoAudioTrack.music, messages.add);
    expect(messages, contains('正在分离背景音乐与人声 · 100%'));
    final voice =
        await VideoAudioExport().extract(video, VideoAudioTrack.voice, (_) => fail('重复分离'));
    for (final file in [raw, music, voice]) {
      expect(await file.length(), greaterThan(1024));
      expect(String.fromCharCodes((await file.openRead(4, 8).first)), 'ftyp');
    }
    expect(await music.readAsBytes(), isNot(equals(await voice.readAsBytes())));
    expect(music.parent.listSync().length, 3);
    await video.writeAsString('changed');
    expect(await job.cached(video, VideoAudioTrack.music), isNull);
  },
      skip: source == null || support == null
          ? 'Provide a local sample and component directory'
          : false,
      timeout: const Timeout(Duration(minutes: 15)));
}
