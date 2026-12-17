import 'dart:async';
import 'dart:collection';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/creator_platform.dart';
import '../../core/platform_session_store.dart';
import '../../core/platform_webview_env.dart';
import 'xhs_web_login.dart';

class XhsSessionCheckException implements Exception {
  const XhsSessionCheckException();

  String get message => '暂时无法验证小红书登录状态，请检查网络后重试。';
}

/// A site-issued web_session is also present for guests. Confirm the account
/// state using the current WebView cookies, including after cookie renewal.
class XhsChannelAuthorization {
  static const _key = 'creator_roundtable.xhs.requires_confirmation';
  static const _verifyCacheTtl = Duration(minutes: 5);
  static String? _verifiedSession;
  static DateTime? _verifiedAt;
  static final _http = Dio();
  static final exploreUri =
      Uri.parse(CreatorPlatformSpec.xiaohongshu.cookieReadUrl);

  static Future<String> read(
    Future<String> Function() readCookie, {
    required Future<bool> Function(String cookie) verify,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_key) == true) return '';
    var cookie = await readCookie();
    for (var attempt = 0; attempt < 2; attempt++) {
      if (cookie.isEmpty || prefs.getBool(_key) == true) return '';
      final sid = _sessionId(cookie);
      if (sid != null &&
          sid == _verifiedSession &&
          _verifiedAt != null &&
          DateTime.now().difference(_verifiedAt!) < _verifyCacheTtl) {
        return cookie;
      }
      final signedIn = await verify(cookie);
      final current = await readCookie();
      if (prefs.getBool(_key) == true) return '';
      if (_sessionId(cookie) == _sessionId(current)) {
        if (signedIn) {
          _verifiedSession = _sessionId(current);
          _verifiedAt = DateTime.now();
          return current;
        }
        return '';
      }
      cookie = current;
    }
    if (cookie.isEmpty) return '';
    throw const XhsSessionCheckException();
  }

  static String? _sessionId(String header) => header
      .split(';')
      .map((field) => field.trimLeft())
      .where((field) => field.startsWith('web_session='))
      .firstOrNull;

  static Future<bool> checkAccount(
    String cookie, {
    Dio? client,
    Future<bool?> Function()? readWebView,
  }) async {
    if (cookie.isEmpty) return false;
    final result = await _probeExplore(cookie, client ?? _http);
    if (result != null) return result;
    final webLogin = await readWebView?.call();
    if (webLogin != null) return webLogin;
    throw const XhsSessionCheckException();
  }

  static Future<bool?> _probeExplore(String cookie, Dio http) async {
    const timeout = Duration(seconds: 8);
    final cancel = CancelToken();
    try {
      final response = await http
          .getUri<String>(
            exploreUri,
            cancelToken: cancel,
            options: Options(
              headers: {
                'Cookie': cookie,
                'Accept': 'text/html,application/xhtml+xml',
                'User-Agent': CreatorPlatformSpec.desktopUserAgent,
                'Referer': CreatorPlatformSpec.xiaohongshu.referer,
              },
              followRedirects: false,
              responseType: ResponseType.plain,
              validateStatus: (_) => true,
            ),
          )
          .timeout(timeout);
      if (response.statusCode == 302) {
        final location = Uri.tryParse(response.headers.value('location') ?? '');
        if (location != null) {
          final target = exploreUri.resolveUri(location);
          if (target.scheme == 'https' &&
              (target.host == 'www.xiaohongshu.com' ||
                  target.host == 'xiaohongshu.com') &&
              (target.path == '/login' || target.path.startsWith('/login/'))) {
            return false;
          }
        }
      }
      final html = response.data;
      if (response.statusCode == 200 && html != null) return xhsSsrLogin(html);
      return null;
    } on DioException {
      return null;
    } on TimeoutException {
      cancel.cancel();
      return null;
    }
  }

  static void clearCache() {
    _verifiedSession = null;
    _verifiedAt = null;
  }

  static Future<void> requireConfirmation() async {
    clearCache();
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setBool(_key, true)) {
      throw const XhsSessionCheckException();
    }
  }

  static Future<void> confirm([String? cookie]) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_key) && !await prefs.remove(_key)) {
      throw const XhsSessionCheckException();
    }
    final sid = cookie == null ? null : _sessionId(cookie);
    _verifiedSession = sid;
    _verifiedAt = sid == null ? null : DateTime.now();
  }
}

Future<String> readXhsChannelSession() => XhsChannelAuthorization.read(
      () => readPlatformLoginCookie(CreatorPlatform.xiaohongshu),
      verify: (cookie) => XhsChannelAuthorization.checkAccount(
        cookie,
        readWebView: _readXhsLoginInSharedWebView,
      ),
    );

Future<bool?>? _pendingXhsWebLogin;

Future<bool?> _readXhsLoginInSharedWebView() async {
  final pending = _pendingXhsWebLogin ??= _probeXhsWebView();
  try {
    return await pending;
  } finally {
    if (identical(_pendingXhsWebLogin, pending)) _pendingXhsWebLogin = null;
  }
}

Future<bool?> _probeXhsWebView() async {
  if (InAppWebViewPlatform.instance == null) return null;
  final environment =
      await CreatorWebViewEnvironment.forPlatform(CreatorPlatform.xiaohongshu)
          .load();
  final controller = Completer<InAppWebViewController?>();
  final view = HeadlessInAppWebView(
    webViewEnvironment: environment,
    initialUrlRequest:
        URLRequest(url: WebUri(XhsChannelAuthorization.exploreUri.toString())),
    initialSettings: platformLoginWebSettings(CreatorPlatform.xiaohongshu),
    initialUserScripts: UnmodifiableListView([xhsLoginUserScript()]),
    shouldOverrideUrlLoading: (_, action) async =>
        !action.isForMainFrame || _isXhsPage(action.request.url)
            ? NavigationActionPolicy.ALLOW
            : NavigationActionPolicy.CANCEL,
    onPageCommitVisible: (web, _) {
      if (!controller.isCompleted) controller.complete(web);
    },
    onLoadStop: (web, _) {
      if (!controller.isCompleted) controller.complete(web);
    },
    onReceivedError: (_, request, error) {
      if (!controller.isCompleted &&
          isWebViewMainFrameFailure(request, error)) {
        controller.complete(null);
      }
    },
  );
  final elapsed = Stopwatch()..start();
  const budget = Duration(seconds: 12);
  Duration remaining() => budget - elapsed.elapsed;
  bool? lastLogin;
  try {
    await view.run().timeout(remaining());
    final web = await controller.future.timeout(remaining());
    if (web == null) return null;
    while (elapsed.elapsed < budget) {
      final (signedIn: login, qrSucceeded: _) =
          await readXhsWebLogin(web).timeout(remaining());
      if (login == true) return true;
      lastLogin = login ?? lastLogin;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return lastLogin;
  } on TimeoutException {
    return lastLogin;
  } on PlatformException {
    return null;
  } finally {
    try {
      await view.dispose().timeout(const Duration(seconds: 1));
    } on TimeoutException {
      // The authorization result is independent of native disposal.
    } on PlatformException {
      // The native process may already have released the view.
    }
  }
}

bool _isXhsPage(WebUri? url) =>
    url != null &&
    url.scheme == 'https' &&
    (url.host == 'www.xiaohongshu.com' || url.host == 'xiaohongshu.com');
