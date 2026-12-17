import 'dart:io';

import 'package:creator_distill/pages/creator_roundtable/services/channels/xiaohongshu/xhs_parsers.dart';
import 'package:creator_distill/pages/creator_roundtable/services/channels/xiaohongshu/xhs_session_verifier.dart';
import 'package:creator_distill/pages/creator_roundtable/services/core/creator_work_collector.dart';
import 'package:creator_distill/pages/creator_roundtable/services/core/creator_channel_adapter.dart';
import 'package:creator_distill/pages/creator_roundtable/services/core/creator_platform.dart';
import 'package:creator_distill/pages/creator_roundtable/services/core/platform_login_transition.dart';
import 'package:creator_distill/pages/creator_roundtable/services/video_analysis.dart';
import 'package:creator_distill/pages/creator_roundtable/services/channels/xiaohongshu/xhs_channel_adapter.dart';
import 'package:creator_distill/pages/creator_roundtable/services/channels/xiaohongshu/xhs_web_login.dart';
import 'package:dio/dio.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _XhsWebViewPlatform extends InAppWebViewPlatform {
  _XhsWebViewPlatform(this.snapshot);

  final Map<String, dynamic> Function(Uri) snapshot;
  final opened = <Uri>[];
  int scrolls = 0;

  @override
  PlatformHeadlessInAppWebView createPlatformHeadlessInAppWebView(
    PlatformHeadlessInAppWebViewCreationParams params,
  ) =>
      _XhsWebView(params, this);
}

class _XhsWebView extends PlatformHeadlessInAppWebView {
  _XhsWebView(super.params, this.owner) : super.implementation();

  final _XhsWebViewPlatform owner;

  @override
  Future<void> run() async {
    final url = params.initialUrlRequest!.url!;
    owner.opened.add(url);
    final controller = params.controllerFromPlatform!(
      _XhsWebViewController(owner, url),
    );
    params.onWebViewCreated?.call(controller);
    params.onLoadStop?.call(controller, url);
  }

  @override
  Future<void> dispose() async {}
}

class _XhsWebViewController extends PlatformInAppWebViewController {
  _XhsWebViewController(this.owner, this.url)
      : super.implementation(
            const PlatformInAppWebViewControllerCreationParams(id: 'xhs'));

  final _XhsWebViewPlatform owner;
  final Uri url;

  @override
  Future<dynamic> evaluateJavascript(
      {required String source, ContentWorld? contentWorld}) async {
    if (source.startsWith('window.scrollTo')) {
      owner.scrolls++;
      return null;
    }
    return owner.snapshot(url);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Xiaohongshu adapter reads', () {
    const authorId = '0123456789abcdef01234567';
    const firstId = '111111111111111111111111';
    const secondId = '222222222222222222222222';
    const thirdId = '333333333333333333333333';

    XhsCreatorService adapterFor(_XhsWebViewPlatform webViews) {
      final previous = InAppWebViewPlatform.instance;
      InAppWebViewPlatform.instance = webViews;
      if (previous != null) {
        addTearDown(() => InAppWebViewPlatform.instance = previous);
      }
      var time = DateTime(2026);
      final adapter = XhsCreatorService(
          queue: CreatorReadQueue(
        CreatorPlatform.xiaohongshu,
        now: () => time = time.add(const Duration(seconds: 10)),
      ));
      addTearDown(adapter.close);
      return adapter;
    }

    Map<String, dynamic> note(String id, String title) => {
          'note_id': id,
          'title': title,
          'user': {'user_id': authorId, 'nickname': '测试博主'},
        };

    Map<String, dynamic> posted(String id, String? next) => {
          'data': {
            'has_more': next != null,
            'cursor': next,
            'notes': [
              {
                ...note(id, '列表卡片'),
                'xsec_token': 'test-token',
                'xsec_source': 'pc_search'
              },
            ],
          },
        };

    Map<String, dynamic> profile(List<Map<String, dynamic>> pages) => {
          'state': {
            'user': {
              'userPageData': {
                'basicInfo': {'nickname': '测试博主'}
              }
            },
          },
          'captured': {'userPosted': pages},
        };

    test('评论可从历史记录独立读取、按字符串游标翻页并保留上次成功结果', () async {
      var failed = false;
      final web = _XhsWebViewPlatform((url) => {
            'captured': {
              'feeds': [
                {
                  'data': {
                    'items': [note(firstId, '作品')]
                  }
                }
              ],
              'comments': [
                if (failed)
                  {'success': false}
                else ...[
                  {
                    'data': {
                      'comments': [
                        {'id': '1', 'content': '评论甲'}
                      ],
                      'cursor': 'page-2',
                      'has_more': true
                    }
                  },
                  {
                    'data': {
                      'comments': [
                        {'id': '1', 'content': '评论甲'},
                        {'id': '2', 'content': '评论乙'}
                      ]
                    }
                  },
                ],
              ],
            },
          });
      final root = await Directory.systemTemp.createTemp('xhs-comments-');
      addTearDown(() => root.delete(recursive: true));
      final analysis = VideoAnalysis(
        root: root,
        mediaRoots: [root],
        session: () async => 'fixture',
        adapter: () => throw StateError('抖音不参与'),
        platformAdapter: (_) => adapterFor(web),
        remote: () => throw StateError('不下载媒体'),
        transcriber: () => throw StateError('不转写'),
        pause: () => Duration.zero,
      );
      addTearDown(analysis.dispose);
      const link = 'https://www.xiaohongshu.com/explore/$firstId';
      final task = VideoTask(link, 1, 1)..busy = false;
      await analysis.refreshStats(task);
      expect(task.info.workId, firstId);
      await analysis.readComments(task);
      expect(task.info.comments.single['text'], '评论甲');
      final reopened = VideoTask(link, 1, 1)..busy = false;
      reopened.info.restore(task.info.toJson());
      expect(reopened.info.next, 'page-2');
      await analysis.readComments(reopened, more: true);
      expect(reopened.info.comments, hasLength(2));
      expect(reopened.info.next, isNull);
      failed = true;
      await analysis.readComments(reopened);
      expect(reopened.info.errors['comments'], isNotEmpty);
      expect(reopened.info.comments, hasLength(2));
    });

    test('未返回和无效的互动指标保持未知，明确的零值可显示', () {
      final item = parseXhsNoteItem({
        ...note(firstId, '作品'),
        'interact_info': {'liked_count': '0', 'comment_count': '—'},
      }, fallbackAuthorId: authorId);
      final info = VideoInfo()..capture(item);
      expect(info.stats,
          {'likes': 0, 'comments': null, 'collects': null, 'shares': null});
    });

    test('returns buffered pages in order and replays a saved cursor',
        () async {
      final webViews = _XhsWebViewPlatform((url) {
        if (url.path.startsWith('/explore/')) {
          return {
            'captured': {
              'feeds': [
                {
                  'data': {
                    'items': [note(firstId, '另一篇笔记')]
                  }
                },
              ],
            },
            'state': {
              'note': {
                'noteDetailMap': {
                  secondId: {'note': note(secondId, '详情')}
                }
              }
            }
          };
        }
        return profile([
          posted(firstId, 'page-2'),
          posted(secondId, 'page-3'),
          posted(thirdId, null)
        ]);
      });
      final adapter = adapterFor(webViews);
      Future<Map<String, dynamic>> readPage(String cursor) =>
          adapter.readAuthorPage(
            cookie: 'test-session',
            authorId: authorId,
            cursor: cursor,
            onStatus: (_) {},
          );
      String workId(Map<String, dynamic> page) =>
          (page['posts'] as List).single['id'] as String;
      final first = await readPage('');
      expect(workId(first), firstId);
      final second = await readPage(first['next_cursor'] as String);
      expect(workId(second), secondId);
      final third = await readPage(second['next_cursor'] as String);
      expect(workId(third), thirdId);
      expect(third['next_cursor'], isNull);
      expect(webViews.scrolls, 0);
      expect(workId(await readPage('page-3')), thirdId);
      expect(webViews.opened, hasLength(2));
      final detail = await adapter.readSyncedWork(
          cookie: 'test-session',
          authorId: authorId,
          workId: secondId,
          onStatus: (_) {});
      expect(detail['id'], secondId);
      expect(webViews.opened.last.queryParameters['xsec_source'], 'pc_search');
    });

    testWidgets('waits for works when author details arrive first',
        (tester) async {
      var snapshots = 0;
      final webViews = _XhsWebViewPlatform(
          (_) => profile(++snapshots == 1 ? [] : [posted(firstId, null)]));
      final adapter = adapterFor(webViews);
      final read = adapter.readAuthorPage(
          cookie: 'fixture-session',
          authorId: authorId,
          cursor: '',
          onStatus: (_) {});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect((await read)['posts'], hasLength(1));
    });

    for (final existing in [true, false]) {
      test(
          'merges full note detail into the profile list (existing: $existing)',
          () async {
        final webViews = _XhsWebViewPlatform((url) {
          if (url.path.startsWith('/user/profile/')) {
            return profile([posted(existing ? firstId : secondId, null)]);
          }
          return {
            'state': {
              'note': {
                'noteDetailMap': {
                  firstId: {
                    'note': {
                      ...note(firstId, '详情标题')..remove('note_id'),
                      'desc': '详情正文',
                      'image_list': [
                        {
                          'url_default':
                              'https://sns-webpic-qc.xhscdn.com/detail.jpg'
                        }
                      ],
                    }
                  }
                }
              }
            }
          };
        });
        final adapter = adapterFor(webViews);
        final result = await adapter.read(
            cookie: 'test-session',
            link: 'https://www.xiaohongshu.com/explore/$firstId',
            onStatus: (_, __) {});
        final posts = (result['posts'] as List).cast<Map>();
        expect(posts.map((post) => post['id']),
            existing ? [firstId] : [firstId, secondId]);
        expect(result['work'], same(posts.first));
        expect(posts.first['body'], '详情正文');
        final source = Uri.parse(posts.first['source_url'] as String);
        expect(source.pathSegments.last, firstId);
        if (existing) {
          expect(posts.first['xsec_source'], 'pc_search');
          expect(source.queryParameters['xsec_source'], 'pc_search');
        }
        expect(posts.first['images'],
            ['https://sns-webpic-qc.xhscdn.com/detail.jpg']);
      });
    }
  });

  group('Xiaohongshu authorization', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      XhsChannelAuthorization.clearCache();
    });

    test('reads only the SSR user object and preserves quoted undefined', () {
      expect(
          xhsSsrLogin('<script>window.__INITIAL_STATE__ = '
              '{"ignored":undefined,"user":{"userInfo":'
              '{"guest":false,"userId":"undefined-id","name":"} [ {"}}};'
              'window.other = {};</script>'),
          isTrue);
      expect(
          xhsSsrLogin('<script>window.__INITIAL_STATE__ = '
              '{"user":{"loggedIn":true,"userInfo":{"guest":true}}}</script>'),
          isFalse);
      expect(
          xhsSsrLogin('<script>window.__INITIAL_STATE__ = '
              '{"user":{"userInfo":{"guest":false,"userId":" "}}}</script>'),
          isNull);
      expect(
          xhsSsrLogin(
              '<p>window.__INITIAL_STATE__ = {"user":{"loggedIn":true}}</p>'),
          isNull);
    });

    test('accepts an existing account and rechecks rotated cookies', () async {
      var cookie = 'web_session=account';
      final checked = <String>[];
      Future<String> read() => XhsChannelAuthorization.read(
            () async => cookie,
            verify: (value) async {
              checked.add(value);
              return !value.endsWith('guest');
            },
          );
      expect(await read(), cookie);
      cookie = 'web_session=refreshed';
      expect(await read(), cookie);
      cookie = 'web_session=guest';
      expect(await read(), isEmpty);
      expect(checked, [
        'web_session=account',
        'web_session=refreshed',
        'web_session=guest'
      ]);
    });

    test('checks the replacement session when it changes during validation',
        () async {
      var cookie = 'web_session=old';
      final checked = <String>[];
      expect(
          await XhsChannelAuthorization.read(
            () async => cookie,
            verify: (value) async {
              checked.add(value);
              cookie = 'web_session=new';
              return value.endsWith('new');
            },
          ),
          'web_session=new');
      expect(checked, ['web_session=old', 'web_session=new']);
    });

    test('disconnect or unconfirmed scope blocks access until confirmed',
        () async {
      var cookie = 'web_session=account';
      Future<String> read() => XhsChannelAuthorization.read(
            () async => cookie,
            verify: (_) async => true,
          );
      expect(await read(), cookie);
      await XhsChannelAuthorization.requireConfirmation();
      expect(await read(), isEmpty);
      cookie = '';
      expect(await read(), isEmpty);
      cookie = 'web_session=account';
      expect(await read(), isEmpty);
      await XhsChannelAuthorization.confirm();
      expect(await read(), cookie);
    });

    test('does not return a session if disconnect races validation', () async {
      final read = XhsChannelAuthorization.read(
        () async => 'web_session=account',
        verify: (_) async {
          await XhsChannelAuthorization.requireConfirmation();
          return true;
        },
      );
      expect(await read, isEmpty);
    });

    test('SSR probe checks login redirect, guest and signed-in states',
        () async {
      final client = Dio();
      addTearDown(client.close);
      var status = 302;
      String? location = '/login?redirect=/explore';
      var html = '';
      var fallbackCalls = 0;
      client.interceptors
          .add(InterceptorsWrapper(onRequest: (request, handler) {
        expect(request.uri, Uri.https('www.xiaohongshu.com', '/explore'));
        expect(request.headers['Cookie'], 'web_session=site-session');
        expect(request.headers['User-Agent'], contains('Mozilla/5.0'));
        expect(request.followRedirects, isFalse);
        handler.resolve(Response(
          requestOptions: request,
          statusCode: status,
          data: html,
          headers: Headers.fromMap({
            if (location != null) 'location': [location]
          }),
        ));
      }));
      Future<bool> verify({bool? fallback}) =>
          XhsChannelAuthorization.checkAccount(
            'web_session=site-session',
            client: client,
            readWebView: () async {
              fallbackCalls++;
              return fallback;
            },
          );
      expect(await verify(), isFalse);
      status = 200;
      location = null;
      html =
          '<script>window.__INITIAL_STATE__={"user":{"loggedIn":false}}</script>';
      expect(await verify(), isFalse);
      html =
          '<script>window.__INITIAL_STATE__={"user":{"loggedIn":true}}</script>';
      expect(await verify(), isTrue);
      expect(fallbackCalls, 0);

      html = '<html>Unexpected page</html>';
      expect(await verify(fallback: true), isTrue);
      status = 406;
      expect(await verify(fallback: false), isFalse);
      status = 503;
      await expectLater(verify(), throwsA(isA<XhsSessionCheckException>()));
      expect(fallbackCalls, 3);
    });
  });

  test(
      'ignores child-frame and cancelled loads but reports main-frame failures',
      () {
    final url = WebUri('https://www.xiaohongshu.com/explore/123');
    bool shouldReport(WebResourceErrorType type, {bool? mainFrame}) =>
        isWebViewMainFrameFailure(
          WebResourceRequest(url: url, isForMainFrame: mainFrame),
          WebResourceError(description: '', type: type),
        );
    expect(
        shouldReport(WebResourceErrorType.CANCELLED, mainFrame: true), isFalse);
    expect(
        shouldReport(WebResourceErrorType.UNKNOWN, mainFrame: false), isFalse);
    expect(shouldReport(WebResourceErrorType.UNKNOWN, mainFrame: true), isTrue);
    expect(shouldReport(WebResourceErrorType.UNKNOWN), isTrue);
  });

  group('CreatorPlatform & Spec', () {
    test('detects Douyin and Xiaohongshu from links and share text', () {
      expect(
        CreatorPlatform.detectFromText('快来看 http://xhslink.com/a/abc123 复制'),
        CreatorPlatform.xiaohongshu,
      );
      expect(
        CreatorPlatform.detectFromText(
            'https://www.xiaohongshu.com/explore/665544332211aabbccddeeff?xsec_token=tok'),
        CreatorPlatform.xiaohongshu,
      );
      expect(
        CreatorPlatform.detectFromText('https://v.douyin.com/abc123/'),
        CreatorPlatform.douyin,
      );
      expect(CreatorPlatform.detectFromText('https://example.com/foo'), isNull);
    });

    test('formats Xiaohongshu cookie header only when web_session is valid',
        () {
      final spec = CreatorPlatformSpec.xiaohongshu;
      expect(
        spec.formatCookieHeader([
          Cookie(name: 'a1', value: 'device123', domain: '.xiaohongshu.com'),
        ]),
        isEmpty,
      );
      expect(
        spec.formatCookieHeader([
          Cookie(name: 'a1', value: 'device123', domain: '.xiaohongshu.com'),
          Cookie(
              name: 'web_session',
              value: 'sess_xyz789',
              domain: '.xiaohongshu.com'),
          Cookie(name: 'sessionid', value: 'douyin_id', domain: '.douyin.com'),
        ]),
        'a1=device123; web_session=sess_xyz789',
      );
    });

    test('allows Xiaohongshu media hosts and picks matching Referer', () {
      final xhsImg =
          Uri.parse('https://sns-webpic-qc.xhscdn.com/20261215/test.jpg');
      final xhsVid =
          Uri.parse('https://sns-video-bd.xhscdn.com/stream/test.mp4');
      final dyVid = Uri.parse('https://v3-web.douyinvod.com/test.mp4');
      expect(CreatorPlatformSpec.isAllowedMediaHost(xhsImg), isTrue);
      expect(CreatorPlatformSpec.isAllowedMediaHost(xhsVid), isTrue);
      expect(CreatorPlatformSpec.isAllowedMediaHost(dyVid), isTrue);
      expect(CreatorPlatformSpec.refererForMediaUri(xhsImg),
          'https://www.xiaohongshu.com/');
      expect(CreatorPlatformSpec.refererForMediaUri(dyVid),
          'https://www.douyin.com/');
    });

    test('builds Xiaohongshu work source URL preserving xsec_token', () {
      expect(
        CreatorPlatformSpec.workSourceUrl(
          channel: 'xiaohongshu',
          sourceWorkId: '665544332211aabbccddeeff',
          isImageOrArticle: true,
          xsecToken: 'AB12+cd=',
        ),
        'https://www.xiaohongshu.com/explore/665544332211aabbccddeeff?xsec_token=AB12%2Bcd%3D&xsec_source=pc_user',
      );
    });
  });

  group('PlatformLoginTransition for Xiaohongshu', () {
    test('detects stable new web_session and rejects old session', () async {
      final transition = PlatformLoginTransition(
        'web_session=old_sess; a1=dev1',
        platform: CreatorPlatform.xiaohongshu,
      );
      await transition.prepare(
        renew: false,
        clear: () async {},
        read: () async => '',
      );
      final t0 = DateTime(2026, 12, 15, 10, 0, 0);
      expect(transition.observe('web_session=old_sess', t0), isFalse);
      expect(transition.observe('web_session=new_sess', t0), isFalse);
      expect(
        transition.observe(
          'web_session=new_sess; a1=dev2',
          t0.add(const Duration(seconds: 2)),
        ),
        isTrue,
      );
      expect(transition.matches('web_session=new_sess'), isTrue);
    });
  });

  group('XhsCreatorService link normalization & parsers', () {
    test('normalizes share text, shortlinks, profile and note URLs', () {
      expect(
        XhsCreatorService.normalizeLink(
            '76 博主发布了笔记 😆 http://xhslink.com/a/xyz123，复制打开'),
        'https://xhslink.com/a/xyz123',
      );
      expect(
        XhsCreatorService.normalizeLink(
            'https://www.xiaohongshu.com/discovery/item/665544332211aabbccddeeff?xsec_token=tok1&foo=bar'),
        'https://www.xiaohongshu.com/explore/665544332211aabbccddeeff?xsec_token=tok1',
      );
      expect(
        XhsCreatorService.normalizeLink(
            'https://www.xiaohongshu.com/user/profile/5f1a2b3c4d5e6f7a8b9c0d1e?xsec_token=utok&xsec_source=pc_search'),
        'https://www.xiaohongshu.com/user/profile/5f1a2b3c4d5e6f7a8b9c0d1e?xsec_token=utok&xsec_source=pc_search',
      );
      expect(
        () =>
            XhsCreatorService.normalizeLink('https://example.com/explore/123'),
        throwsA(isA<CreatorChannelException>()),
      );
    });

    test('parses Chinese shorthand counts', () {
      expect(parseXhsCount('1.2万'), 12000);
      expect(parseXhsCount('3.5w+'), 35000);
      expect(parseXhsCount('1,234'), 1234);
      expect(parseXhsCount(42), 42);
    });

    test('parses image-text note and video note details', () {
      final imageNote = parseXhsNoteItem(
        {
          'id': '665544332211aabbccddeeff',
          'xsec_token': 'tok_img',
          'note_card': {
            'type': 'normal',
            'title': '产品冷启动方法',
            'desc': '先找 10 个付费用户访谈。',
            'tag_list': [
              {'name': '创业'},
              {'name': '需求验证'},
            ],
            'time': 1765760000000,
            'user': {'user_id': 'author_1'},
            'image_list': [
              {'url_default': 'http://sns-webpic-qc.xhscdn.com/a.jpg'},
              {'url_pre': 'https://sns-webpic-qc.xhscdn.com/b.jpg'},
            ],
            'interact_info': {
              'liked_count': '1.5万',
              'comment_count': '320',
              'collected_count': '890',
              'share_count': '45',
            },
          },
        },
        fallbackAuthorId: 'author_1',
      );
      expect(imageNote['type'], 'images');
      expect(imageNote['images'], [
        'https://sns-webpic-qc.xhscdn.com/a.jpg',
        'https://sns-webpic-qc.xhscdn.com/b.jpg',
      ]);
      expect(imageNote['body'], contains('#创业 #需求验证'));
      expect(imageNote['likes'], 15000);
      expect(imageNote['published_at'], 1765760000);
      expect(imageNote['xsec_token'], 'tok_img');
      expect(imageNote.containsKey('media_url'), isFalse);

      final videoNote = parseXhsNoteItem(
        {
          'id': '112233445566aabbccddeeff',
          'note': {
            'type': 'video',
            'title': '视频复盘',
            'desc': '完整复盘逻辑',
            'video': {
              'media': {
                'stream': {
                  'h264': [
                    {'master_url': 'https://sns-video-bd.xhscdn.com/v1.mp4'},
                  ],
                },
              },
            },
          },
        },
        fallbackAuthorId: 'author_1',
      );
      expect(videoNote['type'], 'video');
      expect(videoNote['media_url'], 'https://sns-video-bd.xhscdn.com/v1.mp4');
      expect(videoNote['images'], isEmpty);
    });

    test('parses profile snapshot and string-cursor pagination', () async {
      final snapshot = parseXhsProfileSnapshot(
        {
          'user': {
            'userPageData': {
              'basicInfo': {
                'nickname': '测试小红书博主',
                'desc': '专注独立开发',
                'imageb': 'https://sns-avatar-qc.xhscdn.com/avatar.jpg',
                'gender': 1,
              },
              'interactions': [
                {'type': 'fans', 'name': '粉丝', 'count': '2.3万'},
              ],
            },
          },
        },
        authorId: 'u_xhs_1',
        capturedUserPosted: {
          'data': {
            'has_more': true,
            'cursor': 'cursor_page_2',
            'notes': [
              {
                'note_id': 'n1',
                'display_title': '第一篇',
                'type': 'normal',
                'xsec_token': 't1',
              },
            ],
          },
        },
      );
      expect(snapshot['channel'], 'xiaohongshu');
      expect((snapshot['author'] as Map)['name'], '测试小红书博主');
      expect((snapshot['author'] as Map)['followers'], 23000);
      expect(snapshot['next_cursor'], 'cursor_page_2');

      final collected = await collectCreatorWorks(
        authorId: 'u_xhs_1',
        initialCursor: '',
        fetch: (cursor, count) async {
          if (cursor == '') {
            return {
              'author': {'id': 'u_xhs_1', 'name': '测试小红书博主'},
              'next_cursor': 'cursor_2',
              'posts': [
                {'id': 'n1', 'published_at': 200},
              ],
            };
          }
          return {
            'author': {'id': 'u_xhs_1', 'profile_complete': false},
            'next_cursor': null,
            'posts': [
              {'id': 'n2', 'published_at': 100},
            ],
          };
        },
      );
      expect(collected.works.map((w) => w['id']), ['n1', 'n2']);
    });

    test('parseVideoLinks accepts both Douyin and Xiaohongshu note links', () {
      final parsed = parseVideoLinks(
        'https://www.douyin.com/video/7400000000000000001\n'
        'https://www.xiaohongshu.com/explore/665544332211aabbccddeeff?xsec_token=tok\n'
        'https://www.xiaohongshu.com/user/profile/5f1a2b3c4d5e6f7a8b9c0d1e',
      );
      expect(parsed.links, [
        'https://www.douyin.com/video/7400000000000000001',
        'https://www.xiaohongshu.com/explore/665544332211aabbccddeeff?xsec_token=tok',
      ]);
      expect(parsed.skipped, 1);
    });
  });
}
