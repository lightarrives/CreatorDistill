import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

import 'creator_platform.dart';

class PlatformWebViewException implements Exception {
  const PlatformWebViewException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The login view and all session operations for a platform must use the same
/// WebView2 profile on Windows, separate from file previews and other platforms.
class CreatorWebViewEnvironment {
  CreatorWebViewEnvironment({
    required this.isWindows,
    this.platform = CreatorPlatform.douyin,
    this.cacheDirectory = getApplicationCacheDirectory,
  });

  static final Map<CreatorPlatform, CreatorWebViewEnvironment> _instances = {
    for (final platform in CreatorPlatform.values)
      platform: CreatorWebViewEnvironment(
        isWindows: Platform.isWindows,
        platform: platform,
      ),
  };

  static CreatorWebViewEnvironment forPlatform(CreatorPlatform platform) =>
      _instances[platform]!;

  final bool isWindows;
  final CreatorPlatform platform;
  final Future<Directory> Function() cacheDirectory;
  Future<WebViewEnvironment>? _windows;
  CookieManager? _manager;

  CreatorPlatformSpec get _spec => platform.spec;

  Future<CookieManager> cookies() async {
    final environment = await load();
    return _manager ??= CookieManager.instance(webViewEnvironment: environment);
  }

  Future<void> clearLogin() async {
    final manager = await cookies();
    if (isWindows) {
      // Only this dedicated platform profile can be cleared wholesale. This
      // includes sign-in cookies scoped to other paths and subdomains.
      if (!await manager.deleteAllCookies()) {
        throw PlatformWebViewException('无法退出应用内的${_spec.label}账号，请重试。');
      }
      return;
    }
    // Other platforms share their default cookie store with other WebViews.
    final home = WebUri(_spec.homeUrl);
    final storedCookies = Platform.isMacOS && _spec.clearCookiesAcrossPaths
        ? await manager.getAllCookies()
        : await manager.getCookies(url: home);
    for (final cookie in storedCookies) {
      if (!_spec.isOwnedCookieDomain(cookie.domain)) continue;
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
      if (error is PlatformWebViewException) rethrow;
      throw PlatformWebViewException(
          '无法启动${_spec.label}登录页，请检查 Microsoft Edge WebView2 运行时后重试。');
    }
  }

  Future<WebViewEnvironment> _create() async {
    final version = await WebViewEnvironment.getAvailableVersion();
    if (version == null || version.isEmpty) {
      throw PlatformWebViewException(
          '${_spec.label}登录需要 Microsoft Edge WebView2 运行时，请安装后重试。');
    }
    final Directory profile;
    try {
      final root = await cacheDirectory();
      if (!root.isAbsolute) throw const FileSystemException();
      profile = Directory.fromUri(root.uri.resolve(_spec.windowsProfileDir));
      await profile.create(recursive: true);
    } catch (_) {
      throw PlatformWebViewException(
          '无法创建${_spec.label}登录数据目录，请检查当前用户的写入权限和磁盘空间。');
    }
    return WebViewEnvironment.create(
        settings: WebViewEnvironmentSettings(userDataFolder: profile.path));
  }
}
