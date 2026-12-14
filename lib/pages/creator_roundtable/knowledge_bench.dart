part of 'creator_roundtable_page.dart';

const _recordInk = Color(0xffb0bac9);
const _shelf = Color(0xff1e2025);

class _AssetEntry {
  _AssetEntry(this.kind, this.data, {this.pending = false, this.running = false});
  final CreatorAssetKind kind;
  final LocalRow data;
  final bool pending, running;
  late final int time = (data[pending ? 'updated' : 'created'] as int?) ?? 0;
  late final String title = _readTitle();
  late final String source = _readSource();
  String _readTitle() {
    try {
      if (pending) {
        final request = jsonDecode(data['request_payload'] as String? ?? '{}');
        if (request is Map && request['title'] is String) return request['title'];
      }
    } on FormatException {
      return '未命名${kind.displayName}';
    }
    return '${data['title'] ?? kind.displayName}';
  }

  String _readSource() {
    try {
      final versions = jsonDecode(data['source_snapshot'] as String? ?? '[]');
      if (versions is List) {
        final authors = versions.whereType<Map>().where((e) => e['expert_id'] != null);
        final label = authors.firstOrNull?['asset_scope'];
        if (label is String) return label.split(' · ').first;
        return authors.map((e) => e['name']).whereType<String>().toSet().join('、');
      }
    } on FormatException {
      return '';
    }
    return '';
  }
}

String _recordDate(int ms) {
  if (ms == 0) return '';
  final date = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  final days = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(date.year, date.month, date.day)).inDays;
  final clock = date.toString().substring(11, 16);
  if (days == 0) return '今天 $clock';
  if (days == 1) return '昨天 $clock';
  return '${now.year == date.year ? '' : '${date.year} 年 '}${date.month} 月 ${date.day} 日';
}

Future<T?> _studioDrawer<T>(BuildContext context, Widget child) => showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭',
      barrierColor: const Color(0x9204070b),
      transitionDuration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 240),
      pageBuilder: (ctx, _, __) => Align(
        alignment: Alignment.centerRight,
        child: Theme(
          data: roundtableDialogTheme(ctx),
          child: Material(
            color: const Color(0xff191b20),
            child: Container(
              width: 492,
              height: double.infinity,
              decoration: const BoxDecoration(
                border: Border(left: BorderSide(color: Colors.white12)),
              ),
              padding: const EdgeInsets.fromLTRB(26, 24, 26, 18),
              child: SafeArea(child: child),
            ),
          ),
        ),
      ),
      transitionBuilder: (_, animation, __, panel) => BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 3 * animation.value, sigmaY: 3 * animation.value),
        child: SlideTransition(
          position: Tween(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation),
          child: panel,
        ),
      ),
    );

class _KnowledgeEmptyState extends StatelessWidget {
  const _KnowledgeEmptyState({
    required this.processing,
    required this.available,
    required this.onAction,
  });

  final int processing, available;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final syncing = processing > 0;
    return LayoutBuilder(builder: (context, box) {
      final scale = math.min(box.maxWidth / 1080, box.maxHeight / 480).clamp(.8, 1.1);
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Image.asset(
              ClientAssets.path(syncing
                  ? 'assets/images/knowledge_processing.png'
                  : 'assets/images/knowledge_empty.png'),
              width: 620 * scale,
              height: 208 * scale,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.medium,
              excludeFromSemantics: true,
            ),
            SizedBox(height: 6 * scale),
            Text(syncing ? '正在构建知识图谱' : '创建你的知识图谱',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 26 * scale,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    letterSpacing: .6,
                    color: Colors.white)),
            SizedBox(height: 8 * scale),
            if (syncing)
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.circle, size: 10, color: RoundtablePalette.accent),
                  const SizedBox(width: 9),
                  Text('$processing 位博主处理中',
                      style: const TextStyle(fontSize: 15, height: 1.5,
                          color: RoundtablePalette.accent, fontWeight: FontWeight.w600)),
                  const SizedBox(
                      height: 15, child: VerticalDivider(width: 44, color: Colors.white38)),
                  Text('$available 位可用',
                      style: const TextStyle(fontSize: 15, height: 1.5,
                          color: RoundtablePalette.secondary)),
                ]),
              )
            else
              const Text('蒸馏博主作品后，主题和关联作品将在这里呈现。',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, height: 1.5, color: RoundtablePalette.secondary)),
            SizedBox(height: 24 * scale),
            FilledButton.icon(
              onPressed: onAction,
              style: FilledButton.styleFrom(
                minimumSize: Size(syncing ? 190 : 160, 44),
                backgroundColor: RoundtablePalette.accent,
                foregroundColor: const Color(0xff062923),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontSize: 16, fontWeight: FontWeight.w600),
              ),
              iconAlignment: syncing ? IconAlignment.end : IconAlignment.start,
              icon: syncing
                  ? const Icon(Icons.arrow_forward_rounded, size: 20)
                  : const Icon(Icons.add, size: 22),
              label: Text(syncing ? '查看同步进度' : '添加博主'),
            ),
          ]),
        ),
      );
    });
  }
}

class _KnowledgeBench extends StatefulWidget {
  const _KnowledgeBench({
    required this.emptyHint,
    required this.experts,
    required this.prerequisite,
    required this.action,
    required this.resolve,
    required this.records,
    required this.range,
    required this.sources,
    required this.onCreate,
    required this.onOpen,
    required this.running,
  });
  final String? emptyHint;
  final List<LocalRow> experts;
  final String? prerequisite;
  final String action;
  final VoidCallback resolve;
  final Future<List<_AssetEntry>> records;
  final String range;
  final List<LocalRow> Function() sources;
  final void Function(CreatorAssetKind, AssetRange, LocalRow?) onCreate;
  final void Function(_AssetEntry, bool) onOpen;
  final _AssetEntry? running;
  @override
  State<_KnowledgeBench> createState() => _KnowledgeBenchState();
}

class _KnowledgeBenchState extends State<_KnowledgeBench> {
  bool folded = false;
  AssetRange get selection =>
      KnowledgeSpace.currentRange(context) ?? AssetRange(widget.sources(), widget.range);

  Future<void> _pick() async {
    final result = await pickAssetRange(context, widget.experts, selection);
    if (mounted && result != null) KnowledgeSpace.setRange(context, result);
  }

  void _open(_AssetEntry e, bool download) {
    if (e.pending) {
      widget.onCreate(e.kind, selection, e.data);
    } else {
      widget.onOpen(e, download);
    }
  }

  Future<void> _history(CreatorAssetKind kind, List<_AssetEntry> rows) async {
    final job = await _studioDrawer<_AssetEntry>(context, _AssetHistory(kind, rows, widget.onOpen));
    if (mounted && job != null) _open(job, false);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, box) {
          final compact = box.maxWidth < 940 || MediaQuery.sizeOf(context).height < 760;
          final small = box.maxWidth < 780;
          final low = MediaQuery.sizeOf(context).height < 550;
          final space = compact ? 10.0 : 16.0;
          return DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xff15161a),
              border: widget.emptyHint != null
                  ? const Border(top: BorderSide(color: Colors.white24))
                  : null,
            ),
            child: Padding(
              padding:
                  EdgeInsets.fromLTRB(compact ? 12 : 28, 0, compact ? 12 : 28, folded ? 0 : space),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: compact ? 44 : 57,
                    child: Row(
                      children: [
                        Text(
                          '资产工作台',
                          style:
                              TextStyle(fontSize: compact ? 15 : 17, fontWeight: FontWeight.bold),
                        ),
                        if (widget.emptyHint == null) ...[
                          const SizedBox(width: 12),
                          const SizedBox(height: 16, child: VerticalDivider(color: Colors.white24)),
                        ],
                        if (widget.emptyHint != null) ...[
                          const SizedBox(width: 20),
                          Expanded(
                            child: Text(widget.emptyHint!,
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: _caption),
                          ),
                        ] else if (widget.prerequisite != null) ...[
                          const SizedBox(width: 8),
                          Flexible(child: Text(widget.prerequisite!,
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: _caption)),
                          TextButton(onPressed: widget.resolve, child: Text(widget.action)),
                        ] else ...[
                        if (!small)
                          const Text('  生成范围   ',
                              style: TextStyle(fontSize: 12, color: _recordInk)),
                        ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: box.maxWidth * .41),
                          child: OutlinedButton(
                            onPressed: widget.experts.isEmpty ? null : _pick,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: RoundtablePalette.ink,
                              minimumSize: const Size(0, 30),
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              side: const BorderSide(color: Colors.white12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.checklist, size: 16, color: RoundtablePalette.accent),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    widget.range,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Icon(Icons.expand_more, size: 16),
                              ],
                            ),
                          ),
                        ),
                        ],
                        if (widget.emptyHint == null && widget.prerequisite == null) const Spacer(),
                        TextButton(
                          style: TextButton.styleFrom(
                            side: BorderSide.none,
                            backgroundColor: widget.emptyHint != null ? Colors.transparent : null,
                            padding: widget.emptyHint != null ? const EdgeInsets.only(left: 12) : null,
                          ),
                          onPressed: () => setState(() => folded = !folded),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(folded ? '展开' : '收起', style: _caption),
                              Icon(
                                folded ? Icons.expand_less : Icons.expand_more,
                                size: 17,
                                color: _recordInk,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!folded)
                    FutureBuilder(
                      future: widget.records,
                      builder: (_, snapshot) {
                        final live = widget.running;
                        final rows = [
                          if (live != null) live,
                          for (final row in snapshot.data ?? const <_AssetEntry>[])
                            if (live == null ||
                                live.data['id'] == null ||
                                row.data['id'] != live.data['id'])
                              row,
                        ];
                        final more = CreatorAssetKind.values.any(
                          (k) => rows.where((e) => e.kind == k).length > 2,
                        );
                        final head = compact ? 57.0 : 76.0;
                        final line = compact ? 46.0 : 55.0;
                        final footer = compact ? 31.0 : 41.0;
                        final lines = more ||
                                CreatorAssetKind.values
                                    .any((k) => rows.where((e) => e.kind == k).length >= 2)
                            ? 2
                            : 1;
                        final height =
                            head + (low ? 0 : line * lines) + ((more || low) ? footer : 0) + 2;
                        final width = math.max(
                          190.0,
                          (box.maxWidth - (compact ? 24 : 56) - space * 2) / 3,
                        );
                        final cards = Row(
                          children: [
                            for (final kind in CreatorAssetKind.values) ...[
                              if (kind.index > 0) SizedBox(width: space),
                              SizedBox(
                                width: width,
                                height: height,
                                child: Material(
                                  clipBehavior: Clip.antiAlias,
                                  color: _shelf,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(15),
                                    side: const BorderSide(color: Colors.white12),
                                  ),
                                  child: Column(
                                    children: [
                                      Container(
                                        height: head,
                                        padding:
                                            EdgeInsets.symmetric(horizontal: width < 270 ? 9 : 16),
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            colors: [
                                              const [
                                                Color(0xff263b3a),
                                                Color(0xff273347),
                                                Color(0xff332f45),
                                              ][kind.index],
                                              _shelf,
                                            ],
                                          ),
                                          border: const Border(
                                            bottom: BorderSide(color: Colors.white10),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            if (width >= 214) ...[
                                              Image.asset(
                                                'assets/images/knowledge_${kind.name}.png',
                                                width: compact ? 36 : 48,
                                              ),
                                              SizedBox(width: compact ? 7 : 14),
                                            ],
                                            Expanded(
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    kind.displayName,
                                                    style: TextStyle(
                                                      fontSize: compact ? 14 : 16,
                                                      fontWeight: FontWeight.bold,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 3),
                                                  Text(
                                                    width < 255
                                                        ? kind.extension.toUpperCase()
                                                        : [
                                                            'PDF · 分章阅读',
                                                            'HTML · 互动浏览',
                                                            'ZIP · 供 AI 调用',
                                                          ][kind.index],
                                                    maxLines: 1,
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                      color: _recordInk,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            OutlinedButton(
                                              key: ValueKey('creator-generate-${kind.name}'),
                                              style: OutlinedButton.styleFrom(
                                                minimumSize: Size(compact ? 58 : 70, 32),
                                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                                backgroundColor: widget.prerequisite == null
                                                    ? const Color(0xff242f31) : Colors.transparent,
                                                disabledForegroundColor: Colors.white38,
                                                foregroundColor: _mint,
                                                side: BorderSide(color: widget.prerequisite == null ? const Color(0xff3b625e) : Colors.white12),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                              ),
                                              onPressed: widget.prerequisite != null ? null : () {
                                                final scope = selection;
                                                if (scope.sources.isEmpty && widget.experts.isNotEmpty) {
                                                  _pick();
                                                } else {
                                                  widget.onCreate(kind, scope, null);
                                                }
                                              },
                                              child: const Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(Icons.add, size: 16),
                                                  SizedBox(width: 3),
                                                  Text(
                                                    '生成',
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      fontWeight: FontWeight.bold,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Builder(
                                        builder: (_) {
                                          final files = rows.where((e) => e.kind == kind).toList();
                                          return Column(
                                            children: [
                                              if (!low)
                                                SizedBox(
                                                  height: line * lines,
                                                  child: files.isEmpty
                                                      ? Center(
                                                          child: Text(
                                                            snapshot.hasError
                                                                ? '记录读取失败'
                                                                : snapshot.hasData
                                                                    ? '还没有生成记录'
                                                                    : '正在读取…',
                                                            style: const TextStyle(
                                                              fontSize: 12,
                                                              color: _recordInk,
                                                            ),
                                                          ),
                                                        )
                                                      : Column(
                                                          children: [
                                                            for (final e in files.take(2))
                                                              SizedBox(
                                                                height: line,
                                                                child: _AssetRow(e, _open),
                                                              ),
                                                          ],
                                                        ),
                                                ),
                                              if (files.length > 2 || low && files.isNotEmpty)
                                                InkWell(
                                                  onTap: () => _history(kind, rows),
                                                  child: Container(
                                                    height: footer,
                                                    decoration: const BoxDecoration(
                                                      border: Border(
                                                        top: BorderSide(color: Colors.white10),
                                                      ),
                                                    ),
                                                    child: Row(
                                                      mainAxisAlignment: MainAxisAlignment.center,
                                                      children: [
                                                        Text(
                                                          '查看全部 ${files.length} 条记录',
                                                          style: const TextStyle(
                                                            fontSize: 12,
                                                            color: _recordInk,
                                                          ),
                                                        ),
                                                        const SizedBox(width: 6),
                                                        const Icon(
                                                          Icons.chevron_right,
                                                          size: 15,
                                                          color: _recordInk,
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          );
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        );
                        return width == 190
                            ? SingleChildScrollView(scrollDirection: Axis.horizontal, child: cards)
                            : cards;
                      },
                    ),
                ],
              ),
            ),
          );
        },
      );
}

class _AssetRow extends StatelessWidget {
  const _AssetRow(this.entry, this.open, {this.large = false});
  final _AssetEntry entry;
  final void Function(_AssetEntry, bool) open;
  final bool large;
  @override
  Widget build(BuildContext context) {
    final e = entry;
    final meta = [
      if (e.pending) e.data['status'] == 'failed' ? '生成中断' : '已暂停',
      if (large) e.kind.extension.toUpperCase(),
      if (large && e.source.isNotEmpty) e.source,
      _recordDate(e.time),
    ].join(' · ');
    return Material(
      color: e.running ? RoundtablePalette.soft : Colors.transparent,
      child: InkWell(
        onTap: () => open(e, false),
        child: Padding(
          padding: EdgeInsets.only(left: large ? 0 : 14, right: large ? 0 : 9),
          child: Row(
            children: [
              if (large) ...[
                Container(
                  width: 36,
                  height: 44,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        const [
                          Color(0xff387e7a),
                          Color(0xff3e658d),
                          Color(0xff735898),
                        ][e.kind.index],
                        _shelf,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Image.asset('assets/images/knowledge_${e.kind.name}.png'),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Tooltip(
                  message: e.running
                      ? '查看进度'
                      : e.pending
                          ? '继续生成'
                          : '预览「${e.title}」',
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        e.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        e.running ? '正在生成…' : meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: e.running ? _mint : _recordInk),
                      ),
                    ],
                  ),
                ),
              ),
              if (e.pending)
                OutlinedButton(
                  onPressed: () => open(e, false),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _mint,
                    minimumSize: const Size(72, 28),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    side: const BorderSide(color: Colors.white12),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.play_arrow, size: 14),
                      Text('继续生成', style: TextStyle(fontSize: 11.5)),
                    ],
                  ),
                )
              else if (e.running)
                const SizedBox.square(
                  dimension: 15,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                IconButton(
                  tooltip: '下载',
                  onPressed: () => open(e, true),
                  icon: const Icon(CupertinoIcons.arrow_down_to_line, size: 15, color: _recordInk),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AssetHistory extends StatefulWidget {
  const _AssetHistory(this.initial, this.rows, this.open);
  final CreatorAssetKind initial;
  final List<_AssetEntry> rows;
  final void Function(_AssetEntry, bool) open;
  @override
  State<_AssetHistory> createState() => _AssetHistoryState();
}

class _AssetHistoryState extends State<_AssetHistory> {
  late CreatorAssetKind? selected = widget.initial;
  String query = '';
  @override
  Widget build(BuildContext context) {
    final rows = widget.rows
        .where(
          (e) => (selected == null || selected == e.kind) && e.title.toLowerCase().contains(query),
        )
        .toList();
    return Column(
      children: [
        Row(
          children: [
            const Expanded(child: Text('生成记录', style: _headline)),
            IconButton(
              tooltip: '关闭',
              icon: const Icon(Icons.close, size: 19),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
        _gap,
        SizedBox(
          height: 42,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final k in [null, ...CreatorAssetKind.values])
                Padding(
                  padding: const EdgeInsets.only(right: 20),
                  child: InkWell(
                    onTap: () => setState(() => selected = k),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            width: 2,
                            color: k == selected ? _mint : Colors.transparent,
                          ),
                        ),
                      ),
                      child: Text(
                        '${k?.displayName ?? "全部"}  ${widget.rows.where((e) => k == null || k == e.kind).length}',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          color: k == selected ? _mint : _recordInk,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const Divider(height: 1, color: Colors.white10),
        _gap,
        TextField(
          onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
          style: _caption,
          decoration: const InputDecoration(
            isDense: true,
            hintText: '搜索资产名称',
            prefixIcon: Icon(Icons.search, size: 17),
          ),
        ),
        _gap,
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('没有匹配的记录', style: _caption))
              : ListView.separated(
                  key: ValueKey((selected, query)),
                  itemCount: rows.length,
                  separatorBuilder: (_, __) => const Divider(height: 1, color: Colors.white10),
                  itemBuilder: (_, i) => SizedBox(
                    height: 71,
                    child: _AssetRow(rows[i], (e, download) {
                      if (e.pending || e.running) {
                        Navigator.pop(context, e);
                      } else {
                        widget.open(e, download);
                      }
                    }, large: true),
                  ),
                ),
        ),
      ],
    );
  }
}
