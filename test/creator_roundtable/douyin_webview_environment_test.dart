import 'dart:io';

import 'package:creator_distill/pages/creator_roundtable/services/core/platform_webview_env.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
// Exercise the Windows plugin's real Dart channel serialization on all hosts.
// ignore: depend_on_referenced_packages
import 'package:flutter_inappwebview_windows/flutter_inappwebview_windows.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const environmentChannel =
      MethodChannel('com.pichillilorenzo/flutter_webview_environment');
  const cookieChannel =
      MethodChannel('com.pichillilorenzo/flutter_inappwebview_cookiemanager');
  late Directory root;
  late CreatorWebViewEnvironment session;
  late List<MethodCall> creates;
  late List<MethodCall> cookies;
  late String? version;
  late bool failCreate;

  setUp(() async {
    WindowsInAppWebViewPlatform.registerWith();
    root = await Directory.systemTemp.createTemp('博主蒸馏 登录 ');
    session = CreatorWebViewEnvironment(
        isWindows: true, cacheDirectory: () async => root);
    creates = [];
    cookies = [];
    version = '130.0.0.0';
    failCreate = false;
    messenger.setMockMethodCallHandler(environmentChannel, (call) async {
      if (call.method == 'getAvailableVersion') return version;
      expect(call.method, 'create');
      creates.add(call);
      if (failCreate) throw PlatformException(code: '0');
      return true;
    });
    messenger.setMockMethodCallHandler(cookieChannel, (call) async {
      cookies.add(call);
      return call.method == 'getCookies' ? [] : true;
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(environmentChannel, null);
    messenger.setMockMethodCallHandler(cookieChannel, null);
    await root.delete(recursive: true);
  });

  test('Windows 并发读取登录状态和扫码共用同一用户目录，退出也使用同一环境', () async {
    final pending = session.cookies();
    final environment = (await session.load())!;
    final manager = await pending;
    expect(await session.load(), same(environment));
    final args = creates.single.arguments as Map;
    expect(args['id'], environment.id);
    final folder = Directory(args['settings']['userDataFolder'] as String);
    expect(folder.uri, root.uri.resolve('douyin-webview2/'));
    expect(await folder.exists(), isTrue);
    final url = WebUri('https://www.douyin.com/');
    await manager.getCookies(url: url);
    await (await session.cookies()).deleteCookie(url: url, name: 'test');
    expect(cookies.map((call) => call.method), ['getCookies', 'deleteCookie']);
    for (final call in cookies) {
      expect(call.arguments['webViewEnvironmentId'], environment.id);
    }
  });

  test('Windows 重新授权仅清空抖音专用环境', () async {
    final environment = (await session.load())!;
    await session.clearLogin();
    expect(cookies.single.method, 'deleteAllCookies');
    expect(cookies.single.arguments['webViewEnvironmentId'], environment.id);
  });

  test('WebView2 创建失败时不访问默认目录，重试可恢复', () async {
    failCreate = true;
    await expectLater(
        session.cookies(), throwsA(isA<PlatformWebViewException>()));
    expect(cookies, isEmpty);
    failCreate = false;
    final environment = await session.load();
    expect(creates, hasLength(2));
    expect(environment!.id, creates.last.arguments['id']);
  });

  test('运行时缺失和目录不可用分别提示，不回退到安装目录', () async {
    version = null;
    await expectLater(
        session.load(),
        throwsA(isA<PlatformWebViewException>()
            .having((e) => e.message, 'message', contains('运行时'))));
    version = '130.0.0.0';
    await File.fromUri(root.uri.resolve('douyin-webview2')).create();
    await expectLater(
        session.load(),
        throwsA(isA<PlatformWebViewException>()
            .having((e) => e.message, 'message', contains('写入权限'))));
    expect(creates, isEmpty);
  });

  test('非 Windows 平台保留系统默认环境', () async {
    expect(await CreatorWebViewEnvironment(isWindows: false).load(), isNull);
    expect(creates, isEmpty);
  });
}
