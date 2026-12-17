part of 'creator_roundtable_page.dart';

extension _LibrarySync on _CreatorRoundtablePageState {
  bool _syncActive(LocalRow creator) {
    final id = creator['id'];
    return _runningSyncs.containsKey(id) ||
        _mediaJobs.containsKey(id) ||
        _expertCancels.containsKey(id) ||
        _openSyncDialogs.contains(id) ||
        _backgroundImports[creator['source_account_id']]?.status.value.stage.inProgress == true;
  }
}

bool _isSyncPaused(LocalRow? pending) =>
    const {'paused', 'interrupted'}.contains(pending?['status']);

Future<void> _showLibrarySync(BuildContext context, _SyncSheet sheet) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: '关闭',
  barrierColor: const Color(0x6607080b),
  transitionDuration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 180),
  pageBuilder: (ctx, _, __) => Theme(data: roundtableDialogTheme(ctx), child: sheet),
  transitionBuilder: (_, animation, __, child) => BackdropFilter(
    filter: ImageFilter.blur(sigmaX: 1.5 * animation.value, sigmaY: 1.5 * animation.value),
    child: FadeTransition(opacity: animation, child: child),
  ),
);

class _SyncSheet extends StatefulWidget {
  const _SyncSheet(this.host, this.creator, this.works, this.store, this.model, this.initialJobs);
  final _CreatorRailJobs? initialJobs;
  final _CreatorRoundtablePageState host;
  final LocalRow creator;
  final List<LocalRow> works;
  final LocalWorkspaceStore store;
  final String? model;
  @override
  State<_SyncSheet> createState() => _SyncSheetState();
}

class _SyncSheetState extends State<_SyncSheet> {
  _CreatorRoundtablePageState get host => widget.host;
  String get id => widget.creator['id'] as String;
  String get source => widget.creator['source_account_id'] as String;
  _CreatorImportRun? get job => host._backgroundImports[source];
  LocalWorkspaceStore get store => widget.store;
  _CreatorImportRun? watching;
  int tab = 0;
  int _loadSeq = 0;
  bool loading = true;
  String? error;
  final selections = [<String>{}, <String>{}];
  final past = <String, Map<String, dynamic>>{};
  final visited = <Object>{};
  late Object? cursor =
      CreatorPlatform.fromChannel(widget.creator['channel'] as String?) ==
              CreatorPlatform.xiaohongshu
          ? ''
          : 0;
  Map<String, dynamic>? author;
  CreatorChannelAdapter? reader;
  _CreatorRailJobs? jobs;
  late List<LocalRow> works = widget.works;
  List<LocalRow>? records;
  int? floor;
  bool get blocked =>
      jobs?.pendingImport != null ||
      jobs?.pendingSync != null ||
      host._syncFailures.containsKey(id);
  List<Map<String, dynamic>> get items =>
      tab == 0 ? (host._updates[id]?.works ?? []) : past.values.toList();
  bool get alive => mounted && host.mounted;

  @override
  void initState() {
    super.initState();
    jobs = widget.initialJobs;
    final run = job;
    if (run != null && run.status.value.stage.inProgress) {
      _watch(run);
    } else {
      _init();
    }
  }

  @override
  void dispose() {
    reader?.close();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      jobs = await host._readCreatorRailJobs(store, id);
      final prefs = await SharedPreferences.getInstance();
      floor = prefs.getInt(host._pendingKey(id));
      if (!alive) return;
      if (job?.status.value.stage.inProgress == true) {
        _watch(job!);
        return;
      }
      if (!blocked && !host._syncActive(widget.creator) && host._updates[id] == null) {
        await _load(0);
        return;
      }
    } catch (_) {
      error = '读取同步状态失败，请重新打开。';
    }
    if (alive) setState(() => loading = false);
  }

  // Read only a bounded number of pages at a time. Never import during preview.
  Future<void> _older(int seq) async {
    final platform =
        CreatorPlatform.fromChannel(widget.creator['channel'] as String?);
    final cookie = await readCreatorPlatformSession(host.ref, platform);
    if (!alive || seq != _loadSeq) return;
    if (cookie.isEmpty) {
      throw CreatorChannelException('请先连接${platform.label}。',
          code: 'auth_required');
    }
    final service = createCreatorPlatformAdapter(host.ref, platform);
    reader = service;
    final pause = host.ref.read(creatorDouyinPagePauseProvider);
    final known = works.map((w) => w['source_work_id']).toSet();
    final latest = works.fold<int>(
      0,
      (v, w) => math.max(v, ((w['published_at'] as num?) ?? 0) ~/ 1000),
    );
    final since = math.min(floor ?? latest, latest);
    try {
      for (int i = 0; i < 6 && cursor != null; i++) {
        if (i > 0) await Future<void>.delayed(pause(visited.length));
        if (!alive || seq != _loadSeq) return;
        final page = await service.readAuthorPage(
          cookie: cookie,
          authorId: source,
          cursor: cursor!,
          count: 20,
          onStatus: (_) {},
        );
        if (!alive || seq != _loadSeq) return;
        final profile = page['author'];
        final next = page['next_cursor'];
        final validNext = next == null ||
            (next is int && next >= 0) ||
            (next is String && next.isNotEmpty);
        if (profile is! Map<String, dynamic> ||
            profile['id'] != source ||
            page['posts'] is! List ||
            !validNext ||
            (next != null && (next == cursor || visited.contains(next)))) {
          throw const CreatorChannelException('作品分页异常，请重新打开。');
        }
        if (profile['profile_complete'] != false) author ??= profile;
        final before = past.length;
        for (final w in (page['posts'] as List).whereType<Map<String, dynamic>>()) {
          final time = w['published_at'], key = w['id'];
          if (key is String &&
              time is num &&
              (since == 0 || time < since) &&
              !known.contains(key) &&
              !(host._updates[id]?.works.any((e) => e['id'] == key) ?? false)) {
            past[key] = w;
          }
        }
        visited.add(cursor!);
        cursor = next;
        if (past.length > before) break;
      }
    } finally {
      service.close();
      if (reader == service) reader = null;
    }
  }

  Future<void> _load(int target) async {
    final seq = ++_loadSeq;
    reader?.close();
    reader = null;
    setState(() {
      tab = target;
      loading = true;
      error = null;
    });
    String? nextError;
    try {
      if (target == 2) {
        final history = await store.creatorSyncHistory(id);
        if (seq != _loadSeq) return;
        records = history;
      } else if (target == 1) {
        await _older(seq);
        if (seq != _loadSeq) return;
      } else {
        // The same check may already be running in the roundtable.
        if (host._checking.isEmpty) {
          await host._checkUpdates(
            store,
            [widget.creator],
            onFailure: (m) => nextError = m,
            quiet: true,
          );
        } else {
          while (alive && seq == _loadSeq && host._checking.isNotEmpty) {
            await Future<void>.delayed(const Duration(milliseconds: 200));
          }
          if (alive && seq == _loadSeq && host._updates[id] == null) {
            nextError = '未能确认更新，请再检查一次。';
          }
        }
        if (seq != _loadSeq) return;
        selections[0].retainAll(items.map((w) => w['id'] as String));
      }
    } on CreatorChannelException catch (e) {
      if (seq != _loadSeq) return;
      nextError = e.message;
      if (e.requiresLogin && alive) await host._configureChannel();
    } on XhsSessionCheckException catch (e) {
      nextError = e.message;
    } on PlatformWebViewException catch (e) {
      nextError = e.message;
    } catch (_) {
      if (seq != _loadSeq) return;
      nextError = '读取失败，请稍后重试。';
    }
    if (alive && seq == _loadSeq) {
      setState(() {
        error = nextError;
        loading = false;
      });
    }
  }

  Future<void> _watch(_CreatorImportRun run) async {
    if (!alive) return;
    setState(() {
      watching = run;
      loading = false;
      error = null;
    });
    await run.processing;
    if (!alive) return;
    try {
      host._invalidateCreatorRailState(store, id);
      jobs = await host._readCreatorRailJobs(store, id);
      works = await store.creatorWorks(id);
      if (!alive) return;
      final known = works.map((w) => w['source_work_id']).toSet();
      past.removeWhere((k, _) => known.contains(k));
      host._redraw(() => host._updates[id]?.works.removeWhere((w) => known.contains(w['id'])));
      for (final s in selections) {
        s.clear();
      }
      if (run.status.value.stage == CreatorImportStage.paused ||
          run.status.value.stage == CreatorImportStage.failed) {
        watching = null;
      }
      if (run.status.value.stage == CreatorImportStage.failed && !blocked) {
        setState(() {
          error = run.status.value.message;
        });
        return;
      }
      // Keep the compact result visible until dismissed.
      setState(() {});
    } catch (_) {
      if (!alive) return;
      setState(() {
        watching = null;
        error = '请重新打开查看最新进度。';
      });
    }
  }

  Future<void> _start() async {
    if (loading || tab == 2 || blocked || host._syncActive(widget.creator)) {
      return;
    }
    final chosen = items.where((w) => selections[tab].contains(w['id'])).toList();
    if (chosen.isEmpty) return;
    setState(() => loading = true);
    try {
      final fresh = host._updates[id];
      final profile = tab == 1 ? author : fresh?.author;
      if (profile == null || profile['id'] != source) {
        throw const FormatException();
      }
      if (tab == 0) {
        final prefs = await SharedPreferences.getInstance();
        floor = fresh!.works.map((w) => (w['published_at'] as num).toInt()).reduce(math.min);
        if (!await prefs.setInt(host._pendingKey(id), floor!)) {
          throw const FormatException();
        }
      }
      if (!alive) return;
      if (host._syncActive(widget.creator) || host._checking.contains(id)) {
        throw const FormatException();
      }
      final run = job ?? _CreatorImportRun();
      host._startCreatorImport(
        store,
        source,
        run,
        widget.model,
        creator: widget.creator,
        preview: {
          'author': profile,
          'posts': chosen,
          'limited': true,
          'sync_scope': tab == 0 ? 'new' : 'past',
        },
      );
      if (tab == 0 && fresh != null) {
        host._redraw(
          () => host._updates[id] = (
            author: fresh.author,
            works: fresh.works.where((w) => !chosen.contains(w)).toList(),
          ),
        );
      }
      _watch(run);
    } catch (_) {
      if (alive) {
        setState(() {
          loading = false;
          error = '无法开始同步，请重新检查作品。';
        });
      }
    }
  }

  // After a relaunch there is no in-memory counter. Restrict the count to
  // videos in this checkpoint, excluding other batches and image posts.
  _SyncCount? _pausedCount(LocalRow pending, CreatorImportStage stage) {
    final live = job?.progress.value;
    if (live != null && live.stage == stage) return live;
    if (stage != CreatorImportStage.transcribing || pending['result_payload'] is! String) {
      return null;
    }
    final Map ids;
    try {
      final payload = jsonDecode(pending['result_payload'] as String);
      if (payload is! Map || payload['works'] is! Map) return null;
      ids = payload['works'] as Map;
    } on FormatException {
      return null;
    }
    var total = 0, done = 0;
    for (final work in works) {
      if (!ids.containsKey(work['source_work_id'])) continue;
      final metadata = host._creatorWorkMetadata(work);
      if (metadata['work_type'] == 'images' ||
          (metadata['images'] as List? ?? const []).isNotEmpty ||
          creatorHasArticleBodyOnly(metadata)) {
        continue;
      }
      total++;
      if ((work['transcript'] as String? ?? '').trim().isNotEmpty) done++;
    }
    return total == 0 ? null : (stage: stage, done: done, total: total);
  }

  void _resume(LocalRow pending) {
    if (!alive || host._syncActive(widget.creator)) return;
    final run = job ?? _CreatorImportRun();
    host._startCreatorImport(
      store,
      source,
      run,
      widget.model,
      creator: widget.creator,
      pending: pending,
    );
    _watch(run);
  }

  Widget _history() => ListView(
    children: [
      if (records?.isEmpty == true)
        const Padding(
          padding: EdgeInsets.all(36),
          child: Center(child: Text('还没有同步记录', style: _caption)),
        ),
      for (final r in records ?? <LocalRow>[])
        Builder(
          builder: (ctx) {
            final done = r['status'] == 'complete';
            final status = switch (r['status']) {
              'complete' => '已完成',
              'paused' => '已暂停',
              'running' => '进行中',
              'interrupted' => '已中断',
              _ => '未完成',
            };
            final title = switch (r['scope']) {
              'new' => '同步新作品',
              'past' => '补齐往期作品',
              _ => '同步作品',
            };
            final n = r['work_total'] as int? ?? 0;
            final stamp = DateTime.fromMillisecondsSinceEpoch(
              r['updated'] as int,
            ).toString().substring(0, 16);
            return ExpansionTile(
              tilePadding: EdgeInsets.zero,
              leading: Icon(
                done ? Icons.check_circle_outline : Icons.history,
                color: done ? _mint : _recordInk,
                size: 20,
              ),
              title: Text(
                n > 0 ? (done ? '$title · 本批已完成 $n 条' : '$title · $n 条') : title,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              subtitle: Text('$stamp    $status', style: _caption),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      r['error'] as String? ??
                          (done
                              ? (r['kind'] == 'creator-import' ? '导入流程已完成' : '作品列表已保存')
                              : '当前阶段 · ${_importStage(r['stage']).stepLabel}'),
                      style: _caption,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      widget.host._syncKnowledgeActions(store, widget.creator, works, widget.model),
    ],
  );

  Widget _body() {
    if (loading && jobs == null) {
      return const Center(child: CupertinoActivityIndicator());
    }
    final pending = jobs?.pendingImport;
    if (pending != null && !host._syncActive(widget.creator)) {
      final stage = _importStage(pending['stage']);
      final message = pending['error'] as String? ?? '';
      final news = host._updates[id]?.works.length ?? 0;
      return Center(
        child: SingleChildScrollView(
          child: Column(
            children: [
              const Icon(Icons.pause_circle_outline, color: _mint, size: 38),
              const SizedBox(height: 16),
              Text(
                '${_importStatusLabel(pending)} · ${stage.stepLabel}',
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              if (message.isNotEmpty) Text(message, style: _caption, textAlign: TextAlign.center),
              if (news > 0) Text('另有 $news 个新作品，完成当前任务后可选择同步。', style: _caption),
              const SizedBox(height: 22),
              FilledButton(
                style: roundtablePrimaryButtonStyle(minHeight: 40),
                onPressed: () => _resume(pending),
                child: Text(stage == CreatorImportStage.downloading ? '继续归档' : stage.resumeLabel),
              ),
              if (_isDistillModelSetupError(message))
                TextButton(
                  onPressed: () {
                    Navigator.pop(context);
                    host._openDistillSettings();
                  },
                  child: const Text('配置模型'),
                ),
            ],
          ),
        ),
      );
    }
    if (blocked || host._syncActive(widget.creator)) {
      return SingleChildScrollView(
        child: host._syncCard(widget.creator, store, works, widget.model),
      );
    }
    final list = items;
    final picks = selections[tab == 1 ? 1 : 0];
    final count = picks.length;
    final more = tab == 1 && cursor != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (final (i, label) in ['新作品', '补齐往期作品', '同步记录'].indexed)
              Expanded(
                child: InkWell(
                  onTap: tab == i
                      ? null
                      : () {
                          if (i == 2 ||
                              (i == 1 && past.isEmpty && cursor != null) ||
                              (i == 0 && host._updates[id] == null)) {
                            _load(i);
                          } else {
                            _loadSeq++;
                            reader?.close();
                            reader = null;
                            setState(() {
                              tab = i;
                              loading = false;
                              error = null;
                            });
                          }
                        },
                  child: Container(
                    alignment: Alignment.center,
                    height: 49,
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: tab == i ? _mint : Colors.white12,
                          width: tab == i ? 2 : 1,
                        ),
                      ),
                    ),
                    child: Text(
                      i == 0 && host._updates[id]?.works.isNotEmpty == true
                          ? '新作品  ${host._updates[id]!.works.length}'
                          : label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: tab == i ? _mint : _recordInk,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        if (error != null)
          Text(error!, style: _caption, maxLines: 3, overflow: TextOverflow.ellipsis),
        if (loading)
          const Expanded(child: Center(child: CupertinoActivityIndicator()))
        else if (tab == 2)
          Expanded(child: _history())
        else if (list.isEmpty)
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    error == null ? Icons.check_circle_outline : Icons.info_outline,
                    color: _mint,
                    size: 38,
                  ),
                  const SizedBox(height: 15),
                  Text(
                    error != null
                        ? '暂时无法确认'
                        : tab == 0
                        ? '已是最新'
                        : more
                        ? '本页没有遗漏的作品'
                        : '往期作品已全部同步',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 9),
                  Text('作品库中已有 ${works.length} 条作品', style: _caption),
                  const SizedBox(height: 22),
                  OutlinedButton(
                    onPressed: () => _load(tab == 1 && !more ? 2 : tab),
                    child: Text(
                      tab == 0
                          ? '检查更新'
                          : more
                          ? '查找更早的作品'
                          : '查看同步记录',
                    ),
                  ),
                ],
              ),
            ),
          )
        else ...[
          Text(
            tab == 0 ? '只同步勾选的新作品。' : '只同步勾选的往期作品，已自动去重。',
            style: _caption,
          ),
          if (works.isNotEmpty)
            const Text(
              '同步会复用符合条件的提炼结果。新提炼和知识整合会消耗模型额度。',
              style: _caption,
            ),
          Row(
            children: [
              Checkbox(
                tristate: true,
                value: count == 0
                    ? false
                    : count == list.length
                    ? true
                    : null,
                onChanged: (_) => setState(() {
                  if (count == list.length) {
                    picks.clear();
                  } else {
                    picks.addAll(list.map((w) => w['id'] as String));
                  }
                }),
              ),
              const Text('全选'),
              const Spacer(),
              if (tab == 0 || more)
                TextButton.icon(
                  onPressed: () => _load(tab),
                  icon: const Icon(Icons.refresh, size: 15),
                  label: Text(tab == 0 ? '检查更新' : '查找更早的作品'),
                )
              else
                const Text('已查到最早的作品', style: _caption),
            ],
          ),
          Expanded(
            child: ListView.separated(
              key: ValueKey(tab),
              itemCount: list.length,
              separatorBuilder: (_, __) => const Divider(color: Colors.white10),
              itemBuilder: (_, i) {
                final w = list[i], key = w['id'] as String;
                void toggle() => setState(() {
                  if (!picks.remove(key)) picks.add(key);
                });
                final title = '${w['title'] ?? ''}'.trim();
                return InkWell(
                  onTap: toggle,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        Checkbox(value: picks.contains(key), onChanged: (_) => toggle()),
                        _workCover(
                          host._workThumbnail({'cover_url': w['cover']}),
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
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 7),
                              Text(
                                _recordDate((w['published_at'] as num).toInt() * 1000),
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
          const Divider(color: Colors.white12),
          _gap,
          Row(
            children: [
              Text('已选 $count / ${list.length} 条', style: _caption),
              const Spacer(),
              FilledButton(
                onPressed: count == 0 ? null : _start,
                style: roundtablePrimaryButtonStyle(minHeight: 40),
                child: Text(count == 0 ? '请先勾选作品' : '同步这 $count 条${tab == 0 ? "新作品" : "往期作品"}'),
              ),
            ],
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final run = watching;
    if (run != null) {
      return ListenableBuilder(
        listenable: Listenable.merge([run.status, run.progress]),
        builder: (_, __) {
          final status = run.status.value;
          final count = run.progress.value;
          // Downloads and transcripts overlap. Show the download count until
          // the archiver hands over to transcription.
          final stage =
              status.activeStage == CreatorImportStage.transcribing &&
                  count?.stage == CreatorImportStage.downloading
              ? CreatorImportStage.downloading
              : status.activeStage;
          return _SyncProgress(
            stage: stage,
            count: count?.stage == stage ? count : null,
            state: status.stage,
            onPause: run.pause,
            result: status.message,
          );
        },
      );
    }
    final pending = jobs?.pendingImport;
    if (pending != null && _isSyncPaused(pending) && !host._syncActive(widget.creator)) {
      final stage = _importStage(pending['stage']);
      return _SyncProgress(
        stage: stage,
        count: _pausedCount(pending, stage),
        state: CreatorImportStage.paused,
        onResume: () => _resume(pending),
      );
    }
    return Align(
      alignment: Alignment.centerRight,
      child: Material(
        color: const Color(0xff191b20),
        child: Container(
          width: 492,
          height: double.infinity,
          decoration: const BoxDecoration(
            border: Border(left: BorderSide(color: Colors.white12)),
          ),
          padding: const EdgeInsets.fromLTRB(26, 24, 26, 18),
          child: SafeArea(child: _drawer()),
        ),
      ),
    );
  }

  Widget _drawer() => Column(
    children: [
      Row(
        children: [
          const Text('同步作品', style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
          const Spacer(),
          IconButton(
            tooltip: '关闭',
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Expanded(child: _body()),
    ],
  );
}

class _SyncProgress extends StatelessWidget {
  const _SyncProgress({
    required this.stage,
    required this.state,
    required this.count,
    this.onPause,
    this.onResume,
    this.result,
  });

  final CreatorImportStage stage;
  final CreatorImportStage state;
  final _SyncCount? count;
  final VoidCallback? onPause, onResume;
  final String? result;

  bool get paused => state == CreatorImportStage.paused;
  bool get pausing => state == CreatorImportStage.pausing;
  bool get complete => state == CreatorImportStage.published || state == CreatorImportStage.saved;

  static const labels = {
    CreatorImportStage.saving: '获取作品列表',
    CreatorImportStage.downloading: '保存原视频',
    CreatorImportStage.transcribing: '提取逐字稿',
    CreatorImportStage.analyzing: '更新知识资产',
  };

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 940;
    final title = switch (state) {
      CreatorImportStage.paused => '同步已暂停',
      CreatorImportStage.pausing => '正在暂停',
      CreatorImportStage.saved => '作品已保存',
      CreatorImportStage.published => '同步完成',
      CreatorImportStage.failed => '同步未完成',
      _ => '同步作品',
    };
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, narrow ? 63 : 70, 14, 12),
        child: Align(
          alignment: Alignment.topRight,
          child: Material(
            key: const ValueKey('sync-progress'),
            color: const Color(0xff1d1f24),
            surfaceTintColor: Colors.transparent,
            elevation: 18,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              side: const BorderSide(color: Color(0x24ffffff)),
              borderRadius: BorderRadius.circular(20),
            ),
            child: SizedBox(
              width: 412,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(25, 16, 13, 18),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 19,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: '关闭面板',
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close, size: 21, color: Color(0xffc2c5cb)),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(26, 0, 26, 27),
                      child: Column(
                        children: [
                          for (final entry in labels.entries)
                            _step(context, entry.key, entry.value),
                        ],
                      ),
                    ),
                    const Divider(height: 1, thickness: 1, color: Color(0x14ffffff)),
                    _footer(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _step(BuildContext context, CreatorImportStage step, String label) {
    final done =
        state == CreatorImportStage.published ||
        (state == CreatorImportStage.saved && step != CreatorImportStage.analyzing) ||
        step.index < stage.index;
    final current = !complete && step == stage;
    final last = step == CreatorImportStage.analyzing;
    final idle = paused || pausing || state == CreatorImportStage.failed;
    final counter = current ? count : null;
    final accent = idle ? const Color(0xffd9dce4) : _mint;
    final track = counter == null ? null : (counter.done / counter.total).clamp(0.0, 1.0);
    final double diameter = current
        ? 25
        : done
        ? 19
        : 15;
    final animate = !idle && !MediaQuery.disableAnimationsOf(context);
    return Stack(
      children: [
        if (!last)
          Positioned(
            left: 12,
            top: 26,
            bottom: 2,
            width: 1,
            child: ColoredBox(color: done ? const Color(0xff3c5f58) : const Color(0xff404348)),
          ),
        Padding(
          padding: EdgeInsets.only(bottom: last ? 0 : 25),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox.square(
                dimension: 25,
                child: Center(
                  child: Container(
                    width: diameter,
                    height: diameter,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: current
                          ? accent
                          : done
                          ? const Color(0xff28453f)
                          : null,
                      border: current || done
                          ? null
                          : Border.all(color: const Color(0xff60656e), width: 1.5),
                    ),
                    child: done
                        ? const Icon(Icons.check_rounded, color: _mint, size: 14)
                        : !current
                        ? null
                        : idle
                        ? const Icon(Icons.pause_rounded, color: Color(0xff23282e), size: 16)
                        : const _SyncWave(color: Color(0xff123b33)),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 25),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              current && !idle ? '正在$label' : label,
                              style: TextStyle(
                                color: current
                                    ? Colors.white
                                    : done
                                    ? const Color(0xffc1c6d0)
                                    : const Color(0xff969da9),
                                fontWeight: current ? FontWeight.w600 : FontWeight.w400,
                                fontSize: current ? 16 : 14,
                              ),
                            ),
                          ),
                          if (counter != null)
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: '${counter.done}',
                                    style: TextStyle(
                                      color: accent,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  TextSpan(text: ' / ${counter.total} 条'),
                                ],
                              ),
                              style: const TextStyle(color: Color(0xffb1b6c1), fontSize: 14),
                            ),
                        ],
                      ),
                    ),
                    if (current && last && !idle && result != null &&
                        (result!.startsWith('蒸馏 ') || result!.startsWith('知识图谱 · ')))
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(result!, style: _caption),
                      ),
                    if (current && (track != null || !idle))
                      Padding(
                        padding: EdgeInsets.only(top: 13, bottom: last ? 0 : 9),
                        child: LinearProgressIndicator(
                          value: track ?? (animate ? null : 0),
                          semanticsLabel: label,
                          minHeight: 6,
                          borderRadius: BorderRadius.circular(5),
                          backgroundColor: const Color(0xff373a41),
                          color: accent,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _footer() {
    final hint = switch (state) {
      CreatorImportStage.paused => '进度已保存，可随时继续',
      CreatorImportStage.pausing => '正在保存当前进度…',
      CreatorImportStage.published => '作品和知识资产已更新',
      CreatorImportStage.saved || CreatorImportStage.failed => result ?? '',
      _ => '关闭面板后，任务会在后台继续',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 17),
      child: Row(
        children: [
          Expanded(
            child: Text(hint, style: const TextStyle(color: Color(0xffacb2bd), fontSize: 13)),
          ),
          if (!complete && state != CreatorImportStage.failed) ...[
            const SizedBox(width: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                minimumSize: const Size(0, 37),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                side: paused ? BorderSide.none : const BorderSide(color: Color(0x2cffffff)),
                foregroundColor: paused ? const Color(0xff122f28) : Colors.white,
                backgroundColor: paused ? _mint : const Color(0x08ffffff),
                textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              onPressed: pausing
                  ? null
                  : paused
                  ? onResume
                  : onPause,
              icon: Icon(paused ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 18),
              label: Text(
                paused
                    ? '继续同步'
                    : pausing
                    ? '正在暂停'
                    : '暂停同步',
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SyncWave extends StatefulWidget {
  const _SyncWave({required this.color});
  final Color color;
  @override
  State<_SyncWave> createState() => _SyncWaveState();
}

class _SyncWaveState extends State<_SyncWave> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 16,
    height: 16,
    child: AnimatedBuilder(
      animation: _controller,
      builder: (_, __) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final (i, h) in [6, 11, 15, 10, 5].indexed)
            Container(
              width: 2,
              height: h * (.78 + .22 * math.sin(_controller.value * 2 * math.pi + i * 1.5)),
              decoration: BoxDecoration(
                color: widget.color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      ),
    ),
  );
}
