import 'package:flutter/foundation.dart';

import 'creator_platform.dart';
import 'platform_webview_env.dart';

/// Keep session identifiers in memory only, for the lifetime of one dialog.
class PlatformLoginTransition {
  PlatformLoginTransition(
    String prior, {
    CreatorPlatform platform = CreatorPlatform.douyin,
  })  : _spec = platform.spec,
        _previous = _extractIds(prior, platform.spec);

  final CreatorPlatformSpec _spec;
  final Set<String> _previous;
  Set<String> _candidate = {};
  DateTime? _firstSeen;
  bool _ready = false;
  bool _stable = false;

  static Set<String> _extractIds(String header, CreatorPlatformSpec spec) {
    final result = <String>{};
    for (final pair in header.split(';')) {
      final separator = pair.indexOf('=');
      if (separator < 1 ||
          !spec.isSessionCookieName(pair.substring(0, separator).trim())) {
        continue;
      }
      final value = pair.substring(separator + 1).trim();
      if (CreatorPlatformSpec.isValidSessionValue(value)) result.add(value);
    }
    return result;
  }

  Set<String> _ids(String header) => _extractIds(header, _spec);

  Future<void> prepare({
    required bool renew,
    required Future<void> Function() clear,
    required Future<String> Function() read,
  }) async {
    _ready = false;
    if (renew) _previous.addAll(_candidate);
    resetCandidate();
    if (renew) {
      _previous.addAll(_ids(await read()));
      await clear();
      if ((await read()).isNotEmpty) {
        throw const PlatformWebViewException('旧账号仍处于登录状态，请重试。');
      }
    }
    _ready = true;
  }

  void resetCandidate() {
    _candidate = {};
    _firstSeen = null;
    _stable = false;
  }

  // Page load and a timer tick can arrive almost simultaneously. Require
  // matching observations separated in time, without any old session aliases.
  bool observe(String header, DateTime now) {
    final ids = _ids(header);
    if (!_ready || ids.isEmpty || ids.any(_previous.contains)) {
      resetCandidate();
      return false;
    }
    if (!setEquals(ids, _candidate)) {
      _candidate = ids;
      _firstSeen = now;
      _stable = false;
      return false;
    }
    _stable = now.difference(_firstSeen!) >= const Duration(seconds: 1);
    return _stable;
  }

  bool matches(String header) => _stable && setEquals(_candidate, _ids(header));

  bool sameSession(String first, String second) {
    final ids = _ids(first);
    return ids.isNotEmpty && setEquals(ids, _ids(second));
  }
}
