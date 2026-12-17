part of 'creator_roundtable_page.dart';

typedef CreatorUpdates = ({
  Map<String, dynamic> author,
  List<Map<String, dynamic>> works,
});

/// Published timestamps in the archive are milliseconds. Douyin returns
/// seconds, and pinned older works can occur on the first page.
Future<CreatorUpdates> detectCreatorUpdates<C extends Object>({
  required String authorId,
  required List<LocalRow> local,
  required Future<Map<String, dynamic>> Function(C, int) fetch,
  required Duration Function(int) delay,
  Object initialCursor = 0,
  int? pendingSince,
}) async {
  final known = local.map((w) => w['source_work_id']).toSet();
  final newest = local.fold<int>(
    0,
    (v, w) => math.max(v, ((w['published_at'] as num?) ?? 0) ~/ 1000),
  );
  final since = pendingSince == null ? newest : math.min(newest, pendingSince);
  // Decide which undated cards are new before the collector sorts by date/ID.
  final undated = <String, Map<String, dynamic>>{};
  var reachedArchive = false;
  final result = await collectCreatorWorks(
    authorId: authorId,
    initialCursor: initialCursor,
    pageDelay: delay,
    fetch: (cursor, count) async {
      final page = await fetch(cursor as C, count);
      final posts = page['posts'];
      if (posts is List) {
        var stop = posts.isEmpty || (since == 0 && local.isEmpty);
        for (final post in posts.whereType<Map<String, dynamic>>()) {
          final id = post['id'];
          if (id is! String || post['pinned'] == true) continue;
          final time = post['published_at'];
          if (known.contains(id)) {
            reachedArchive = true;
            if (since == 0 || time == 0) stop = true;
          } else if (!reachedArchive && time == 0) {
            undated.putIfAbsent(id, () => post);
          }
          if (time is num && time > 0 && time < since) {
            reachedArchive = true;
            stop = true;
          }
        }
        if (stop) return {...page, 'next_cursor': null};
      }
      return page;
    },
  );
  return (
    author: result.author,
    works: [
      for (final post in result.works)
        if (!known.contains(post['id']) &&
            (post['published_at'] as num) > 0 &&
            (post['published_at'] as num) >= since)
          post,
      ...undated.values,
    ],
  );
}

extension _UpdateChecks on _CreatorRoundtablePageState {
  String _pendingKey(String id) => 'creator_roundtable.unselected.$id';

  Future<void> _checkUpdates(
    LocalWorkspaceStore store,
    List<LocalRow> creators, {
    bool automatic = false,
    String? model,
    bool review = false,
    bool quiet = false,
    ValueChanged<String>? onFailure,
  }) async {
    if (_checking.isNotEmpty) {
      if (!automatic) _showNotice('正在检查更新，请稍候。');
      return;
    }
    final targets = creators
        .where(
          (c) =>
              CreatorPlatform.isSupportedChannel(c['channel']) &&
              c['source_account_id'] is String,
        )
        .toList();
    if (targets.isEmpty) return;
    _redraw(() => _checking.addAll(targets.map((c) => c['id'] as String)));
    var failed = 0, found = 0;
    final unavailable = <CreatorPlatform, String>{};
    var reconnect = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final wait = ref.read(creatorDouyinPagePauseProvider);
      final sessions = <CreatorPlatform, String>{};
      for (final c in targets) {
        if (!mounted) return;
        final id = c['id'] as String;
        if (_runningSyncs.containsKey(id) ||
            _backgroundImports[c['source_account_id']]?.status.value.stage.inProgress == true) {
          continue;
        }
        final platform = CreatorPlatform.fromChannel(c['channel'] as String?);
        if (!sessions.containsKey(platform) &&
            !unavailable.containsKey(platform)) {
          try {
            final session = await readCreatorPlatformSession(ref, platform);
            if (session.isEmpty) {
              unavailable[platform] = '请连接${platform.label}后重试。';
              reconnect = true;
            } else {
              sessions[platform] = session;
            }
          } on XhsSessionCheckException catch (error) {
            unavailable[platform] = error.message;
          } on PlatformWebViewException catch (error) {
            unavailable[platform] = error.message;
          } catch (_) {
            unavailable[platform] = '无法读取${platform.label}登录状态，请重试。';
          }
        }
        if (!mounted) return;
        final cookie = sessions[platform];
        if (cookie == null) {
          failed++;
          continue;
        }
        final reader = createCreatorPlatformAdapter(ref, platform);
        _updateReaders.add(reader);
        try {
          final authorId = c['source_account_id'] as String;
          final local = await store.creatorWorks(id);
          if (!mounted) return;
          final result = await detectCreatorUpdates<Object>(
            authorId: authorId,
            initialCursor: platform == CreatorPlatform.xiaohongshu ? '' : 0,
            local: local,
            pendingSince: prefs.getInt(_pendingKey(id)),
            delay: wait,
            fetch: (cursor, count) => reader.readAuthorPage(
              cookie: cookie,
              authorId: authorId,
              cursor: cursor,
              count: count,
              onStatus: (_) {},
            ),
          );
          if (!mounted) return;
          _redraw(() => _updates[id] = result);
          found += result.works.length;
          if (result.works.isEmpty) await prefs.remove(_pendingKey(id));
        } on CreatorChannelException catch (e) {
          if (e.requiresLogin) {
            sessions.remove(platform);
            unavailable[platform] = e.message;
            reconnect = true;
          }
          failed++;
        } catch (_) {
          failed++;
        } finally {
          reader.close();
          _updateReaders.remove(reader);
        }
      }
      if (failed > 0) {
        onFailure?.call(unavailable.values.firstOrNull ?? '检查失败，请稍后重试。');
      }
      if (mounted && !automatic && reconnect) await _configureChannel();
      if (!mounted || automatic || quiet) return;
      if (unavailable.isNotEmpty && found == 0) {
        _showNotice(unavailable.values.join(' '));
      } else if (review && found > 0) {
        await _reviewUpdates(store, targets.single, model);
      } else {
        final message = found > 0
            ? "发现 $found 个新作品"
            : failed == 0
                ? "暂无新作品"
                : "未发现可用更新";
        _showNotice(failed > 0 ? "$message · $failed 位检查失败，请稍后重试" : message);
      }
    } catch (_) {
      onFailure?.call('检查失败，请检查平台授权或网络。');
      if (!automatic && !quiet) _showNotice('检查失败，请检查平台授权或网络。');
    } finally {
      if (mounted) _redraw(_checking.clear);
    }
  }

  Future<void> _reviewUpdates(
    LocalWorkspaceStore store,
    LocalRow creator,
    String? model,
  ) async {
    final id = creator['id'] as String;
    final result = _updates[id];
    if (result == null || result.works.isEmpty) return;
    final pending = await store.lastResumableCreatorImport(id);
    if (!mounted) return;
    if (pending != null) {
      _openCreatorWorks(creator);
      _showNotice('请先完成上次暂停的导入，再同步新作品。');
      return;
    }
    final selected = result.works.map((w) => w['id']).toSet();
    final confirmed = await _studioDrawer<bool>(
      context,
      StatefulBuilder(
        builder: (ctx, update) {
          final total = result.works.length;
          void toggleAll() => update(() {
                if (selected.length == total) {
                  selected.clear();
                } else {
                  selected.addAll(result.works.map((w) => w['id']));
                }
              });
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text('发现 $total 条新作品', style: _headline)),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text('勾选要下载并蒸馏的作品。未选的下次仍可查看。', style: _caption),
              _gap,
              const Divider(color: Colors.white10),
              InkWell(
                onTap: toggleAll,
                child: Row(
                  children: [
                    Checkbox(
                      tristate: true,
                      value: selected.isEmpty
                          ? false
                          : selected.length == total
                              ? true
                              : null,
                      onChanged: (_) => toggleAll(),
                    ),
                    const Text('全选'),
                    const Spacer(),
                    Text('已选 ${selected.length} / $total 条', style: _caption),
                  ],
                ),
              ),
              Expanded(
                child: ListView.separated(
                  itemCount: total,
                  separatorBuilder: (_, __) => const Divider(color: Colors.white10),
                  itemBuilder: (_, i) {
                    final w = result.works[i];
                    final ms = ((w['published_at'] as num?) ?? 0).toInt() * 1000;
                    final title = '${w['title'] ?? ''}'.trim();
                    void toggle() => update(() {
                          if (!selected.remove(w['id'])) selected.add(w['id']);
                        });
                    return InkWell(
                      onTap: toggle,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Row(
                          children: [
                            Checkbox(
                              value: selected.contains(w['id']),
                              onChanged: (_) => toggle(),
                            ),
                            _workCover(
                              _workThumbnail({'cover_url': w['cover']}),
                              w['duration_ms'],
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title.isEmpty ? '未命名作品' : title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '${_recordDate(ms)}    ·    抖音',
                                    style: _caption,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const Divider(color: Colors.white10),
              _gap,
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('稍后再说'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: selected.isEmpty ? null : () => Navigator.pop(ctx, true),
                    style: roundtablePrimaryButtonStyle(minHeight: 40),
                    child: Text('同步并蒸馏 ${selected.length} 条作品'),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
    if (confirmed != true || !mounted) return;
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final remaining = result.works.where((w) => !selected.contains(w['id'])).toList();
    // Keep the lower bound until a subsequent read confirms persistence.
    await prefs.setInt(
      _pendingKey(id),
      (result.works.last['published_at'] as num).toInt(),
    );
    if (!mounted ||
        _runningSyncs.containsKey(id) ||
        _mediaJobs.containsKey(id) ||
        _expertCancels.containsKey(id)) {
      _showNotice('请等当前任务完成再更新。');
      return;
    }
    _redraw(() => _updates[id] = (author: result.author, works: remaining));
    _openCreatorImport(
      store,
      creator['source_account_id'] as String,
      model,
      creator: creator,
      preview: {
        'author': result.author,
        'posts': result.works.where((w) => selected.contains(w['id'])).toList(),
        'limited': true,
      },
    );
  }
}
