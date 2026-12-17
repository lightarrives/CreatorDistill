import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../core/creator_platform.dart';
import '../../core/creator_channel_adapter.dart';
import '../../core/platform_webview_env.dart';
import 'xhs_parsers.dart';

/// InAppWebView-powered Xiaohongshu creator & note adapter.
/// Shares the exact same `CreatorWebViewEnvironment` cookie profile as login,
/// avoiding reverse-engineered `x-s` / `x-t` signing and zero extra binaries.
class XhsCreatorService implements CreatorChannelAdapter {
  XhsCreatorService({
    CreatorReadQueue? queue,
    Dio? http,
  })  : _reads = queue ?? _sharedReads,
        _http = http ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 8),
              followRedirects: false,
              validateStatus: (status) => status != null,
              headers: const {
                'User-Agent': CreatorPlatformSpec.desktopUserAgent,
                'Referer': 'https://www.xiaohongshu.com/',
              },
            ));

  static final _sharedReads = CreatorReadQueue(CreatorPlatform.xiaohongshu);
  final CreatorReadQueue _reads;
  final Dio _http;
  final _closedSignal = Completer<void>();
  bool get _closed => _closedSignal.isCompleted;

  HeadlessInAppWebView? _profileWebView;
  InAppWebViewController? _profileController;
  String? _profileAuthorId;
  String? _profileNextCursor;
  int _consumedUserPostedCount = 0;
  final Map<String, String> _noteTokens = {};
  final Map<String, String> _noteSources = {};

  @override
  CreatorPlatform get platform => CreatorPlatform.xiaohongshu;

  @override
  bool get requiresWorkDetailResolve => true;

  @override
  void seedWorkContext(String workId, Map<String, dynamic> metadata) {
    final id = workId.trim();
    if (id.isEmpty) return;
    final token = (metadata['xsec_token']?.toString() ?? '').trim();
    if (token.isNotEmpty) _noteTokens[id] = token;
    final source = (metadata['xsec_source']?.toString() ?? '').trim();
    if (source.isNotEmpty) _noteSources[id] = source;
  }

  static const _hookScript = r'''
(function() {
  if (window.__CD_XHS_HOOKED__) return;
  window.__CD_XHS_HOOKED__ = true;
  window.__CD_XHS__ = {
    userPosted: [],
    feeds: [],
    comments: [],
    authError: null,
    captcha: false,
  };
  function inspect(url, status, text) {
    if (!url) return;
    if (status === 461 || status === 471) {
      window.__CD_XHS__.captcha = true;
      return;
    }
    var isPosted = url.indexOf('/api/sns/web/v1/user_posted') !== -1;
    var isFeed = url.indexOf('/api/sns/web/v1/feed') !== -1;
    var isComments = url.indexOf('/api/sns/web/v2/comment/page') !== -1;
    if (!isPosted && !isFeed && !isComments) return;
    try {
      var data = JSON.parse(text);
      if (data && (data.code === -100 || data.code === -101)) {
        window.__CD_XHS__.authError = data.msg || 'auth_expired';
        return;
      }
      if (data && (data.code === 300012 || data.code === 300013)) {
        window.__CD_XHS__.captcha = true;
        return;
      }
      if (isPosted) window.__CD_XHS__.userPosted.push(data);
      else if (isFeed) window.__CD_XHS__.feeds.push(data);
      else if (isComments) window.__CD_XHS__.comments.push(data);
    } catch (_) {}
  }
  var origFetch = window.fetch;
  if (origFetch) {
    window.fetch = function(input, init) {
      var url = typeof input === 'string' ? input : (input && input.url) || '';
      return origFetch.apply(this, arguments).then(function(resp) {
        try {
          resp.clone().text().then(function(txt) {
            inspect(url, resp.status, txt);
          }).catch(function() {});
        } catch (_) {}
        return resp;
      });
    };
  }
  var origOpen = XMLHttpRequest.prototype.open;
  var origSend = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function(method, url) {
    this.__cdUrl = url;
    return origOpen.apply(this, arguments);
  };
  XMLHttpRequest.prototype.send = function() {
    this.addEventListener('load', function() {
      try {
        inspect(this.__cdUrl || this.responseURL, this.status, this.responseText);
      } catch (_) {}
    });
    return origSend.apply(this, arguments);
  };
})();
''';

  static String normalizeLink(String text) {
    final decoded = text.replaceAllMapped(
      RegExp(r'(https?)\\?:\\?/\\?/'),
      (match) => '${match[1]}://',
    );
    final matches =
        RegExp(r'https?://[^\s<>"\u3000，。；、！》」】]+').allMatches(decoded);
    if (matches.length != 1) {
      throw const CreatorChannelException('请粘贴一条小红书主页、笔记链接或分享文本。');
    }
    var raw = matches.single.group(0)!.replaceAll(RegExp(r'[，。；！）》」】)]+$'), '');
    if (raw.startsWith('http://xhslink.com/')) {
      raw = 'https://${raw.substring(7)}';
    }
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        uri.port != 443) {
      throw const CreatorChannelException('请使用小红书的 HTTPS 主页、笔记链接或分享短链。');
    }
    final host = uri.host.toLowerCase();
    if (host == 'xhslink.com') {
      if (uri.path.isEmpty || uri.path == '/') {
        throw const CreatorChannelException('请使用有效的小红书分享短链。');
      }
      return uri.toString();
    }
    if (extractTarget(uri.toString()) case final target?) {
      final params = <String, String>{
        if (target.xsecToken case final token? when token.isNotEmpty)
          'xsec_token': token,
        if (target.xsecSource case final source? when source.isNotEmpty)
          'xsec_source': source,
      };
      final path = target.kind == 'author' ? '/user/profile' : '/explore';
      return Uri.https('www.xiaohongshu.com', '$path/${target.id}',
              params.isEmpty ? null : params)
          .toString();
    }
    throw const CreatorChannelException('请使用小红书的 HTTPS 主页、笔记链接或分享短链。');
  }

  static ({String kind, String id, String? xsecToken, String? xsecSource})?
      extractTarget(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    final host = uri.host.toLowerCase();
    if (host != 'www.xiaohongshu.com' && host != 'xiaohongshu.com') return null;
    final token = uri.queryParameters['xsec_token']?.trim();
    final source = uri.queryParameters['xsec_source']?.trim();
    final userMatch =
        RegExp(r'^/user/profile/([A-Za-z0-9]{16,32})/?$').firstMatch(uri.path);
    if (userMatch != null) {
      return (
        kind: 'author',
        id: userMatch.group(1)!,
        xsecToken: token,
        xsecSource: source,
      );
    }
    final noteMatch =
        RegExp(r'^/(?:explore|discovery/item)/([A-Za-z0-9]{16,32})/?$')
            .firstMatch(uri.path);
    if (noteMatch != null) {
      return (
        kind: 'work',
        id: noteMatch.group(1)!,
        xsecToken: token,
        xsecSource: source,
      );
    }
    return null;
  }

  Future<
      ({
        String kind,
        String id,
        String url,
        String? xsecToken,
        String? xsecSource,
      })> resolveTarget(String rawLink) async {
    final normalized = normalizeLink(rawLink);
    final direct = extractTarget(normalized);
    if (direct != null) {
      return (
        kind: direct.kind,
        id: direct.id,
        url: normalized,
        xsecToken: direct.xsecToken,
        xsecSource: direct.xsecSource,
      );
    }
    var current = normalized;
    for (var hop = 0; hop < 4; hop++) {
      final response = await _http.get<void>(current);
      final status = response.statusCode ?? 0;
      if (status >= 300 && status < 400) {
        final location = response.headers.value('location')?.trim();
        if (location == null || location.isEmpty) break;
        final next = Uri.parse(current).resolve(location);
        final host = next.host.toLowerCase();
        if (next.scheme != 'https' ||
            (host != 'xhslink.com' &&
                host != 'xiaohongshu.com' &&
                !host.endsWith('.xiaohongshu.com'))) {
          throw const CreatorChannelException('小红书分享短链跳转地址不受支持。');
        }
        final target = extractTarget(next.toString());
        if (target != null) {
          return (
            kind: target.kind,
            id: target.id,
            url: normalizeLink(next.toString()),
            xsecToken: target.xsecToken,
            xsecSource: target.xsecSource,
          );
        }
        current = next.toString();
        continue;
      }
      break;
    }
    throw const CreatorChannelException('无法解析该小红书链接，请检查链接是否有效。');
  }

  void _checkOpen() {
    if (_closed) throw const CreatorChannelException('已停止读取。');
  }

  @override
  void close() {
    if (!_closed) _closedSignal.complete();
    unawaited(_disposeProfileView());
  }

  Future<void> _disposeProfileView() async {
    final view = _profileWebView;
    _profileWebView = null;
    _profileController = null;
    _profileAuthorId = null;
    _profileNextCursor = null;
    _consumedUserPostedCount = 0;
    if (view != null) {
      try {
        await view.dispose();
      } catch (_) {}
    }
  }

  Future<({HeadlessInAppWebView view, InAppWebViewController controller})>
      _openHeadlessPage(String url) async {
    _checkOpen();
    if (InAppWebViewPlatform.instance == null) {
      throw const CreatorChannelException('当前环境不支持内置浏览器读取小红书。');
    }
    final environment =
        await CreatorWebViewEnvironment.forPlatform(CreatorPlatform.xiaohongshu)
            .load();
    _checkOpen();
    final created = Completer<InAppWebViewController>();
    final loaded = Completer<CreatorChannelException?>();
    final view = HeadlessInAppWebView(
      webViewEnvironment: environment,
      initialUrlRequest: URLRequest(url: WebUri(url)),
      initialSettings: InAppWebViewSettings(
        userAgent: CreatorPlatformSpec.desktopUserAgent,
        javaScriptEnabled: true,
        domStorageEnabled: true,
        mediaPlaybackRequiresUserGesture: true,
      ),
      initialUserScripts: UnmodifiableListView([
        UserScript(
          source: _hookScript,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        ),
      ]),
      onWebViewCreated: (controller) {
        if (!created.isCompleted) created.complete(controller);
      },
      onPageCommitVisible: (_, __) {
        if (!loaded.isCompleted) loaded.complete(null);
      },
      onLoadStop: (_, __) {
        if (!loaded.isCompleted) loaded.complete(null);
      },
      onReceivedError: (_, request, error) {
        if (!loaded.isCompleted && isWebViewMainFrameFailure(request, error)) {
          loaded.complete(
            const CreatorChannelException('无法打开小红书页面，请检查网络或链接后重试。'),
          );
        }
      },
    );
    var keepView = false;
    try {
      await _awaitOrClosed(view.run().timeout(const Duration(seconds: 15)));
      final controller = await _awaitOrClosed(
        created.future.timeout(const Duration(seconds: 15)),
      );
      final failure = await _awaitOrClosed(
        loaded.future.timeout(const Duration(seconds: 20)),
      );
      if (failure != null) throw failure;
      keepView = true;
      return (view: view, controller: controller);
    } on TimeoutException {
      throw const CreatorChannelException('加载小红书页面超时，请检查网络后重试。');
    } finally {
      if (!keepView) {
        try {
          await view.dispose();
        } catch (_) {}
      }
    }
  }

  Future<T> _awaitOrClosed<T>(Future<T> operation) => Future.any([
        operation,
        _closedSignal.future.then<T>(
          (_) => throw const CreatorChannelException('已停止读取。'),
        ),
      ]);

  Future<T> _runRead<T>(String cookie, void Function(String) onStatus,
      Future<T> Function() read) {
    if (cookie.trim().isEmpty) {
      return Future.error(
          const CreatorChannelException('请先授权小红书账号。', code: 'auth_required'));
    }
    return _reads.read(read, cancelled: _closedSignal.future, onWait: onStatus);
  }

  Future<Map<String, dynamic>> _evaluateJson(
    InAppWebViewController controller,
    String script,
  ) async {
    final raw = await controller.evaluateJavascript(source: script);
    if (raw is String && raw.isNotEmpty) {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    }
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return const <String, dynamic>{};
  }

  void _throwIfBlocked(Map<String, dynamic> snapshot) {
    final href = '${snapshot['href'] ?? ''}'.toLowerCase();
    final captured = xhsAsMap(snapshot['captured']);
    if (captured['captcha'] == true ||
        href.contains('/website-login/captcha') ||
        href.contains('captcha')) {
      throw const CreatorChannelException(
        '小红书触发了安全验证，请点击「平台授权」在页面内完成验证后重试。',
        code: 'auth_expired',
      );
    }
    if (captured['authError'] != null || href.contains('/login')) {
      throw const CreatorChannelException(
        '小红书登录状态已失效，请重新授权。',
        code: 'auth_expired',
      );
    }
  }

  static const _snapshotScript = r'''
(() => {
  const ancestors = new Set();
  const clean = value => {
    if (value == null || typeof value !== 'object') return value;
    if ('_rawValue' in value || '_value' in value) {
      return clean(value._rawValue ?? value._value);
    }
    if (ancestors.has(value)) return null;
    ancestors.add(value);
    try {
      if (Array.isArray(value)) return value.map(clean);
      const out = {};
      for (const [key, entry] of Object.entries(value)) {
        if (key === 'dep' || key.startsWith('__v_')) continue;
        out[key] = clean(entry);
      }
      return out;
    } finally {
      ancestors.delete(value);
    }
  };
  const s = window.__INITIAL_STATE__;
  const state = s ? {
    user: s.user ? {
      userPageData: clean(s.user.userPageData),
      notes: clean(s.user.notes),
    } : null,
    note: s.note ? {
      noteDetailMap: clean(s.note.noteDetailMap),
    } : null,
  } : null;
  return JSON.stringify({
    href: location.href,
    state,
    captured: clean(window.__CD_XHS__ || null),
  });
})();
''';

  Future<Map<String, dynamic>> _pollSnapshot(
    InAppWebViewController controller,
    bool Function(Map<String, dynamic>) ready,
  ) async {
    Map<String, dynamic> snapshot = const {};
    for (var attempt = 0; attempt < 24; attempt++) {
      _checkOpen();
      snapshot = await _evaluateJson(controller, _snapshotScript);
      _throwIfBlocked(snapshot);
      if (ready(snapshot)) break;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    return snapshot;
  }

  List<dynamic> _postedPages(Map<String, dynamic> snapshot) =>
      xhsAsList(xhsAsMap(snapshot['captured'])['userPosted']);

  void _seedPosts(Map<String, dynamic> result) {
    for (final post in (result['posts'] as List).cast<Map<String, dynamic>>()) {
      seedWorkContext(post['id'] as String, post);
    }
  }

  Future<Map<String, dynamic>> _readProfileSnapshot(
    String authorId,
    String url,
    void Function(String) onStatus,
  ) async {
    await _disposeProfileView();
    onStatus('正在通过内置浏览器读取小红书博主主页…');
    final (:view, :controller) = await _openHeadlessPage(url);
    _profileWebView = view;
    _profileController = controller;
    _profileAuthorId = authorId;

    final snapshot = await _pollSnapshot(controller, (snapshot) {
      final user = xhsAsMap(xhsAsMap(snapshot['state'])['user']);
      return _postedPages(snapshot).isNotEmpty ||
          xhsAsList(user['notes']).any(
              (entry) => entry is Map || (entry is List && entry.isNotEmpty));
    });
    final posted = _postedPages(snapshot);
    _consumedUserPostedCount = posted.isEmpty ? 0 : 1;
    final result = parseXhsProfileSnapshot(
      xhsAsMap(snapshot['state']),
      authorId: authorId,
      capturedUserPosted: posted.isEmpty ? null : xhsAsMap(posted.first),
    );
    _profileNextCursor = result['next_cursor'] as String?;
    _seedPosts(result);
    final author = xhsAsMap(result['author']);
    if ('${author['name'] ?? ''}'.isEmpty &&
        (result['posts'] as List).isEmpty) {
      throw const CreatorChannelException(
        '未能读取到小红书博主资料，请确认链接有效且已登录小红书。',
        code: 'empty_response',
      );
    }
    return result;
  }

  bool _hasNoteDetailPayload(Map<String, dynamic> raw) {
    final card = xhsUnwrapNoteCard(raw);
    if (card.isEmpty) return false;
    final hasVideo = xhsAsMap(card['video']).isNotEmpty;
    final hasImages =
        xhsAsList(card['image_list'] ?? card['imageList']).isNotEmpty;
    final hasText =
        '${card['title'] ?? card['display_title'] ?? card['displayTitle'] ?? card['desc'] ?? ''}'
            .trim()
            .isNotEmpty;
    return hasVideo || hasImages || hasText;
  }

  Map<String, dynamic>? _extractNoteDetailRaw(
    Map<String, dynamic> snapshot,
    String noteId,
  ) {
    final captured = xhsAsMap(snapshot['captured']);
    final feeds = xhsAsList(captured['feeds']);
    for (final feed in feeds.reversed) {
      final data = xhsAsMap(xhsAsMap(feed)['data']);
      for (final item in xhsAsList(data['items'])) {
        final candidate = xhsAsMap(item);
        if (xhsNoteId(candidate) == noteId &&
            _hasNoteDetailPayload(candidate)) {
          return candidate;
        }
      }
    }
    final noteMap = xhsAsMap(
        xhsAsMap(xhsAsMap(snapshot['state'])['note'])['noteDetailMap']);
    final candidate = xhsAsMap(noteMap[noteId]);
    final candidateId = xhsNoteId(candidate);
    if ((candidateId.isEmpty || candidateId == noteId) &&
        _hasNoteDetailPayload(candidate)) {
      return candidate;
    }
    for (final value in noteMap.values) {
      final note = xhsAsMap(value);
      if (xhsNoteId(note) == noteId && _hasNoteDetailPayload(note)) return note;
    }
    return null;
  }

  Future<({Map<String, dynamic> work, Map<String, dynamic> author})>
      _readNoteDetail(
    String noteId,
    String url, {
    String? fallbackAuthorId,
    String? xsecToken,
    String? xsecSource,
    required void Function(String) onStatus,
  }) async {
    onStatus('正在通过内置浏览器读取小红书笔记详情…');
    final (:view, :controller) = await _openHeadlessPage(url);
    try {
      Map<String, dynamic>? rawNote;
      await _pollSnapshot(controller, (snapshot) {
        rawNote = _extractNoteDetailRaw(snapshot, noteId);
        return rawNote != null;
      });
      final note = rawNote;
      if (note == null || note.isEmpty) {
        throw const CreatorChannelException(
          '未能读取小红书笔记详情。请在小红书打开该笔记，点击「分享」→「复制链接」，再粘贴完整链接重试。',
          code: 'empty_response',
        );
      }
      final noteCard = xhsUnwrapNoteCard(note);
      final user = xhsAsMap(noteCard['user']);
      final authorId =
          '${user['user_id'] ?? user['userId'] ?? fallbackAuthorId ?? ''}'
              .trim();
      final work = parseXhsNoteItem(
        note,
        fallbackAuthorId: authorId,
        fallbackNoteId: noteId,
        fallbackXsecToken: xsecToken ?? _noteTokens[noteId],
        fallbackXsecSource: xsecSource ?? _noteSources[noteId],
      );
      seedWorkContext(noteId, work);
      final author = <String, dynamic>{
        'id': authorId,
        'name': '${user['nickname'] ?? ''}'.trim(),
        'avatar': xhsHttpsUrl(user['avatar']),
      };
      return (work: work, author: author);
    } finally {
      try {
        await view.dispose();
      } catch (_) {}
    }
  }

  @override
  Future<Map<String, dynamic>> read({
    required String cookie,
    required String link,
    required CreatorReadProgress onStatus,
  }) =>
      _readLink(cookie, link, onStatus, includeProfile: true);

  @override
  Future<Map<String, dynamic>> readVideo({
    required String cookie,
    required String link,
    required CreatorReadProgress onStatus,
  }) =>
      _readLink(cookie, link, onStatus, includeProfile: false);

  Future<Map<String, dynamic>> _readLink(
      String cookie, String link, CreatorReadProgress onStatus,
      {required bool includeProfile}) {
    void report(String message) => onStatus(CreatorReadStep.reading, message);
    return _runRead(cookie, report, () async {
      report('正在解析小红书链接…');
      final target = await resolveTarget(link);
      if (target.kind == 'author') {
        if (!includeProfile) {
          throw const CreatorChannelException('请粘贴小红书单篇笔记链接进行解析。');
        }
        return _readProfileSnapshot(target.id, target.url, report);
      }
      final (:work, :author) = await _readNoteDetail(
        target.id,
        target.url,
        xsecToken: target.xsecToken,
        xsecSource: target.xsecSource,
        onStatus: report,
      );
      if (!includeProfile) {
        return {'channel': platform.id, 'work': work, 'author': author};
      }
      final authorId = author['id'] as String;
      if (authorId.isEmpty) {
        return {
          'channel': platform.id,
          'author': author,
          'work': work,
          'posts': [work],
          'next_cursor': null,
        };
      }
      final profile =
          await _readProfileSnapshot(authorId, _profileUrl(authorId), report);
      final posts = (profile['posts'] as List).cast<Map<String, dynamic>>();
      final index = posts.indexWhere((post) => post['id'] == work['id']);
      Map<String, dynamic> imported = work;
      if (index < 0) {
        posts.insert(0, imported);
      } else {
        final card = posts[index];
        imported = {
          ...card,
          ...work,
          'pinned': card['pinned'],
          if (work['published_at'] == 0) 'published_at': card['published_at'],
          'source_url': CreatorPlatformSpec.workSourceUrl(
            channel: platform.id,
            sourceWorkId: work['id'] as String,
            isImageOrArticle: work['type'] != 'video',
            xsecToken: (work['xsec_token'] ?? card['xsec_token']) as String?,
            xsecSource: (work['xsec_source'] ?? card['xsec_source']) as String?,
          ),
        };
        posts[index] = imported;
      }
      seedWorkContext(imported['id'] as String, imported);
      profile['work'] = imported;
      return profile;
    });
  }

  String _profileUrl(String authorId) =>
      Uri.https('www.xiaohongshu.com', '/user/profile/$authorId').toString();

  @override
  Future<Map<String, dynamic>> readAuthorPage({
    required String cookie,
    required String authorId,
    required Object cursor,
    int count = 20,
    required void Function(String) onStatus,
  }) =>
      _runRead(cookie, onStatus, () async {
        final cursorText = '$cursor'.trim();
        final first = cursorText.isEmpty || cursorText == '0';
        if (first ||
            _profileController == null ||
            _profileAuthorId != authorId ||
            _profileNextCursor != cursorText) {
          final page = await _readProfileSnapshot(
              authorId, _profileUrl(authorId), onStatus);
          if (first) return page;
        }
        onStatus('正在滚动加载小红书下一页作品…');
        final visited = <String>{};
        var next = _profileNextCursor;
        while (next != null && visited.add(next)) {
          final page = await _readNextProfilePage(authorId);
          if (next == cursorText) return page;
          next = _profileNextCursor;
        }
        throw const CreatorChannelException('小红书同步进度已变化，请重新开始同步。');
      });

  Future<Map<String, dynamic>> _readNextProfilePage(String authorId) async {
    final controller = _profileController!;
    for (var attempt = 0; attempt <= 16; attempt++) {
      _checkOpen();
      final snapshot = await _evaluateJson(controller, _snapshotScript);
      _throwIfBlocked(snapshot);
      final posted = _postedPages(snapshot);
      if (_consumedUserPostedCount < posted.length) {
        final page = parseXhsUserPostedPayload(
          xhsAsMap(posted[_consumedUserPostedCount]),
          authorId,
        );
        _seedPosts(page);
        _consumedUserPostedCount++;
        _profileNextCursor = page['next_cursor'] as String?;
        return page;
      }
      if (attempt == 16) break;
      await controller.evaluateJavascript(
        source: 'window.scrollTo(0, document.body.scrollHeight);',
      );
      await Future<void>.delayed(const Duration(milliseconds: 650));
    }
    throw const CreatorChannelException('未能加载小红书下一页作品，请稍后重试。',
        code: 'empty_response');
  }

  @override
  Future<Map<String, dynamic>> readSyncedWork({
    required String cookie,
    required String authorId,
    required String workId,
    required void Function(String) onStatus,
  }) =>
      _runRead(cookie, onStatus, () async {
        final token = _noteTokens[workId];
        final source = _noteSources[workId];
        final url = CreatorPlatformSpec.workSourceUrl(
          channel: platform.id,
          sourceWorkId: workId,
          isImageOrArticle: false,
          xsecToken: token,
          xsecSource: source,
        );
        final detail = await _readNoteDetail(
          workId,
          url,
          fallbackAuthorId: authorId,
          xsecToken: token,
          xsecSource: source,
          onStatus: onStatus,
        );
        return detail.work;
      });

  @override
  Future<Map<String, dynamic>> readComments({
    required String cookie,
    required String workId,
    String? link,
    Object cursor = 0,
  }) =>
      _runRead(cookie, (_) {}, () async {
        // Analysis history can outlive the WebView that first read the video.
        final target = await resolveTarget(link ??
            CreatorPlatformSpec.workSourceUrl(
              channel: platform.id,
              sourceWorkId: workId,
              isImageOrArticle: false,
            ));
        if (target.kind != 'work' || target.id != workId) {
          throw const CreatorChannelException('评论链接与当前作品不匹配。');
        }
        final (:view, :controller) = await _openHeadlessPage(target.url);
        try {
          // Replay the page's own pagination up to the saved cursor. Never
          // replace previously saved comments on timeout or a stale cursor.
          Object current = 0;
          var consumed = 0;
          final visited = <Object>{};
          for (var attempt = 0; attempt < 24; attempt++) {
            _checkOpen();
            final snapshot = await _evaluateJson(controller, _snapshotScript);
            _throwIfBlocked(snapshot);
            final pages = xhsAsList(xhsAsMap(snapshot['captured'])['comments']);
            while (consumed < pages.length) {
              final payload = xhsAsMap(pages[consumed++]);
              final data = xhsAsMap(payload['data'] ?? payload);
              if (payload['success'] == false || data['comments'] is! List) {
                throw const CreatorChannelException('小红书评论读取失败，请重试。');
              }
              if (data['note_id'] != null && data['note_id'] != workId) {
                continue;
              }
              final page = parseXhsCommentsPayload(payload);
              final next = page['next_cursor'];
              visited.add(current);
              if (next != null && visited.contains(next)) {
                throw const CreatorChannelException('小红书评论分页重复，请刷新评论。');
              }
              if (current == cursor) return page;
              if (next == null) {
                throw const CreatorChannelException('小红书评论已变化，请刷新评论。');
              }
              current = next;
            }
            await controller.evaluateJavascript(source: r'''
              (() => {
                const pane = document.querySelector('.note-scroller');
                if (pane) pane.scrollTop = pane.scrollHeight;
                else window.scrollTo(0, document.body.scrollHeight);
              })();
            ''');
            await Future<void>.delayed(const Duration(milliseconds: 500));
          }
          throw const CreatorChannelException('未能加载小红书评论，请稍后重试。');
        } finally {
          await view.dispose();
        }
      });
}
