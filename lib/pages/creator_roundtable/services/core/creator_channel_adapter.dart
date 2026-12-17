import 'dart:async';
import 'dart:math';

import 'creator_platform.dart';

/// Shared contract for reading creators and works through a platform session.
abstract interface class CreatorChannelAdapter {
  CreatorPlatform get platform;

  /// Whether imported profile cards lack downloadable media URLs and require
  /// opening each work detail page via [readSyncedWork] during archiving.
  bool get requiresWorkDetailResolve;

  /// Seeds optional channel context from preview or archived work metadata.
  void seedWorkContext(String workId, Map<String, dynamic> metadata);

  Future<Map<String, dynamic>> read({
    required String cookie,
    required String link,
    required CreatorReadProgress onStatus,
  });

  Future<Map<String, dynamic>> readVideo({
    required String cookie,
    required String link,
    required CreatorReadProgress onStatus,
  });

  Future<Map<String, dynamic>> readComments({
    required String cookie,
    required String workId,
    String? link,
    Object cursor = 0,
  });

  Future<Map<String, dynamic>> readSyncedWork({
    required String cookie,
    required String authorId,
    required String workId,
    required void Function(String) onStatus,
  });

  Future<Map<String, dynamic>> readAuthorPage({
    required String cookie,
    required String authorId,
    required Object cursor,
    int count = 20,
    required void Function(String) onStatus,
  });

  void close();
}

class CreatorChannelException implements Exception {
  const CreatorChannelException(this.message, {this.code, this.retryAfter});
  final String message;
  final String? code;
  final Duration? retryAfter;

  bool get requiresLogin => code == 'auth_required' || code == 'auth_expired';
  @override
  String toString() => message;
}

enum CreatorReadStep {
  checking,
  preparing,
  installationTool,
  localEnvironment,
  dependencies,
  reading
}

typedef CreatorReadProgress = void Function(
    CreatorReadStep step, String message);

class CreatorReadQueue {
  CreatorReadQueue(this.platform, {DateTime Function()? now})
      : _now = now ?? DateTime.now;

  final CreatorPlatform platform;

  static const _maxAutomaticWait = Duration(minutes: 1);
  static const _stopped = CreatorChannelException('已停止读取。');
  final DateTime Function() _now;
  final _random = Random();
  Future<void> _tail = Future<void>.value();
  DateTime? _nextRead;

  Future<T> read<T>(
    Future<T> Function() request, {
    required Future<void> cancelled,
    required void Function(String) onWait,
  }) {
    var stopped = false;
    final interruption = cancelled.then<T>((_) {
      stopped = true;
      throw _stopped;
    });
    final result = _tail.then((_) async {
      for (var attempt = 0;; attempt++) {
        if (stopped) throw _stopped;
        final remaining = _nextRead?.difference(_now()) ?? Duration.zero;
        if (remaining > _maxAutomaticWait) {
          throw CreatorChannelException('${platform.label}仍在限流，请稍后继续。',
              code: 'rate_limited');
        }
        if (remaining > Duration.zero) {
          final elapsed = Completer<void>();
          final timer = Timer(remaining, elapsed.complete);
          try {
            await Future.any<void>([elapsed.future, cancelled]);
          } finally {
            timer.cancel();
          }
          if (stopped) throw _stopped;
        }
        try {
          return await request();
        } on CreatorChannelException catch (error) {
          if (error.code != 'rate_limited') rethrow;
          final backoff = attempt == 0 ? _jitter(8, 2) : _jitter(20, 5);
          final retryAfter = error.retryAfter ?? Duration.zero;
          final delay = retryAfter > backoff ? retryAfter : backoff;
          _nextRead = _now().add(delay);
          if (attempt > 0 || delay > _maxAutomaticWait) rethrow;
          onWait('${platform.label}暂时限流，正在退避后重试…');
        } finally {
          final spacing = _now().add(_jitter(1, 1));
          if (_nextRead == null || _nextRead!.isBefore(spacing)) {
            _nextRead = spacing;
          }
        }
      }
    });
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    onWait('正在等待${platform.label}读取队列…');
    return Future.any<T>([result, interruption]);
  }

  Duration _jitter(int minimum, int spread) => Duration(
      milliseconds: minimum * 1000 + _random.nextInt(spread * 1000 + 1));
}
