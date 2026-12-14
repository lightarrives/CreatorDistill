import 'package:flutter/foundation.dart';

import 'douyin_webview_environment.dart';

bool isDouyinSessionName(String name) =>
    name == 'sessionid' || name == 'sessionid_ss';

bool isDouyinSessionValue(String value) {
  const deleted = {'', '0', '-1', 'deleted', 'expired', 'null', 'undefined'};
  return !deleted.contains(value.toLowerCase()) &&
      !value.contains(RegExp(r'[\s;"]'));
}

/// Keep session identifiers in memory only, for the lifetime of one dialog.
class DouyinLoginTransition {
  DouyinLoginTransition(String prior) : _previous = _ids(prior);

  final Set<String> _previous;
  Set<String> _candidate = {};
  DateTime? _firstSeen;
  bool _ready = false;
  bool _stable = false;

  static Set<String> _ids(String header) {
    final result = <String>{};
    for (final pair in header.split(';')) {
      final separator = pair.indexOf('=');
      if (separator < 1 ||
          !isDouyinSessionName(pair.substring(0, separator).trim())) {
        continue;
      }
      final value = pair.substring(separator + 1).trim();
      if (isDouyinSessionValue(value)) result.add(value);
    }
    return result;
  }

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
        throw const DouyinWebViewException('旧账号仍处于登录状态，请重试。');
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
}
