import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Supported creator platforms for authorization, import, sync, and analysis.
enum CreatorPlatform {
  douyin,
  xiaohongshu;

  String get id => spec.id;
  String get label => spec.label;
  CreatorPlatformSpec get spec => CreatorPlatformSpec.of(this);

  static bool isSupportedChannel(Object? channel) => switch (channel) {
        String s =>
          const {'douyin', 'xiaohongshu'}.contains(s.trim().toLowerCase()),
        _ => false,
      };

  static CreatorPlatform fromChannel(String? channel) =>
      switch (channel?.trim().toLowerCase()) {
        'xiaohongshu' => CreatorPlatform.xiaohongshu,
        _ => CreatorPlatform.douyin,
      };

  static CreatorPlatform? detectFromText(String text) {
    final decoded = text.replaceAllMapped(
      RegExp(r'(https?)\\?:\\?/\\?/'),
      (match) => '${match[1]}://',
    );
    for (final match
        in RegExp(r'https?://[^\s<>"\u3000，。；、！》」】]+').allMatches(decoded)) {
      final raw = match.group(0)!.replaceAll(RegExp(r'[，。；！）》」】)]+$'), '');
      final uri = Uri.tryParse(raw);
      final host = uri?.host.toLowerCase() ?? '';
      if (host.isEmpty) continue;
      if (host == 'xhslink.com' ||
          host == 'xiaohongshu.com' ||
          host.endsWith('.xiaohongshu.com')) {
        return CreatorPlatform.xiaohongshu;
      }
      if (host == 'v.douyin.com' ||
          host == 'douyin.com' ||
          host.endsWith('.douyin.com') ||
          host == 'iesdouyin.com' ||
          host.endsWith('.iesdouyin.com')) {
        return CreatorPlatform.douyin;
      }
    }
    return null;
  }
}

/// Strategy specification for a single creator platform.
class CreatorPlatformSpec {
  const CreatorPlatformSpec({
    required this.platform,
    required this.id,
    required this.label,
    required this.assetFile,
    required this.homeUrl,
    required this.referer,
    required this.windowsProfileDir,
    required this.cookieDomains,
    required this.allowedLoginHosts,
    required this.sessionCookieNames,
    required this.mediaHostSuffixes,
    required this.extraLoginNotice,
    String? loginUrl,
    String? cookieReadUrl,
    this.clearCookiesAcrossPaths = false,
  })  : loginUrl = loginUrl ?? homeUrl,
        cookieReadUrl = cookieReadUrl ?? homeUrl;

  static const desktopUserAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
      'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36';

  final CreatorPlatform platform;
  final String id;
  final String label;
  final String assetFile;
  final String homeUrl;
  final String loginUrl;
  final String cookieReadUrl;
  final bool clearCookiesAcrossPaths;
  final String referer;
  final String windowsProfileDir;
  final Set<String> cookieDomains;
  final Set<String> allowedLoginHosts;
  final Set<String> sessionCookieNames;
  final List<String> mediaHostSuffixes;
  final String? extraLoginNotice;

  static const douyin = CreatorPlatformSpec(
    platform: CreatorPlatform.douyin,
    id: 'douyin',
    label: '抖音',
    assetFile: 'douyin.png',
    homeUrl: 'https://www.douyin.com/',
    referer: 'https://www.douyin.com/',
    windowsProfileDir: 'douyin-webview2',
    cookieDomains: {'douyin.com'},
    allowedLoginHosts: {'douyin.com', 'iesdouyin.com'},
    sessionCookieNames: {'sessionid', 'sessionid_ss'},
    mediaHostSuffixes: [
      'douyinvod.com',
      'douyinvod.net',
      'douyin.com',
      'douyinstatic.com',
      'amemv.com',
      'bytecdn.cn',
      'snssdk.com',
      'douyinpic.com',
      'douyincdn.com',
      'byteimg.com',
      'zjcdn.com',
    ],
    extraLoginNotice: null,
  );

  static const xiaohongshu = CreatorPlatformSpec(
    platform: CreatorPlatform.xiaohongshu,
    id: 'xiaohongshu',
    label: '小红书',
    assetFile: 'red.svg',
    homeUrl: 'https://www.xiaohongshu.com/',
    loginUrl: 'https://www.xiaohongshu.com/login',
    cookieReadUrl: 'https://www.xiaohongshu.com/explore',
    clearCookiesAcrossPaths: true,
    referer: 'https://www.xiaohongshu.com/',
    windowsProfileDir: 'xhs-webview2',
    cookieDomains: {'xiaohongshu.com'},
    allowedLoginHosts: {'xiaohongshu.com', 'xhscdn.com'},
    sessionCookieNames: {'web_session'},
    mediaHostSuffixes: [
      'xhscdn.com',
      'xiaohongshu.com',
    ],
    extraLoginNotice: '小红书网页端同一账号同时只能在一处在线，请避免在其他浏览器重复登录同一账号，否则会导致本机授权失效。',
  );

  static CreatorPlatformSpec of(CreatorPlatform platform) => switch (platform) {
        CreatorPlatform.douyin => douyin,
        CreatorPlatform.xiaohongshu => xiaohongshu,
      };

  bool isAllowedLoginHost(String host) {
    final lower = host.toLowerCase();
    return allowedLoginHosts
        .any((domain) => lower == domain || lower.endsWith('.$domain'));
  }

  bool isOwnedCookieDomain(String? rawDomain) {
    final domain =
        (rawDomain ?? '').replaceFirst(RegExp(r'^\.'), '').toLowerCase();
    return cookieDomains
        .any((allowed) => domain == allowed || domain.endsWith('.$allowed'));
  }

  bool isSessionCookieName(String name) => sessionCookieNames.contains(name);

  static bool isValidSessionValue(String value) {
    const deleted = {'', '0', '-1', 'deleted', 'expired', 'null', 'undefined'};
    return !deleted.contains(value.toLowerCase()) &&
        !value.contains(RegExp(r'[\s;"]'));
  }

  String formatCookieHeader(Iterable<Cookie> cookies) {
    final primaryHost = Uri.parse(homeUrl).host.toLowerCase();
    final deduped = <String, ({String value, bool exactHost})>{};
    var authenticated = false;
    for (final cookie in cookies) {
      final rawName = cookie.name;
      final rawValue = '${cookie.value ?? ''}';
      final name = rawName.trim();
      final value = rawValue.trim();
      if (name.isEmpty ||
          value.isEmpty ||
          rawName.contains(RegExp(r'[\r\n;=]')) ||
          rawValue.contains(RegExp(r'[\r\n;]'))) {
        continue;
      }
      final domain =
          (cookie.domain ?? '').replaceFirst(RegExp(r'^\.'), '').toLowerCase();
      if (domain.isNotEmpty && !isOwnedCookieDomain(domain)) continue;
      if (isSessionCookieName(name)) {
        if (!isValidSessionValue(value)) continue;
        authenticated = true;
      }
      final exactHost = domain == primaryHost;
      final existing = deduped[name];
      if (existing == null || (!existing.exactHost && exactHost)) {
        deduped[name] = (value: value, exactHost: exactHost);
      }
    }
    if (!authenticated) return '';
    return deduped.entries
        .map((entry) => '${entry.key}=${entry.value.value}')
        .join('; ');
  }

  static bool isAllowedMediaHost(Uri uri) {
    final host = uri.host.toLowerCase();
    return [douyin, xiaohongshu].any(
      (spec) => spec.mediaHostSuffixes.any(
        (domain) => host == domain || host.endsWith('.$domain'),
      ),
    );
  }

  static String refererForMediaUri(Uri uri) {
    final host = uri.host.toLowerCase();
    if (xiaohongshu.mediaHostSuffixes
        .any((domain) => host == domain || host.endsWith('.$domain'))) {
      return xiaohongshu.referer;
    }
    return douyin.referer;
  }

  static bool isAllowedSourceWorkUrl(Uri? uri) {
    if (uri == null || uri.scheme != 'https') return false;
    final host = uri.host.toLowerCase();
    return host == 'www.douyin.com' ||
        host == 'www.xiaohongshu.com' ||
        host == 'xiaohongshu.com';
  }

  static String workSourceUrl({
    required String channel,
    required String sourceWorkId,
    required bool isImageOrArticle,
    String? xsecToken,
    String? xsecSource,
  }) {
    final platform = CreatorPlatform.fromChannel(channel);
    if (platform == CreatorPlatform.xiaohongshu) {
      final base = 'https://www.xiaohongshu.com/explore/$sourceWorkId';
      final token = (xsecToken ?? '').trim();
      if (token.isNotEmpty) {
        final source = (xsecSource ?? '').trim();
        final resolvedSource = source.isEmpty ? 'pc_user' : source;
        return '$base?xsec_token=${Uri.encodeQueryComponent(token)}&xsec_source=${Uri.encodeQueryComponent(resolvedSource)}';
      }
      return base;
    }
    return 'https://www.douyin.com/${isImageOrArticle ? 'note' : 'video'}/$sourceWorkId';
  }
}

bool isWebViewMainFrameFailure(
        WebResourceRequest request, WebResourceError error) =>
    request.isForMainFrame != false &&
    error.type.toValue() != WebResourceErrorType.CANCELLED.toValue() &&
    error.type.toNativeValue() != -999;
