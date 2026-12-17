import 'dart:io';

import 'package:creator_distill/pages/creator_roundtable/services/channels/xiaohongshu/xhs_session_verifier.dart';
import 'package:creator_distill/pages/creator_roundtable/platform_auth_dialog.dart';
import 'package:creator_distill/pages/creator_roundtable/services/core/creator_platform.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zhiban_ui/widgets/ui_sheet_header.dart';

class _AuthorizationPlatform extends InAppWebViewPlatform {
  final views = <_AuthorizationView>[];
  bool guest = true;
  bool qrSucceeded = false;
  String cookieValue = 'test-session';
  int accountChecks = 0;

  @override
  PlatformCookieManager createPlatformCookieManager(
    PlatformCookieManagerCreationParams params,
  ) => _AuthorizationCookies(params, () => cookieValue);

  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    PlatformInAppWebViewWidgetCreationParams params,
  ) {
    final view = _AuthorizationView(params, this);
    views.add(view);
    return view;
  }
}

class _AuthorizationCookies extends PlatformCookieManager {
  _AuthorizationCookies(super.params, this.cookieValue) : super.implementation();
  final String Function() cookieValue;

  @override
  Future<List<Cookie>> getCookies({
    required WebUri url,
    @Deprecated('Use webViewController') PlatformInAppWebViewController? iosBelow11WebViewController,
    PlatformInAppWebViewController? webViewController,
  }) async => [Cookie(name: 'web_session', value: cookieValue())];
}

class _AuthorizationView extends PlatformInAppWebViewWidget {
  _AuthorizationView(super.params, this.owner) : super.implementation();
  final _AuthorizationPlatform owner;

  late final _controller = controllerFromPlatform<InAppWebViewController>(
    _AuthorizationController(owner),
  );

  void created() => params.onWebViewCreated?.call(_controller);
  void progress(int progress) => params.onProgressChanged?.call(_controller, progress);
  void committed(String url) => params.onPageCommitVisible?.call(_controller, WebUri(url));
  void loaded(String url) => params.onLoadStop?.call(_controller, WebUri(url));
  Future<NavigationActionPolicy?> navigate(String url, {required bool main}) async =>
      params.shouldOverrideUrlLoading?.call(_controller, NavigationAction(
        request: URLRequest(url: WebUri(url)), isForMainFrame: main,
      ));

  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) =>
      params.controllerFromPlatform!(controller) as T;

  @override
  Widget build(BuildContext context) => const SizedBox.expand();

  @override
  void dispose() {}
}

class _AuthorizationController extends PlatformInAppWebViewController {
  _AuthorizationController(this.owner)
      : super.implementation(const PlatformInAppWebViewControllerCreationParams(id: 'auth'));
  final _AuthorizationPlatform owner;

  @override
  Future<dynamic> evaluateJavascript({required String source, ContentWorld? contentWorld}) async {
    owner.accountChecks++;
    return {
      'account': {'success': true, 'code': 0, 'data': {'guest': owner.guest}},
      'qrSucceeded': owner.qrSucceeded,
      // The live guest response takes precedence over stale page state.
      'user': {'loggedIn': true},
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const localDocuments = MethodChannel('cn.qkfintech.zhiban/local-documents');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final platform = _AuthorizationPlatform();

  setUp(() {
    messenger.setMockMethodCallHandler(localDocuments, (_) async => true);
    SharedPreferences.setMockInitialValues({});
    final previous = InAppWebViewPlatform.instance;
    platform.views.clear();
    platform.guest = true;
    platform.qrSucceeded = false;
    platform.cookieValue = 'test-session';
    platform.accountChecks = 0;
    InAppWebViewPlatform.instance = platform;
    if (previous != null) {
      addTearDown(() => InAppWebViewPlatform.instance = previous);
    }
  });

  tearDown(() => messenger.setMockMethodCallHandler(localDocuments, null));
  setUpAll(() async {
    messenger.setMockMethodCallHandler(localDocuments, (_) async => true);
    await ensureMacOsCookieStoreReady();
  });

  Future<void> tapAsync(WidgetTester tester, String label) async {
    await tester.runAsync(() async {
      await tester.tap(find.text(label));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester,
    CreatorPlatform channel, {
    Future<bool> Function(String cookie)? verifyXhsSession,
  }) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => PlatformAuthorizationDialog(
            platform: channel,
            priorSession: '',
            verifyXhsSession: verifyXhsSession ?? XhsChannelAuthorization.checkAccount,
          ),
        ),
        child: const Text('授权入口'),
      ),
    ))));
    await tester.tap(find.text('授权入口'));
    await tester.pumpAndSettle();
    await tapAsync(tester, '前往授权');
  }

  for (final channel in CreatorPlatform.values) {
    testWidgets('${channel.id} authorization page can retry after timeout', (tester) async {
      await open(tester, channel);
      expect(find.text('正在加载${channel.label}授权页…'), findsOneWidget);
      expect(platform.views, hasLength(1));
      // Start the page watchdog inside the widget test's fake clock.
      platform.views.single.progress(1);
      await tester.pump(const Duration(seconds: 21));
      expect(find.text('加载${channel.label}授权页超时，请检查网络后重试。'), findsOneWidget);
      expect(platform.views, hasLength(1));
      await tapAsync(tester, '重新加载');
      expect(platform.views, hasLength(2));
      expect(find.text('正在加载${channel.label}授权页…'), findsOneWidget);
      platform.views.last.loaded(channel.spec.loginUrl);
      await tester.pumpAndSettle();
      expect(find.text('正在加载${channel.label}授权页…'), findsNothing);
      await tester.tap(find.text('上一步'));
      await tester.pumpAndSettle();
    });

    testWidgets('${channel.id} preserves frame navigation and rendering without onLoadStop', (tester) async {
      await open(tester, channel);
      final view = platform.views.single;
      expect(view.params.initialUrlRequest?.url.toString(),
          channel == CreatorPlatform.xiaohongshu
              ? 'https://www.xiaohongshu.com/login'
              : 'https://www.douyin.com/');
      final settings = view.params.initialSettings!;
      expect(settings.userAgent,
          Platform.isMacOS && channel == CreatorPlatform.xiaohongshu
              ? isNull
              : CreatorPlatformSpec.desktopUserAgent);
      expect(settings.incognito, isFalse);
      expect(settings.cacheEnabled, isTrue);
      expect(settings.domStorageEnabled, isTrue);
      const external = 'https://example.invalid/frame';
      expect(await view.navigate(external, main: false), NavigationActionPolicy.ALLOW);
      expect(await view.navigate(external, main: true), NavigationActionPolicy.CANCEL);
      expect(await view.navigate(channel.spec.loginUrl, main: true), NavigationActionPolicy.ALLOW);
      view.created();
      await tester.pump(const Duration(seconds: 15));
      view.progress(25);
      await tester.pump(const Duration(seconds: 15));
      expect(find.text('重新加载'), findsNothing);
      view.committed(channel.spec.loginUrl);
      await tester.pump(const Duration(seconds: 21));
      expect(find.text('正在加载${channel.label}授权页…'), findsNothing);
      expect(find.text('重新加载'), findsNothing);
      expect(platform.views, [view]);
      await tester.tap(find.text('上一步'));
      await tester.pumpAndSettle();
    });
  }

  for (final rotateCookie in [false, true]) {
    testWidgets('XHS rechecks stale guest state after login signal (rotate: $rotateCookie)',
        (tester) async {
      const channel = CreatorPlatform.xiaohongshu;
      var serverSignedIn = false;
      final checked = <String>[];
      await open(tester, channel, verifyXhsSession: (cookie) async {
        checked.add(cookie);
        return serverSignedIn;
      });

      Future<void> poll() async {
        await tester.runAsync(() async {
          platform.views.single.committed(channel.spec.loginUrl);
          await Future<void>.delayed(Duration.zero);
        });
      }

      await poll();
      await tester.pump();
      expect(checked, isEmpty);
      expect(find.text('已检测到网页登录'), findsNothing);

      if (rotateCookie) {
        platform.cookieValue = 'rotated-session';
      } else {
        platform.qrSucceeded = true;
      }
      await poll();
      await tester.pump();
      expect(checked, hasLength(1));
      expect(checked.single, 'web_session=${platform.cookieValue}');
      expect(find.text('已检测到网页登录'), findsNothing);

      serverSignedIn = true;
      await poll();
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await poll();
      await tester.pumpAndSettle();
      expect(find.text('已检测到网页登录'), findsOneWidget);
      expect(checked, hasLength(2));

      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, '确认范围'),
      );
      await tester.runAsync(() async {
        button.onPressed!();
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pumpAndSettle();
      expect(find.text('小红书已连接'), findsOneWidget);
      expect(checked, hasLength(3));
    });
  }

  for (final confirm in [false, true]) {
    testWidgets('Xiaohongshu writes authorization only after scope confirmation ($confirm)', (tester) async {
      const channel = CreatorPlatform.xiaohongshu;
      await open(tester, channel);
      final hook = platform.views.single.params.initialUserScripts!.single;
      expect(hook.injectionTime, UserScriptInjectionTime.AT_DOCUMENT_START);
      expect(hook.forMainFrameOnly, isTrue);
      Future<void> checkAccount() async {
        platform.views.last.committed(channel.spec.loginUrl);
        await Future<void>.delayed(Duration.zero);
      }
      await tester.runAsync(checkAccount);
      await tester.pump();
      expect(platform.accountChecks, greaterThan(0));
      expect(find.text('已检测到网页登录'), findsNothing);

      platform.guest = false;
      await tester.runAsync(() async {
        await checkAccount();
        // The session transition measures stability in wall-clock time.
        await Future<void>.delayed(const Duration(seconds: 1));
        await checkAccount();
      });
      await tester.pumpAndSettle();
      expect(find.text('已检测到网页登录'), findsOneWidget);
      expect(find.byType(InAppWebView, skipOffstage: false), findsOneWidget);

      Future<String> session() => XhsChannelAuthorization.read(
        () => readPlatformLoginCookie(channel),
        verify: (_) async => !platform.guest,
      );
      expect(await tester.runAsync(session), isEmpty);
      if (confirm) {
        final button = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, '确认范围'),
        );
        await tester.runAsync(() async {
          button.onPressed!();
          await Future<void>.delayed(Duration.zero);
        });
        await tester.pumpAndSettle();
        expect(find.text('${channel.label}已连接'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, '完成'));
      } else {
        tester.widget<UiSheetHeader>(find.byType(UiSheetHeader)).onClose!();
      }
      await tester.pumpAndSettle();
      expect(await tester.runAsync(session),
          confirm ? 'web_session=test-session' : isEmpty);
    });
  }
}
