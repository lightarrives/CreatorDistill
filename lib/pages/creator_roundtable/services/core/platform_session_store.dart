import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'creator_platform.dart';
import 'platform_webview_env.dart';

Future<void>? _macOsCookieStoreReady;

Future<void> ensureMacOsCookieStoreReady() {
  if (!Platform.isMacOS) return Future<void>.value();
  return _macOsCookieStoreReady ??= () async {
    try {
      await const MethodChannel('cn.qkfintech.zhiban/local-documents')
          .invokeMethod<bool>('ensureWebKitCookieStoreReady');
    } on MissingPluginException {
      // Widget tests or environments without the macOS runner skip warmup.
    } on PlatformException {
      // Fall back to direct CookieManager lookup below.
    }
  }();
}

Future<String> readPlatformLoginCookie(CreatorPlatform platform) async {
  final spec = platform.spec;
  if (InAppWebViewPlatform.instance == null) {
    throw MissingPluginException('当前环境不支持内置${spec.label}登录');
  }
  await ensureMacOsCookieStoreReady();
  final manager =
      await CreatorWebViewEnvironment.forPlatform(platform).cookies();
  final url = WebUri(spec.cookieReadUrl);
  final first = spec.formatCookieHeader(await manager.getCookies(url: url));
  if (first.isNotEmpty) return first;
  // macOS WKHTTPCookieStore can transiently return empty right after launch or
  // WebView teardown before hydrating persistent cookies from disk.
  await Future<void>.delayed(const Duration(milliseconds: 150));
  return spec.formatCookieHeader(await manager.getCookies(url: url));
}

InAppWebViewSettings platformLoginWebSettings(CreatorPlatform platform) =>
    InAppWebViewSettings(
      // Xiaohongshu's login page uses the browser identity to select its UI.
      userAgent: Platform.isMacOS && platform == CreatorPlatform.xiaohongshu
          ? null
          : CreatorPlatformSpec.desktopUserAgent,
      useShouldOverrideUrlLoading: true,
      mediaPlaybackRequiresUserGesture: true,
      // On macOS, the default WKWebsiteDataStore is also CookieManager's store.
      // Importing HTTPCookieStorage.shared is a separate operation.
      cacheEnabled: true,
      incognito: false,
      domStorageEnabled: true,
    );
