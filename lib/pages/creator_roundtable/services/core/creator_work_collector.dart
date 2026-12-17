import 'dart:async';
import 'dart:math';

import 'creator_channel_adapter.dart';

final _readDelayRandom = Random();

/// Space consecutive profile pagination requests to respect rate limits.
Duration creatorPageDelay(int completedPages, {Random? random}) {
  final rng = random ?? _readDelayRandom;
  if (completedPages > 0 && completedPages % 5 == 0) {
    return Duration(milliseconds: 15000 + rng.nextInt(13001));
  }
  return Duration(milliseconds: 4000 + rng.nextInt(4001));
}

Duration creatorMediaDelay({Random? random}) {
  final rng = random ?? _readDelayRandom;
  return Duration(milliseconds: 600 + rng.nextInt(1001));
}

Future<void> waitCreatorReadPause(
    Duration delay, Future<void> cancelled) async {
  if (delay <= Duration.zero) return;
  final elapsed = Completer<void>();
  final timer = Timer(delay, elapsed.complete);
  try {
    await Future.any<void>([elapsed.future, cancelled]);
  } finally {
    timer.cancel();
  }
}

Future<({Map<String, dynamic> author, List<Map<String, dynamic>> works})>
    collectCreatorWorks({
  required String authorId,
  required Future<Map<String, dynamic>> Function(Object cursor, int count)
      fetch,
  Object initialCursor = 0,
  int? latest,
  Map<String, dynamic>? checkpoint,
  Map<String, dynamic>? archivedAuthor,
  Future<void> Function(Map<String, Object?>)? onPage,
  Future<void> Function(Map<String, dynamic> author,
          List<Map<String, dynamic>> works, Map<String, Object?> checkpoint)?
      onPersistPage,
  Future<void> Function(
          Map<String, dynamic> author, List<Map<String, dynamic>> works)?
      onPageWorks,
  Duration Function(int completedPages)? pageDelay,
  Future<void> Function(Duration delay, int completedPages)? onPause,
  Future<Map<String, dynamic>> Function(String workId)? restoreWork,
  bool Function(String workId)? shouldRestorePersistedWork,
}) async {
  final persistedCheckpoint = checkpoint?['persisted'] == true;
  final persistMode = latest == null &&
      (persistedCheckpoint || onPageWorks != null || onPersistPage != null);
  if (checkpoint != null &&
      (checkpoint['author_id'] != authorId ||
          (!persistMode && restoreWork == null) ||
          archivedAuthor?['id'] != authorId)) {
    throw const CreatorChannelException('同步进度与当前博主不匹配。');
  }
  final restored = {
    for (final (id, time) in ((checkpoint?['works'] as Map?) ?? const {})
        .entries
        .map((entry) => (entry.key as String, entry.value as num)))
      id: <String, dynamic>{'id': id, 'published_at': time},
  };
  final works = {...restored};
  final cursors = <Object>{
    for (final item in ((checkpoint?['cursors'] as List?) ?? const []))
      if (item is int || item is String) item,
  };
  Map<String, dynamic>? author;
  Object? cursor =
      checkpoint == null ? initialCursor : checkpoint['next_cursor'];
  final pinned =
      ((checkpoint?['pinned_ids'] as List?) ?? const []).cast<String>().toSet();
  int remaining() =>
      latest == null ? 20 : latest - (works.length - pinned.length);

  while (cursor != null && remaining() > 0) {
    if (!cursors.add(cursor)) {
      throw const CreatorChannelException('平台返回重复游标，未保存本次同步。');
    }
    final page = await fetch(cursor, remaining().clamp(1, 20));
    final profile = page['author'];
    final posts = page['posts'];
    final next = page['next_cursor'];
    final validNext = next == null ||
        (next is int && next >= 0) ||
        (next is String && next.isNotEmpty);
    if (profile is! Map<String, dynamic> ||
        profile['id'] != authorId ||
        posts is! List ||
        !validNext) {
      throw const CreatorChannelException('平台返回的作者或分页数据有误，未保存本次同步。');
    }
    if (profile['profile_complete'] != false) {
      author ??= profile;
    } else if (cursor == initialCursor ||
        posts.isEmpty ||
        (author == null && archivedAuthor == null)) {
      throw const CreatorChannelException('平台分页缺少可核对的作者资料，未保存本次同步。');
    }
    final pageWorks = <Map<String, dynamic>>[];
    for (final post in posts) {
      if (post is! Map<String, dynamic> ||
          post['id'] is! String ||
          post['published_at'] is! num) {
        throw const CreatorChannelException('平台作品数据不完整，未保存本次同步。');
      }
      final id = post['id'] as String;
      if (post['pinned'] == true) {
        if (latest != null && !works.containsKey(id)) pinned.add(id);
      } else {
        pinned.remove(id);
      }
      works.putIfAbsent(id, () => post);
      pageWorks.add(post);
    }
    if (next != null && cursors.contains(next)) {
      throw const CreatorChannelException('平台返回重复游标，未保存本次同步。');
    }
    cursor = remaining() <= 0 ? null : next;
    if (persistMode && onPageWorks != null && pageWorks.isNotEmpty) {
      await onPageWorks(author ?? archivedAuthor!, pageWorks);
    }
    if (onPage != null || onPersistPage != null) {
      final progress = <String, Object?>{
        'author_id': authorId,
        'next_cursor': cursor,
        'cursors': cursors.toList(),
        if (persistMode) 'persisted': true,
        if (pinned.isNotEmpty) 'pinned_ids': pinned.toList(),
        'works': {
          for (final work in works.values)
            work['id'] as String: work['published_at'] as num,
        },
      };
      if (onPersistPage != null) {
        await onPersistPage(author ?? archivedAuthor!, pageWorks, progress);
      }
      await onPage?.call(progress);
    }
    if (cursor != null && remaining() > 0 && pageDelay != null) {
      final delay = pageDelay(cursors.length);
      if (delay > Duration.zero) {
        if (onPause != null) {
          await onPause(delay, cursors.length);
        } else {
          await Future<void>.delayed(delay);
        }
      }
    }
  }
  final ordered = works.values.toList()
    ..sort((a, b) {
      final time =
          (b['published_at'] as num).compareTo(a['published_at'] as num);
      return time == 0
          ? (b['id'] as String).compareTo(a['id'] as String)
          : time;
    });
  final selected = <Map<String, dynamic>>[];
  for (final work in latest == null ? ordered : ordered.take(latest)) {
    final id = work['id'] as String;
    if (restored.containsKey(id)) {
      final needsRestore = !persistMode ||
          (shouldRestorePersistedWork != null &&
              restoreWork != null &&
              shouldRestorePersistedWork(id));
      if (!needsRestore) continue;
      final current = await restoreWork!(id);
      if (current['id'] != id) {
        throw const CreatorChannelException('重新读取的平台作品标识不符。');
      }
      selected.add(current);
    } else {
      selected.add(work);
    }
  }
  return (author: author ?? archivedAuthor!, works: selected);
}
