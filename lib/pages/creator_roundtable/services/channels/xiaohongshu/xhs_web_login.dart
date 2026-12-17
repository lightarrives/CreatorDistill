import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

final _script =
    RegExp(r'<script\b[^>]*>([\s\S]*?)</script\s*>', caseSensitive: false);
final _stateAssignment = RegExp(r'(?:window\.)?__INITIAL_STATE__\s*=\s*');
final _stateToken = RegExp(r'"(?:\\[\s\S]|[^"\\])*"|[{}\[\]]|\bundefined\b');

bool? xhsSsrLogin(String html) {
  for (final script in _script.allMatches(html)) {
    final source = script[1]!;
    final assignment = _stateAssignment.firstMatch(source);
    if (assignment == null || !source.startsWith('{', assignment.end)) continue;

    // Read only the assigned object. Quoted strings can contain braces or the
    // word undefined, so rewrite that token only outside JSON strings.
    var depth = 0;
    var start = assignment.end;
    final json = StringBuffer();
    for (final match in _stateToken.allMatches(source, start)) {
      final token = match[0]!;
      if (token == 'undefined') {
        json.write(source.substring(start, match.start));
        json.write('null');
        start = match.end;
      } else if (token == '{' || token == '[') {
        depth++;
      } else if ((token == '}' || token == ']') && --depth == 0) {
        json.write(source.substring(start, match.end));
        try {
          final state = jsonDecode(json.toString());
          if (state is Map) return _userLogin(state['user']);
        } on FormatException {
          return null;
        }
        return null;
      }
    }
  }
  return null;
}

Object? _unwrapVueRef(Object? value) {
  if (value is Map) {
    if (value.containsKey('_rawValue')) return value['_rawValue'];
    if (value.containsKey('_value')) return value['_value'];
  }
  return value;
}

bool _hasNonEmptyId(Object? value) =>
    value is String && value.trim().isNotEmpty;

bool? _userLogin(Object? rawUser) {
  final user = _unwrapVueRef(rawUser);
  if (user is! Map) return null;
  final loggedIn = _unwrapVueRef(user['loggedIn']);
  final userGuest = _unwrapVueRef(user['guest']);
  final info = _unwrapVueRef(user['userInfo']);
  final infoGuest = info is Map ? _unwrapVueRef(info['guest']) : null;
  if (loggedIn == false || userGuest == true || infoGuest == true) {
    return false;
  }
  if (loggedIn == true) return true;
  if (info is Map && infoGuest != true) {
    final id = _unwrapVueRef(info['userId']) ??
        _unwrapVueRef(info['user_id']) ??
        _unwrapVueRef(info['redId']) ??
        _unwrapVueRef(info['red_id']);
    if (_hasNonEmptyId(id)) return true;
  }
  return null;
}

bool? _accountLogin(Object? account) {
  if (account is! Map) return null;
  if (account['code'] == -100 || account['code'] == -101) return false;
  final data = account['data'];
  if (account['success'] == true && account['code'] == 0 && data is Map) {
    final guest = data['guest'];
    if (guest is bool) return !guest;
  }
  return null;
}

/// Observe responses the site already initiated. Never issue account requests
/// or read or construct the site's signature headers.
const xhsLoginCaptureScript = r'''
(() => {
  if (!['https://www.xiaohongshu.com', 'https://xiaohongshu.com'].includes(location.origin) ||
      window.__xhsAuthHooked) return;
  window.__xhsAuthHooked = true;

  function endpoint(value) {
    try {
      const url = new URL(value, location.href);
      if (url.protocol !== 'https:' ||
          !(url.hostname === 'xiaohongshu.com' || url.hostname.endsWith('.xiaohongshu.com'))) return null;
      switch (url.pathname) {
        case '/api/sns/web/v2/user/me': return 'me';
        case '/api/sns/web/v1/user/selfinfo': return 'selfinfo';
        case '/api/sns/web/v1/login/qrcode/status': return 'qr';
        default: return null;
      }
    } catch (_) {
      return null;
    }
  }

  let sequence = 0;
  let lastAccount = 0;
  let beforeLogin = 0;
  const hasId = value => typeof value === 'string' && value.trim().length > 0;

  function capture(kind, request, status, body) {
    const ok = status === 200 && body?.success === true && body.code === 0;
    const data = body?.data;
    if (kind === 'qr') {
      if (ok && data?.code_status === 2 && !window.__xhsQrLoginSucceeded) {
        window.__xhsQrLoginSucceeded = true;
        beforeLogin = sequence;
        if (window.__xhsAuthMe?.data?.guest !== false) delete window.__xhsAuthMe;
      }
      return;
    }
    if (request < lastAccount) return;
    const guest = data?.guest;
    const hasAccount = hasId(data?.user_id) ||
        hasId(data?.userId) ||
        (kind === 'selfinfo' && (hasId(data?.red_id) || hasId(data?.redId)));
    const signedIn = ok && guest !== true && (hasAccount || (kind === 'me' && guest === false));
    if (signedIn) {
      window.__xhsAuthMe = {success: true, code: 0, data: {guest: false}};
    } else if (request <= beforeLogin) {
      return;
    } else if (ok && guest === true) {
      window.__xhsAuthMe = {success: true, code: 0, data: {guest: true}};
    } else if (status === 401 || body?.code === -100 || body?.code === -101) {
      window.__xhsAuthMe = {code: -100};
    } else {
      return;
    }
    lastAccount = request;
  }

  const fetch = window.fetch;
  if (fetch) {
    window.fetch = function(input) {
      const url = input?.url || input;
      const kind = endpoint(url);
      const request = kind && ++sequence;
      const pending = fetch.apply(this, arguments);
      if (kind) {
        pending.then(response => {
          if (endpoint(response.url || url) !== kind) return;
          if (response.status === 401) capture(kind, request, 401, null);
          else response.clone().json()
            .then(body => capture(kind, request, response.status, body)).catch(() => {});
        }).catch(() => {});
      }
      return pending;
    };
  }

  const requests = new WeakMap();
  const open = XMLHttpRequest.prototype.open;
  const send = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function(method, url) {
    requests.set(this, url);
    return open.apply(this, arguments);
  };
  XMLHttpRequest.prototype.send = function() {
    const url = requests.get(this);
    const kind = endpoint(url);
    if (kind) {
      const request = ++sequence;
      this.addEventListener('loadend', () => {
        try {
          if (endpoint(this.responseURL || url) !== kind) return;
          if (this.status === 401) capture(kind, request, 401, null);
          else capture(kind, request, this.status,
            this.responseType === 'json' ? this.response : JSON.parse(this.responseText));
        } catch (_) {}
      }, {once: true});
    }
    return send.apply(this, arguments);
  };
})();
''';

UserScript xhsLoginUserScript() => UserScript(
      source: xhsLoginCaptureScript,
      injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
      forMainFrameOnly: true,
    );

Future<({bool? signedIn, bool qrSucceeded})> readXhsWebLogin(
  InAppWebViewController controller,
) async {
  final raw = await controller.evaluateJavascript(source: r'''
(() => {
  if (!['https://www.xiaohongshu.com', 'https://xiaohongshu.com'].includes(location.origin)) return null;
  const unwrap = v => (v && typeof v === 'object' && ('_rawValue' in v || '_value' in v))
    ? (v._rawValue ?? v._value) : v;
  const user = unwrap(window.__INITIAL_STATE__?.user);
  const info = unwrap(user?.userInfo);
  const hasProfileNav = typeof document !== 'undefined' &&
    Array.from(document.querySelectorAll('a[href*="/user/profile/"]')).some(a => {
      const href = a.getAttribute('href') || '';
      if (!/\/user\/profile\/[a-zA-Z0-9]{16,}/.test(href)) return false;
      const inNav = !!a.closest('.side-bar, aside, nav, [class*="side-bar"], [class*="sidebar"]');
      const text = (a.textContent || '').trim();
      return inNav || text === '我';
    });
  return JSON.stringify({
    loginPage: location.pathname === '/login' || location.pathname.startsWith('/login/'),
    account: window.__xhsAuthMe,
    qrSucceeded: window.__xhsQrLoginSucceeded === true,
    hasProfileNav,
    user: user && {
      loggedIn: unwrap(user.loggedIn),
      guest: unwrap(user.guest),
      userInfo: info && {
        guest: unwrap(info.guest),
        userId: unwrap(info.userId) ?? unwrap(info.user_id),
        redId: unwrap(info.redId) ?? unwrap(info.red_id),
      }
    }
  });
})();
''');
  final Object? snapshot;
  try {
    snapshot = raw is String ? jsonDecode(raw) : raw;
  } on FormatException {
    return (signedIn: null, qrSucceeded: false);
  }
  if (snapshot is! Map) return (signedIn: null, qrSucceeded: false);
  final bool? signedIn;
  if (snapshot['loginPage'] == true) {
    signedIn = false;
  } else if (snapshot['hasProfileNav'] == true) {
    signedIn = true;
  } else {
    signedIn =
        _accountLogin(snapshot['account']) ?? _userLogin(snapshot['user']);
  }
  return (
    signedIn: signedIn,
    qrSucceeded: snapshot['qrSucceeded'] == true,
  );
}
