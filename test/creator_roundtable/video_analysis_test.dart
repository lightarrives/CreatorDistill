import 'dart:convert';
import 'dart:io';
import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/material.dart';
import 'package:creator_distill/pages/creator_roundtable/services/core/creator_channel_adapter.dart';
import 'package:creator_distill/pages/creator_roundtable/services/core/creator_platform.dart';
import 'package:creator_distill/pages/creator_roundtable/creator_roundtable_style.dart';
import 'package:creator_distill/pages/creator_roundtable/services/video_covers.dart';
import 'package:creator_distill/pages/preview/native_media_player_panel.dart';
import 'package:creator_distill/config/client_assets.dart';

import 'package:creator_distill/pages/creator_roundtable/creator_roundtable_page.dart';
import 'package:creator_distill/pages/creator_roundtable/services/creator_media_transcriber.dart';
import 'package:creator_distill/pages/creator_roundtable/services/creator_remote_media.dart';
import 'package:creator_distill/pages/creator_roundtable/services/creator_subtitles.dart';
import 'package:creator_distill/pages/creator_roundtable/services/channels/douyin/douyin_channel_adapter.dart';
import 'package:creator_distill/pages/creator_roundtable/services/video_analysis.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _Videos extends DouyinCreatorService {
  @override
  Future<Map<String, dynamic>> readComments(
          {required String cookie, required String workId, String? link, Object cursor = 0}) async =>
      {
        'items': [
          {'id': 'a', 'text': '怎么做', 'likes': 8, 'user': 'secret'},
          if (cursor is int && cursor > 0) {'id': 'b', 'text': '期待下一期', 'likes': 20}
        ],
        'next_cursor': cursor == 0 ? 20 : null
      };
  @override
  Future<Map<String, dynamic>> readVideo(
      {required String cookie, required String link, required CreatorReadProgress onStatus}) async {
    if (link.endsWith('/bad/')) {
      throw const CreatorChannelException('失效', code: 'auth_expired');
    }
    return {
      'author': {'name': '测试博主'},
      'work': {
        'title': '片段 $link',
        'id': '12345678901234',
        'likes': 0,
        'comments': 12,
        'shares': 4,
        'duration_ms': 10000,
        'media_url': 'https://v.douyinvod.com/test?token=secret',
        if (link.endsWith('/sub/')) 'subtitle_url': 'caption'
      }
    };
  }
}

class _Files extends Fake implements CreatorRemoteMedia {
  int downloads = 0;
  @override
  Future<void> downloadVideo(String url, File target, CancelToken cancel) async {
    downloads++;
    await target.parent.create(recursive: true);
    await target.writeAsString('video');
  }

  @override
  Future<List<CreatorSubtitle>> readSubtitles(String url, CancelToken cancel) async =>
      [(startMs: 100, endMs: 200, text: '平台字幕')];
  @override
  void close() {}
}

class _Speech extends Fake implements CreatorMediaTranscriber {
  bool fail = true;
  @override
  Future<({List<CreatorSubtitle> cues, String source})> transcribe(
      {required String media, required void Function(String) progress}) async {
    if (fail) throw const FormatException('语音识别失败');
    return (cues: [(startMs: 200, endMs: 1000, text: '本机转写')], source: 'local');
  }

  @override
  void dispose() {}
}

class _NoCovers extends VideoCovers {
  @override
  Future<VideoCover?> at(File video, int? ms) async => null;
  @override
  Future<VideoCover?> load(File video) async => null;
}

VideoAnalysis _openTestBatch(Directory root) => VideoAnalysis(
    root: root,
    mediaRoots: [root],
    session: () async => throw StateError('local only'),
    adapter: _Videos.new,
    remote: _Files.new,
    transcriber: () => _Speech()..fail = false,
    pause: () => Duration.zero,
    covers: _NoCovers());

Map<String, dynamic> sampleReport() => {
      'title': '桌面演示',
      'lesson': '给出具体示范',
      'overview': [
        {'title': '选题', 'text': '协作方法'}
      ],
      'parts': [
        for (final s in [0, 3000])
          {
            'label': s == 0 ? '开头' : '演示',
            'start_ms': s,
            'title': '片段$s',
            'observation': '示范',
            'why': '原因',
            'lesson': '借鉴'
          }
      ]
    };

void main() {
  test('分镜不能乱序、越界或跳过开头', () {
    for (final invalid in [0, -12, 10000, 11000]) {
      final report = sampleReport();
      report['parts'][1]['start_ms'] = invalid;
      expect(() => validateBreakdown(report, 10000, true), throwsFormatException);
    }
  });

  test('历史记录不再把提示词或纯音乐当成有效逐字稿，重试沿用本地原片', () async {
    final root = await Directory.systemTemp.createTemp('video-legacy');
    addTearDown(() => root.delete(recursive: true));
    final dir = await Directory('${root.path}/video-analysis').create();
    for (final (i, text) in ['请使用简体中文输出。', '(Music)', '(upbeat music)', '[音乐]', '有效台词'].indexed) {
      final t = VideoTask('https://v.douyin.com/test/', 1, i)
        ..busy = false
        ..status = '已完成'
        ..title = '把笔记做成一个神经元 把我这阵子写的 256 页笔记，做成了一个神经元'
        ..cues = [(startMs: 0, endMs: 30000, text: text)];
      await File('${dir.path}/${t.key}.json').writeAsString(jsonEncode(t));
      await File('${dir.path}/${t.key}.mp4').writeAsString('video');
    }
    final batch = _openTestBatch(root);
    addTearDown(batch.dispose);
    await batch.load();
    final bad = batch.tasks.first;
    expect(bad.label, '把笔记做成一个神经元');
    expect(bad.status, '转写异常');
    expect(bad.promptEcho, isTrue);
    expect(bad.hasVideo, isTrue);
    expect(batch.tasks.take(4).every((t) => !t.complete && t.text.isEmpty), isTrue);
    expect(batch.tasks.skip(1).take(3).every((t) => t.musicOnly), isTrue);
    expect(batch.tasks.last.complete, isTrue);
    batch.retry(bad);
    await batch.settled;
    expect(bad.text, '本机转写');
    expect(bad.complete, isTrue);
    expect(bad.promptEcho, isFalse);
  });

  testWidgets('视频解析 A 版内嵌原片、跟随逐字稿、切换批次内视频并保留发布文案', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 554);
    addTearDown(tester.view.reset);
    final old = ClientAssets.packageName;
    ClientAssets.packageName = null;
    addTearDown(() => ClientAssets.packageName = old);
    final root = Directory.systemTemp.createTempSync('analysis-panel');
    addTearDown(() => root.deleteSync(recursive: true));
    final analysis = _openTestBatch(root);
    addTearDown(analysis.dispose);
    final input = TextEditingController();
    addTearDown(input.dispose);
    for (final i in [0, 1, 2]) {
      final link = i == 1
          ? 'https://www.xiaohongshu.com/explore/665544332211aabbccddeeff'
          : 'https://www.douyin.com/video/740000000000000000$i';
      final t = VideoTask(link, 5, i)
        ..busy = false
        ..status = '已完成'
        ..title = '测试视频标题第$i条\n这里是整段文案 #示例'
        ..video = (File('${root.path}/$i.mp4')..writeAsStringSync('file'))
        ..setTranscript(i == 1
            ? [
                for (int j = 0; j < 38; j++)
                  (startMs: j * 2000, endMs: j * 2000 + 2000, text: '第$j句台词')
              ]
            : [(startMs: 0, endMs: 2000, text: i == 0 ? '请使用简体中文输出。' : '(Music)')]);
      t.status = t.resultStatus;
      analysis.tasks.add(t);
    }
    NativeMediaPlayerPanel.debugPlayerBuilder = (_, target, __) => Text(target.url);
    addTearDown(() => NativeMediaPlayerPanel.debugPlayerBuilder = null);
    await tester.pumpWidget(MaterialApp(
        theme: applyRoundtableTheme(ThemeData.dark()),
        home: Scaffold(body: VideoAnalysisPanel(analysis: analysis, input: input))));
    await tester.pumpAndSettle();
    expect(find.textContaining('测试视频标题第1条'), findsOneWidget);
    await tester.tap(find.textContaining('查看结果'));
    await tester.pumpAndSettle();
    expect(find.textContaining('/1.mp4'), findsOneWidget);
    expect(find.text('小红书'), findsOneWidget);
    expect(find.text('抖音'), findsNothing);
    expect(find.textContaining('整段文案'), findsNothing);
    expect(find.text('第0句台词').hitTestable(), findsOneWidget);
    expect(find.text('复制全文').hitTestable(), findsOneWidget);
    expect(find.text('导出 TXT').hitTestable(), findsOneWidget);
    expect(find.text('下载视频').hitTestable(), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('video-download-audio')));
    await tester.pumpAndSettle();
    for (final label in ['下载视频原声', '下载背景音乐', '下载纯人声']) {
      expect(find.text(label).hitTestable(), findsOneWidget);
    }
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    final p = tester.widget<NativeMediaPlayerPanel>(find.byType(NativeMediaPlayerPanel));
    await tester.tap(find.text('第1句台词'));
    expect(p.playback!.pendingSeek, const Duration(seconds: 2));
    p.playback!.value = const Duration(seconds: 60);
    await tester.pumpAndSettle();
    expect(find.text('第30句台词').hitTestable(), findsOneWidget);
    await tester.tap(find.byType(CupertinoSwitch));
    await tester.pumpAndSettle();
    p.playback!.value = Duration.zero;
    await tester.pumpAndSettle();
    expect(find.text('第30句台词').hitTestable(), findsOneWidget);
    final info = analysis.tasks[1].info;
    const headline = '用宇宙视觉呈现 AI 协作流程，让抽象过程可视化';
    info.breakdown = validateBreakdown({...sampleReport(), 'title': headline}, 10000, false);
    info.commentTime = 10;
    info.comments = [
      {'id': 'c', 'text': '有教程吗', 'likes': 2}
    ];
    info.insight = {
      'summary': '需要实操',
      'labels': ['求教程']
    };
    await tester.tap(find.text('爆款拆解'));
    await tester.pumpAndSettle();
    expect(find.text('全片'), findsOneWidget);
    expect(find.text('01'), findsOneWidget);
    final title = tester.widget<EditableText>(find.text(headline));
    final section = tester.widget<Text>(find.text('选题'));
    final body = tester.widget<EditableText>(find.text('协作方法'));
    expect(title.style.fontSize, greaterThan(section.style!.fontSize!));
    expect(section.style!.fontSize, greaterThan(body.style.fontSize!));
    expect(tester.getTopLeft(find.text('选题')).dx, tester.getTopLeft(find.text('协作方法')).dx);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('演示'));
    await tester.pumpAndSettle();
    expect(p.playback!.pendingSeek, const Duration(seconds: 3));
    expect(find.text('播放这段'), findsOneWidget);
    expect(find.text('01'), findsOneWidget);
    expect(find.text('02'), findsOneWidget);
    expect(find.text('为什么可能有效'), findsOneWidget);
    expect(find.text('00:03 – 00:10'), findsOneWidget);
    await tester.drag(find.text('播放这段'), const Offset(0, -360));
    await tester.pumpAndSettle();
    expect(find.text('可以学什么').hitTestable(), findsOneWidget);
    await tester.tap(find.text('评论洞察'));
    await tester.pumpAndSettle();
    expect(find.text('有教程吗'), findsOneWidget);
    await tester.tap(find.text('逐字稿'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('发布文案'));
    await tester.pumpAndSettle();
    expect(find.textContaining('整段文案'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('video-switch-0')));
    await tester.pumpAndSettle();
    expect(find.textContaining('/0.mp4'), findsOneWidget);
    expect(find.text('抖音'), findsOneWidget);
    expect(find.text('小红书'), findsNothing);
    expect(find.text('重新转写'), findsOneWidget);
    expect(find.byKey(const ValueKey('video-download-audio')).hitTestable(), findsOneWidget);
    expect(find.text('复制全文'), findsNothing);
    expect(find.text('请使用简体中文输出。'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('video-switch-2')));
    await tester.pumpAndSettle();
    expect(find.text('仅检测到音乐'), findsOneWidget);
    expect(find.text('仅音乐'), findsOneWidget);
    expect(find.text('重新转写'), findsNothing);
    expect(find.byKey(const ValueKey('video-download-audio')), findsOneWidget);
    expect(find.textContaining('/2.mp4'), findsOneWidget);
    await tester.tap(find.text('新建解析'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const ValueKey('video-links'))).focusNode!.hasFocus,
        isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('未授权的小红书笔记从独立视频解析打开对应授权向导', (tester) async {
    final root = Directory.systemTemp.createTempSync('analysis-authorization');
    addTearDown(() => root.deleteSync(recursive: true));
    final analysis = VideoAnalysis(
      root: root,
      mediaRoots: [root],
      session: () async => '',
      adapter: _Videos.new,
      remote: _Files.new,
      transcriber: _Speech.new,
      pause: () => Duration.zero,
      covers: _NoCovers(),
    );
    addTearDown(analysis.dispose);
    const link = 'https://www.xiaohongshu.com/explore/665544332211aabbccddeeff?xsec_token=test';
    final input = TextEditingController(text: link);
    addTearDown(input.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: VideoAnalysisPanel(analysis: analysis, input: input)),
    ));
    await tester.tap(find.text('开始解析'));
    await tester.pumpAndSettle();
    expect(find.text('连接你的小红书账号'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(input.text, link);
    expect(analysis.tasks, isEmpty);
  });

  test('批量提取分享文本，过滤主页、图文与站外地址，按作品去重', () {
    final result = parseVideoLinks(r'''分享 https\://v.douyin.com/hello/，打开抖音
https://www.douyin.com/video/123456789012?foo=bar https://www.douyin.com/?modal_id=123456789012
https://other.invalid/video/123456789012 https://www.douyin.com/user/demo https://www.douyin.com/note/123''');
    expect(
        result.links, ['https://v.douyin.com/hello/', 'https://www.douyin.com/video/123456789012']);
    expect(result.skipped, 3);
    expect(result.duplicates, 1);
  });
  test('混合链接按平台读取，独立解析的历史记录保留平台和逐字稿', () async {
    final root = await Directory.systemTemp.createTemp('studio-mixed-test');
    addTearDown(() => root.delete(recursive: true));
    final sessions = <CreatorPlatform>[];
    final adapters = <CreatorPlatform>[];
    final queue = VideoAnalysis(
      root: root,
      mediaRoots: [root],
      session: () async => throw StateError('意外使用默认授权'),
      adapter: () => throw StateError('意外使用默认渠道'),
      platformSession: (platform) async {
        sessions.add(platform);
        return 'test';
      },
      platformAdapter: (platform) {
        adapters.add(platform);
        return _Videos();
      },
      remote: _Files.new,
      transcriber: () => _Speech()..fail = false,
      pause: () => Duration.zero,
    );
    addTearDown(queue.dispose);
    final links = parseVideoLinks(
        'https://www.xiaohongshu.com/explore/111111111111111111111111 '
        'https://www.douyin.com/video/7400000000000000001');
    queue.submit(links.links);
    await queue.settled;
    const platforms = [CreatorPlatform.xiaohongshu, CreatorPlatform.douyin];
    expect(sessions, platforms);
    expect(adapters, platforms);
    final reopened = _openTestBatch(root);
    addTearDown(reopened.dispose);
    await reopened.load();
    expect(reopened.tasks.map((t) => t.platform), platforms);
    expect(reopened.tasks.map((t) => t.text), everyElement('本机转写'));
    expect(reopened.tasks.every((t) => t.complete), isTrue);
  });

  test('单条失败不阻塞批量解析，保留原视频，本机转写重试不重复下载，重启恢复逐字稿', () async {
    final root = await Directory.systemTemp.createTemp('studio-video-test');
    addTearDown(() => root.delete(recursive: true));
    final files = _Files();
    final speech = _Speech();
    VideoAnalysis open() => VideoAnalysis(
        root: root,
        mediaRoots: [root],
        session: () async => 'fake-cookie',
        adapter: _Videos.new,
        remote: () => files,
        transcriber: () => speech,
        pause: () => Duration.zero);
    final queue = open();
    final id = queue.submit([
      for (final s in ['bad', 'local', 'sub']) 'https://v.douyin.com/$s/'
    ]);
    await queue.settled;
    expect(queue.tasks.first.needsLogin, isTrue);
    expect(queue.tasks[1].hasVideo, isTrue);
    expect(queue.tasks[1].complete, isFalse);
    expect(queue.tasks.last.text, '平台字幕');
    speech.fail = false;
    queue.retry(queue.tasks[1]);
    await queue.settled;
    expect(files.downloads, 2);
    final video = queue.tasks[1];
    expect(video.info.stats['likes'], 0);
    expect(video.info.stats['collects'], isNull);
    await queue.readComments(video);
    expect(video.info.next, 20);
    await queue.readComments(video, more: true);
    expect(video.info.comments.map((e) => e['id']), ['b', 'a']);
    await queue.summarize(video, (a, b, c, d) async => '{"summary":"需要实操","labels":["期待","求教程"]}');
    await queue.analyzeVideo(video, (a, b, c, d) async => jsonEncode(sampleReport()),
        textOnly: true);
    expect(video.info.errors, isEmpty);
    queue.dispose();
    final reopened = open();
    addTearDown(reopened.dispose);
    await reopened.load();
    expect(reopened.tasks.map((t) => t.batch), everyElement(id));
    expect(reopened.tasks[1].text, '本机转写');
    expect(reopened.tasks[1].hasVideo, isTrue);
    final info = reopened.tasks[1].info;
    expect(info.breakdown?['visual'], false);
    expect(info.insight?['summary'], '需要实操');
    expect(info.stats['comments'], 12);
    expect(info.comments, hasLength(2));
    expect(reopened.tasks.last.cues.single.startMs, 100);
    for (final file in root
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))) {
      final data = await file.readAsString();
      expect(data, isNot(contains('secret')));
      expect(data, isNot(contains('fake-cookie')));
    }
  });
  test('无时间戳的更新按平台顺序跨页判断，忽略置顶，遇到已归档作品停止', () async {
    final pages = <Object>[];
    final result = await detectCreatorUpdates<Object>(
      authorId: 'author',
      initialCursor: '',
      local: [
        {'source_work_id': 'zzz1', 'published_at': 0}
      ],
      delay: (_) => Duration.zero,
      fetch: (cursor, count) async {
        pages.add(cursor);
        return {
          'author': {'id': 'author'},
          'posts': cursor == ''
              ? [
                  {'id': 'zzz1', 'published_at': 0, 'pinned': true},
                  {'id': 'aaa1', 'published_at': 0},
                ]
              : [
                  {'id': 'bbb1', 'published_at': 0},
                  {'id': 'zzz1', 'published_at': 0},
                  {'id': 'zzz2', 'published_at': 0},
                ],
          'next_cursor': cursor == '' ? 'page-2' : 'unused',
        };
      },
    );
    expect(pages, ['', 'page-2']);
    expect(result.works.map((w) => w['id']), ['aaa1', 'bbb1']);
  });

  test('增量检测过滤旧置顶和存量作品，保留尚未勾选的视频，按时间跨页', () async {
    final pages = <int>[];
    final update = await detectCreatorUpdates<int>(
        authorId: 'a',
        local: [
          {'source_work_id': 'known', 'published_at': 5000}
        ],
        pendingSince: 3,
        delay: (_) => Duration.zero,
        fetch: (cursor, count) async {
          pages.add(cursor);
          return {
            'author': <String, dynamic>{'id': 'a'},
            'next_cursor': cursor + 1,
            'posts': cursor == 0
                ? [
                    {'id': 'pinned', 'published_at': 1, 'pinned': true},
                    {'id': 'fresh', 'published_at': 6},
                    {'id': 'known', 'published_at': 5},
                  ]
                : [
                    {'id': 'later', 'published_at': 3},
                    {'id': 'old', 'published_at': 1}
                  ]
          };
        });
    expect(pages, [0, 1]);
    expect(update.works.map((w) => w['id']), ['fresh', 'later']);
  });
}
