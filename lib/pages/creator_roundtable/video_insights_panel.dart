part of 'creator_roundtable_page.dart';

String _countText(int? count) => count == null
    ? '—'
    : count >= 10000
        ? '${(count / 10000).toStringAsFixed(1)} 万'
        : '$count';
String _shortStamp(int ms) => DateTime.fromMillisecondsSinceEpoch(ms).toString().substring(5, 16);

class _VideoStats extends StatelessWidget {
  const _VideoStats(this.info, this.open, this.refresh);
  final VideoInfo info;
  final VoidCallback open, refresh;
  @override
  Widget build(BuildContext context) {
    final busy = info.loading.contains('stats');
    final stamp = info.updated;
    return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: LayoutBuilder(builder: (_, box) {
          final wide = box.maxWidth >= 580;
          return Row(children: [
            Expanded(
                child: FittedBox(
                    alignment: Alignment.centerLeft,
                    fit: BoxFit.scaleDown,
                    child: Row(children: [
                      for (final (i, name) in ['点赞', '收藏', '评论', '分享'].indexed)
                        Padding(
                            padding: EdgeInsets.only(right: wide ? 19 : 14),
                            child: Tooltip(
                                message: '$name · ${info.stats[VideoInfo.keys[i]] ?? "未获取"}',
                                child: InkWell(
                                    onTap: i == 2 ? open : null,
                                    child: Row(children: [
                                      Icon(
                                          [
                                            CupertinoIcons.heart,
                                            CupertinoIcons.star,
                                            CupertinoIcons.chat_bubble,
                                            CupertinoIcons.arrowshape_turn_up_right
                                          ][i],
                                          size: 16,
                                          color: _recordInk),
                                      const SizedBox(width: 5),
                                      if (wide) Text('$name ', style: _analysisMuted),
                                      Text(_countText(info.stats[VideoInfo.keys[i]]),
                                          style: const TextStyle(
                                              fontSize: 14, fontWeight: FontWeight.w600))
                                    ]))))
                    ]))),
            if (busy)
              const CupertinoActivityIndicator(radius: 7)
            else
              Tooltip(
                  message: info.errors['stats'] ??
                      (stamp == null ? '获取互动数据' : '更新于 ${_shortStamp(stamp)}，点击刷新'),
                  child: TextButton(
                      style: _analysisLink,
                      onPressed: refresh,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(
                            info.errors['stats'] != null
                                ? '重试'
                                : stamp == null
                                    ? '获取数据'
                                    : '更新于 ${wide ? _shortStamp(stamp) : _shortStamp(stamp).substring(6)}',
                            style: _caption),
                        const SizedBox(width: 4),
                        const Icon(Icons.refresh, size: 14)
                      ])))
          ]);
        }));
  }
}

class _InsightPanel extends StatefulWidget {
  const _InsightPanel(
      {super.key,
      required this.task,
      required this.analysis,
      required this.analyze,
      required this.playback,
      required this.comments,
      required this.loadComments,
      required this.notice});
  final VideoTask task;
  final VideoAnalysis analysis;
  final VideoAnalyzer? analyze;
  final NativePlaybackController playback;
  final bool comments;
  final Future<void> Function({bool more}) loadComments;
  final ValueChanged<String> notice;
  @override
  State<_InsightPanel> createState() => _InsightPanelState();
}

class _InsightPanelState extends State<_InsightPanel> {
  int part = -1;
  String? filter;
  VideoTask get t => widget.task;
  VideoInfo get info => t.info;
  List<VideoJson> get rows => (info.breakdown?['parts'] as List?)?.cast<VideoJson>() ?? [];
  static const ink = TextStyle(fontSize: 14.5, height: 1.76, color: Color(0xffd8d9df));
  static const heading = TextStyle(fontSize: 16, fontWeight: FontWeight.w600);
  final scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    widget.playback.addListener(_position);
  }

  @override
  void dispose() {
    widget.playback.removeListener(_position);
    scroll.dispose();
    super.dispose();
  }

  void _position() {
    if (part < 0 || !mounted) return;
    final p = rows.lastIndexWhere((e) => e['start_ms'] <= widget.playback.value.inMilliseconds);
    if (p >= 0 && p != part) setState(() => part = p);
  }

  Future<void> _play(int i) async {
    setState(() => part = i);
    if (scroll.hasClients) scroll.jumpTo(0);
    if (i < 0) {
      widget.playback.clearRange();
      return;
    }
    if (!t.hasVideo) {
      widget.notice('原视频文件缺失，请重新获取。');
      return;
    }
    final start = rows[i]['start_ms'] as int;
    try {
      await widget.playback
          .seekAndPlay(Duration(milliseconds: start), stopAt: Duration(milliseconds: _end(i)));
    } catch (_) {
      if (mounted) widget.notice('无法播放，请检查原视频。');
    }
  }

  int _end(int i) => i + 1 < rows.length ? rows[i + 1]['start_ms'] : info.breakdown!['duration'];

  Widget _note(String title, String text) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
          border: Border.all(color: const Color(0xff34504a)),
          borderRadius: BorderRadius.circular(11),
          gradient: const LinearGradient(colors: [Color(0xff223b36), Color(0xff222f30)])),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.lightbulb_outline, color: _mint, size: 17),
          const SizedBox(width: 7),
          Expanded(
              child: Text(title,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _mint)))
        ]),
        const SizedBox(height: 6),
        SelectableText(text, style: ink)
      ]));
  static const _bodyStyle = TextStyle(
    fontSize: 14.5,
    height: 1.7,
    fontWeight: FontWeight.w400,
    letterSpacing: .14,
    color: Color(0xffc4c7cf),
  );

  Widget _headline(String title) => LayoutBuilder(builder: (context, box) {
        const style = TextStyle(
            fontSize: 22,
            height: 1.42,
            letterSpacing: .2,
            fontWeight: FontWeight.w700,
            color: Color(0xfff6f7fa));
        // Balance short last lines without adding newlines to selectable text.
        final scaler = MediaQuery.textScalerOf(context);
        final painter = TextPainter(
          text: TextSpan(text: title, style: DefaultTextStyle.of(context).style.merge(style)),
          textDirection: Directionality.of(context),
          textScaler: scaler,
          locale: Localizations.maybeLocaleOf(context),
        )..layout(maxWidth: box.maxWidth);
        final lines = painter.computeLineMetrics();
        var width = box.maxWidth;
        if (lines.length > 1 && lines.last.width < width * .6 && !title.contains('\n')) {
          final average = lines.fold<double>(0, (sum, line) => sum + line.width) / lines.length;
          var candidate = math.min(width, average + scaler.scale(style.fontSize!));
          // Prefer a clause boundary near the middle over cutting a Chinese word.
          if (lines.length == 2) {
            var distance = average * .32;
            for (final mark in RegExp(r'[，。！？、：；,!?]').allMatches(title)) {
              final boxes = painter.getBoxesForSelection(
                  TextSelection(baseOffset: mark.start, extentOffset: mark.end));
              if (boxes.isEmpty || boxes.last.top >= lines.first.height) continue;
              final end = boxes.last.right;
              if ((end - average).abs() < distance) {
                distance = (end - average).abs();
                // SelectableText reserves extra width for its caret.
                candidate = math.min(width, end + scaler.scale(style.fontSize!) * .5);
              }
            }
          }
          painter.layout(maxWidth: candidate);
          if (painter.computeLineMetrics().length == lines.length) width = candidate;
        }
        painter.dispose();
        return Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(width: width, child: SelectableText(title, style: style)));
      });

  Widget _point(int i, String label, String body) => Padding(
        padding: EdgeInsets.only(bottom: part < 0 ? 16 : 21),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text((i + 1).toString().padLeft(2, '0'),
              style: const TextStyle(
                  fontSize: 16,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                  color: _mint)),
          const SizedBox(width: 10),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            LayoutBuilder(
                builder: (_, box) => Row(children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: math.max(0, box.maxWidth - 14)),
                        child: Text(label,
                            style: const TextStyle(
                                fontSize: 17.5,
                                height: 1.38,
                                fontWeight: FontWeight.w700,
                                letterSpacing: .4,
                                color: Color(0xfff6f7fa))),
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                          child: Divider(height: 1, thickness: 1, color: Color(0xff3b3d44))),
                    ])),
            const SizedBox(height: 7),
            SelectableText(body, style: _bodyStyle),
          ])),
        ]),
      );

  Widget _takeaway(String text) => Container(
        padding: const EdgeInsets.all(15),
        decoration:
            BoxDecoration(color: const Color(0xff233330), borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.lightbulb_outline, color: _mint, size: 18),
            SizedBox(width: 8),
            Text('可以学什么',
                style: TextStyle(
                    fontSize: 16, height: 1.38, fontWeight: FontWeight.w600, color: _mint))
          ]),
          const SizedBox(height: 5),
          SelectableText(text, style: _bodyStyle.copyWith(color: const Color(0xffd5e4e0))),
        ]),
      );

  Widget _thumb(int i) {
    final active = part == i;
    final ms = i < 0 ? null : rows[i]['start_ms'] as int;
    final file = t.video;
    return Expanded(
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: InkWell(
                onTap: () => _play(i),
                child: Column(children: [
                  AspectRatio(
                      aspectRatio: 1.42,
                      child: Container(
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                              color: const Color(0xff2e3036),
                              borderRadius: BorderRadius.circular(7)),
                          foregroundDecoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(7),
                              border: Border.all(
                                  color: active ? _mint : Colors.transparent, width: 1.6)),
                          child: ms == null
                              ? Icon(Icons.grid_view_rounded,
                                  size: 19, color: active ? _mint : _recordInk)
                              : Stack(fit: StackFit.expand, children: [
                                  if (file != null)
                                    FutureBuilder<VideoCover?>(
                                        future: widget.analysis.covers.at(file, ms),
                                        builder: (_, s) => s.data == null
                                            ? const Icon(Icons.movie_outlined, size: 14)
                                            : Image.memory(s.data!.jpeg, fit: BoxFit.cover)),
                                  Align(
                                      alignment: Alignment.bottomRight,
                                      child: Container(
                                          color: Colors.black54,
                                          padding: const EdgeInsets.symmetric(horizontal: 3),
                                          child: Text(creatorShortTimecode(ms),
                                              style: const TextStyle(
                                                  color: Colors.white, fontSize: 10))))
                                ]))),
                  const SizedBox(height: 5),
                  Text(i == -1 ? '全片' : rows[i]['label'],
                      style: TextStyle(color: active ? _mint : _recordInk, fontSize: 13),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis)
                ]))));
  }

  Widget _empty(String message, {String? action, VoidCallback? tap, bool textOnly = false}) =>
      Center(
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(children: [
                if (action == null)
                  const CupertinoActivityIndicator(color: _mint)
                else
                  const Icon(Icons.info_outline, size: 26, color: _recordInk),
                const SizedBox(height: 12),
                Text(message, style: ink, textAlign: TextAlign.center),
                if (action != null) ...[
                  const SizedBox(height: 14),
                  OutlinedButton(onPressed: tap, child: Text(action))
                ],
                if (textOnly)
                  TextButton(
                      onPressed: () =>
                          widget.analysis.analyzeVideo(t, widget.analyze!, textOnly: true),
                      child: const Text('只用逐字稿拆解'))
              ])));

  Widget _analysis() {
    final report = info.breakdown;
    final analyze = widget.analyze;
    if (info.loading.contains('analysis')) return _empty('正在提取关键帧并分析内容结构…\n可切换视频，完成后自动保存。');
    if (report == null) {
      final error = info.errors['analysis'];
      return _empty(error ?? '用原片关键帧和逐字稿分析创作方法',
          action: error == null ? '开始拆解' : '重新拆解',
          tap: analyze == null ? null : () => widget.analysis.analyzeVideo(t, analyze),
          textOnly: error != null && t.cues.isNotEmpty && analyze != null);
    }
    final one = part < 0 ? null : rows[part];
    final visual = report['visual'] == true;
    final points = one == null
        ? (report['overview'] as List).cast<VideoJson>()
        : <VideoJson>[
            {
              'title': visual ? (t.cues.isEmpty ? '画面与文字' : '画面与口播') : '口播与文案',
              'text': one['observation']
            },
            {'title': '为什么可能有效', 'text': one['why']}
          ];
    final title = (one ?? report)['title'] as String;
    final lesson = (one ?? report)['lesson'] as String;
    final code = one == null
        ? '全片'
        : '${creatorShortTimecode(one['start_ms'])} – ${creatorShortTimecode(_end(part))}';
    return Column(children: [
      Expanded(
          child: ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(20, 15, 20, 24),
              children: [
            if (info.errors['analysis'] case final message?)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text('重新拆解失败，保留上次结果。$message', style: _caption),
              ),
            const Row(children: [
              Text('分段拆解', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              SizedBox(width: 12),
              Flexible(
                  child: Text('点击画面定位原片', style: TextStyle(fontSize: 12, color: Color(0xffa3a7b2))))
            ]),
            const SizedBox(height: 14),
            Row(children: [for (int i = -1; i < rows.length; i++) _thumb(i)]),
            const Divider(height: 32, color: Colors.white12),
            if (one != null) ...[
              Row(children: [
                Expanded(
                    child:
                        Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(one['label'],
                      style:
                          const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _mint)),
                  Text(code, style: const TextStyle(fontSize: 13, color: _recordInk)),
                ])),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 30),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        foregroundColor: _mint,
                        side: const BorderSide(color: Color(0xff48675f))),
                    onPressed: () => _play(part),
                    icon: const Icon(Icons.play_circle_outline, size: 16),
                    label: const Text('播放这段', style: TextStyle(fontSize: 13)))
              ]),
              const SizedBox(height: 10),
            ],
            _headline(title),
            SizedBox(height: one == null ? 18 : 21),
            for (final (i, p) in points.indexed) _point(i, p['title'], p['text']),
            _takeaway(lesson)
          ])),
      const Divider(height: 1, color: Colors.white10),
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(children: [
            Expanded(child: Text(visual ? 'AI 分析 · 无留存数据' : '仅分析文字 · 无留存数据', style: _caption)),
            if (analyze != null)
              IconButton(
                  tooltip: '重新拆解',
                  onPressed: () {
                    widget.playback.clearRange();
                    setState(() => part = -1);
                    widget.analysis.analyzeVideo(t, analyze);
                  },
                  icon: const Icon(Icons.refresh, size: 16)),
            TextButton.icon(
                style: _analysisLink,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(
                      text: [
                    t.label,
                    code,
                    title,
                    for (final p in points) '${p['title']}\n${p['text']}',
                    '可以学什么\n$lesson'
                  ].join('\n\n')));
                  if (mounted) widget.notice('已复制要点');
                },
                icon: const Icon(Icons.copy_outlined, size: 14),
                label: const Text('复制要点'))
          ]))
    ]);
  }

  Widget _comments() {
    final list = info.comments, analysis = info.insight, ai = widget.analyze;
    final loading = info.loading.contains('comments') || info.loading.contains('stats');
    final error = info.errors['comments'];
    if (loading && list.isEmpty) return _empty('正在读取评论…');
    if (list.isEmpty) {
      return _empty(error ?? (info.stats['comments'] == 0 ? '暂时没有评论' : '暂未获取到可展示的评论正文。'),
          action: info.next == null ? '重新读取' : '加载更多',
          tap: () => widget.loadComments(more: info.next != null));
    }
    final labels = (analysis?['labels'] as List?)?.cast<String>();
    final categories = <String, int>{};
    for (final tag in labels ?? <String>[]) {
      categories[tag] = (categories[tag] ?? 0) + 1;
    }
    final active = categories.containsKey(filter) ? filter : null;
    final indexes = [
      for (int i = 0; i < list.length; i++)
        if (active == null || labels?[i] == active) i
    ];
    Widget chip(String? label, int n) => TextButton(
        style: TextButton.styleFrom(
            backgroundColor: active == label ? const Color(0xff28423e) : const Color(0xff2c2d32),
            foregroundColor: active == label ? _mint : _recordInk,
            minimumSize: const Size(0, 32),
            shape: const StadiumBorder()),
        onPressed: () => setState(() => filter = label),
        child: Text('${label ?? "全部"} $n', style: const TextStyle(fontSize: 13)));
    return Column(children: [
      Expanded(
          child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              itemCount: indexes.length + 2,
              itemBuilder: (_, index) {
                if (index == 0) {
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const SizedBox(height: 12),
                    Row(children: [
                      const Expanded(child: Text('大家在聊什么', style: heading)),
                      Text('已读 ${list.length} 条', style: _caption),
                      IconButton(
                          tooltip: '重新读取首批评论',
                          onPressed: loading ? null : () => widget.loadComments(),
                          icon: const Icon(Icons.refresh, size: 16))
                    ]),
                    const SizedBox(height: 12),
                    if (error != null) Text(error, style: _caption),
                    if (analysis != null) ...[
                      _note('评论洞察 · AI 归纳前 ${math.min(100, list.length)} 条', analysis['summary']),
                      const SizedBox(height: 14),
                      Wrap(spacing: 7, runSpacing: 6, children: [
                        chip(null, list.length),
                        for (final tag in categories.entries) chip(tag.key, tag.value)
                      ])
                    ] else if (info.loading.contains('summary'))
                      const Text('正在归纳话题…', style: _caption)
                    else if (ai != null) ...[
                      if (info.errors['summary'] case final msg?) Text(msg, style: _caption),
                      Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                              onPressed: () => widget.analysis.summarize(t, ai),
                              child: const Text('归纳评论话题')))
                    ]
                  ]);
                }
                if (index > indexes.length) {
                  return info.next == null
                      ? const SizedBox(height: 20)
                      : TextButton(
                          onPressed: loading
                              ? null
                              : () {
                                  setState(() => filter = null);
                                  widget.loadComments(more: true);
                                },
                          child: Text(loading ? '读取中…' : '加载更多评论'));
                }
                final i = indexes[index - 1], c = list[i];
                return Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(
                            child: Text('评论 ${i + 1}${labels == null ? "" : "  ·  ${labels[i]}"}',
                                style: _caption)),
                        const Icon(CupertinoIcons.heart, color: _recordInk, size: 14),
                        Text(' ${_countText(c['likes'])}', style: _caption)
                      ]),
                      const SizedBox(height: 5),
                      SelectableText(c['text'], style: ink),
                      const SizedBox(height: 13),
                      const Divider(height: 1, color: Colors.white10)
                    ]));
              })),
      const Divider(height: 1, color: Colors.white12),
      const Padding(
          padding: EdgeInsets.all(13), child: Text('仅根据已获取的评论归纳，不代表全部观众。', style: _caption))
    ]);
  }

  @override
  Widget build(BuildContext context) => widget.comments ? _comments() : _analysis();
}
