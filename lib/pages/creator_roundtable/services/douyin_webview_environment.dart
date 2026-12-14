import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

class DouyinWebViewException implements Exception {
  const DouyinWebViewException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The login view and all session operations must use the same WebView2
/// profile. Keep it separate from file previews and the read-only install dir.
class DouyinWebViewEnvironment {
  DouyinWebViewEnvironment({
    required this.isWindows,
    this.cacheDirectory = getApplicationCacheDirectory,
  });

  static final shared = DouyinWebViewEnvironment(isWindows: Platform.isWindows);

  final bool isWindows;
  final Future<Directory> Function() cacheDirectory;
  Future<WebViewEnvironment>? _windows;
  CookieManager? _manager;

  Future<CookieManager> cookies() async {
    final environment = await load();
    return _manager ??= CookieManager.instance(webViewEnvironment: environment);
  }

  Future<void> clearLogin() async {
    final manager = await cookies();
    if (isWindows) {
      // Only this dedicated Douyin profile can be cleared wholesale. This
      // includes sign-in cookies scoped to other paths and subdomains.
      if (!await manager.deleteAllCookies()) {
        throw const DouyinWebViewException('无法退出应用内的抖音账号，请重试。');
      }
      return;
    }
    // Other platforms share their default cookie store with other WebViews.
    final home = WebUri('https://www.douyin.com/');
    for (final cookie in await manager.getCookies(url: home)) {
      final domain = (cookie.domain ?? '').replaceFirst(RegExp(r'^\.'), '');
      if (domain != 'douyin.com' && !domain.endsWith('.douyin.com')) continue;
      await manager.deleteCookie(
          url: home,
          name: cookie.name,
          domain: cookie.domain,
          path: cookie.path ?? '/');
    }
  }

  Future<WebViewEnvironment?> load() async {
    if (!isWindows) return null;
    final pending = _windows ??= _create().timeout(const Duration(seconds: 15));
    try {
      return await pending;
    } catch (error) {
      if (identical(_windows, pending)) _windows = null;
      if (error is DouyinWebViewException) rethrow;
      throw const DouyinWebViewException(
          '无法启动抖音登录页，请检查 Microsoft Edge WebView2 运行时后重试。');
    }
  }

  Future<WebViewEnvironment> _create() async {
    final version = await WebViewEnvironment.getAvailableVersion();
    if (version == null || version.isEmpty) {
      throw const DouyinWebViewException(
          '抖音登录需要 Microsoft Edge WebView2 运行时，请安装后重试。');
    }
    final Directory profile;
    try {
      final root = await cacheDirectory();
      if (!root.isAbsolute) throw const FileSystemException();
      profile = Directory.fromUri(root.uri.resolve('douyin-webview2'));
      await profile.create(recursive: true);
    } catch (_) {
      throw const DouyinWebViewException('无法创建抖音登录数据目录，请检查当前用户的写入权限和磁盘空间。');
    }
    return WebViewEnvironment.create(
        settings: WebViewEnvironmentSettings(userDataFolder: profile.path));
  }
}
