import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../local_workspace/services/local_workspace_store.dart';
import 'creator_roundtable_controls.dart';
import 'asset_scope_picker.dart';
import 'services/creator_subtitles.dart';
import 'services/knowledge_scope.dart';

part 'knowledge_sky.dart';

const _mint = Color(0xff83f5da), _gold = Color(0xffffcc80), _muted = Color(0xffacbdc8);
const _shadow = [
  Shadow(blurRadius: 6, color: Colors.black),
  Shadow(blurRadius: 3, color: Colors.black)
];

class KnowledgeSpace extends StatefulWidget {
  const KnowledgeSpace(
      {super.key,
      this.personal = false,
      this.availability,
      this.onTopicChanged,
      required this.experts,
      required this.onOpenWork,
      required this.onNetwork,
      required this.workbench,
      required this.empty});
  final bool personal;
  final Widget? availability;
  final VoidCallback? onTopicChanged;
  static AssetRange? currentRange(BuildContext context) =>
      context.findAncestorStateOfType<_KnowledgeSpaceState>()?._custom;

  static void setRange(BuildContext context, AssetRange range) {
    final state = context.findAncestorStateOfType<_KnowledgeSpaceState>();
    if (state != null) state._changeRange(range);
  }

  final List<LocalRow> experts;
  final void Function(String, LocalRow) onOpenWork;
  final VoidCallback onNetwork;
  final Widget Function(List<LocalRow> Function() sources, String label, bool limited) workbench;
  final Widget empty;
  @override
  State<KnowledgeSpace> createState() => _KnowledgeSpaceState();
}

class _KnowledgeSpaceState extends State<KnowledgeSpace> with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this, duration: const Duration(seconds: 30));
  final _view = TransformationController();
  late List<KnowledgeMethod> _all;
  String? _creator, _topic;
  KnowledgeMethod? _active;
  bool _single = false, _paused = false, _wide = false, _reduced = false;
  int _page = 0;
  bool _multi = false;
  AssetRange? _custom;
  void _changeRange(AssetRange value, {bool multi = false}) {
    setState(() {
      _multi = multi;
      _custom = value;
      _single = false;
      _active = null;
      _topic = null;
      _creator = null;
      _page = 0;
      _view.value = Matrix4.identity();
    });
  }

  String? _hover;
  List<KnowledgeMethod> get _visible =>
      _creator == null ? _all : _all.where((m) => m.creator == _creator).toList();
  List<LocalRow> get _people =>
      widget.experts.where((e) => _all.any((m) => m.creator == e['id'])).toList();

  @override
  void initState() {
    super.initState();
    _all = widget.experts.expand(readKnowledge).toList();
  }

  @override
  void didUpdateWidget(KnowledgeSpace old) {
    super.didUpdateWidget(old);
    if (!identical(old.experts, widget.experts)) {
      _custom = null;
      _multi = false;
      _all = widget.experts.expand(readKnowledge).toList();
      if (!_all.any((m) => m.creator == _creator)) _creator = null;
      final prior = _active;
      if (prior != null) {
        _active = _visible
            .where((m) =>
                m.creator == prior.creator && m.index == prior.index && m.title == prior.title)
            .firstOrNull;
        if (_active != null) _topic = _active!.topic;
        if (_active == null) {
          _topic = null;
          _single = false;
        }
      }
      _page = 0;
      _animate();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    _animate();
  }

  void _animate() {
    if (_paused || _reduced || _all.isEmpty || Platform.environment.containsKey('FLUTTER_TEST')) {
      _clock.stop();
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _view.dispose();
    super.dispose();
  }

  void _select(KnowledgeMethod? method) {
    setState(() {
      _hover = null;
      _custom = null;
      _multi = false;
      _single = false;
      if (_topic != method?.topic) _view.value = Matrix4.identity();
      _topic = method?.topic;
      _active = method;
    });
  }

  void _filter(String? creator) {
    _creator = creator;
    _page = 0;
    _view.value = Matrix4.identity();
    _select(null);
  }

  void _zoom(double factor, Size size) {
    final current = _view.value.getMaxScaleOnAxis();
    final next = (current * factor).clamp(1.0, 3.0);
    final center = size.center(Offset.zero);
    final origin = center - _view.toScene(center) * next;
    _view.value = Matrix4.identity()
      ..setEntry(0, 3, origin.dx.clamp(size.width * (1 - next), 0.0))
      ..setEntry(1, 3, origin.dy.clamp(size.height * (1 - next), 0.0))
      ..setEntry(0, 0, next)
      ..setEntry(1, 1, next);
  }

  Future<void> _changeTopic(KnowledgeMethod method) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _EditTopic(method, _all.map((m) => m.topic).toSet()),
    );
    if (!mounted || result == null || result == method.topic) return;
    try {
      await saveLocalTopic(method, result);
      if (mounted) widget.onTopicChanged?.call();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('主题未保存，请重试')));
      }
    }
  }

  Future<void> _browse({bool groups = false, bool inTopic = false}) async {
    final rows = inTopic ? _visible.where((m) => m.topic == _topic).toList() : _visible;
    final selected = await showDialog<KnowledgeMethod>(
        context: context,
        builder: (_) => _KnowledgePicker(
            rows: rows,
            groups: groups,
            title: groups
                ? '全部主题'
                : inTopic
                    ? '$_topic · ${rows.length} 条方法'
                    : '搜索主题或方法'));
    if (mounted && selected != null) _select(selected);
  }

  Widget _button(IconData icon, String tip, VoidCallback? action,
      {String? label, bool bare = false}) {
    return Tooltip(
        message: tip,
        child: TextButton(
            style: TextButton.styleFrom(
                minimumSize: const Size(34, 34),
                padding: EdgeInsets.symmetric(horizontal: label == null ? 6 : 11),
                foregroundColor: const Color(0xffdee8ee),
                backgroundColor: bare ? Colors.transparent : const Color(0xe6131921),
                side: bare ? BorderSide.none : const BorderSide(color: Colors.white24),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap),
            onPressed: action,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 17),
              if (label != null) ...[
                const SizedBox(width: 8),
                Text(label, style: const TextStyle(fontSize: 12))
              ]
            ])));
  }

  @override
  Widget build(BuildContext context) {
    final visible = [
      for (final m in _visible)
        if (!m.provisional) m,
      for (final m in _visible)
        if (m.provisional) m,
    ];
    final topics = <String, List<KnowledgeMethod>>{};
    for (final m in visible) {
      (topics[m.topic] ??= []).add(m);
    }
    final range = topics[_topic] ?? visible;
    final person = _creator == null ? null : visible.firstOrNull?.name;
    final label = _single
        ? '仅此方法 · ${_active!.title}'
        : '${_topic ?? person ?? (widget.experts.length == 1 ? widget.experts.first['name'] : '全部知识')} · ${range.length} 条方法';
    List<LocalRow> sources() => _topic != null
        ? knowledgeSources(_single ? [_active!] : range, label)
        : _creator == null
            ? widget.experts
            : widget.experts.where((e) => e['id'] == _creator).toList();
    return ColoredBox(
        color: const Color(0xff070b11),
        child: Column(children: [
          Expanded(
              child: _all.isEmpty
                  ? widget.empty
                  : LayoutBuilder(builder: (context, c) {
                      final size = c.biggest;
                      final slim = size.width < 1060;
                      final tiny = size.width < 780;
                      final margin = slim
                          ? 16.0
                          : widget.personal
                              ? 28.0
                              : 40.0;
                      final authors = range.map((e) => e.creator).toSet();
                      final people = _people.where((e) => authors.contains(e['id'])).toList();
                      final methods = range.map((m) => m.topic).toSet();
                      final auto = range.any((m) => m.inferred);
                      final map =
                          _topic == null ? _overview(size, people, topics) : _branches(size, range);
                      final actions = Row(mainAxisSize: MainAxisSize.min, children: [
                        _button(Icons.search, '搜索主题或方法', _browse, label: slim ? null : '搜索主题或方法'),
                        const SizedBox(width: 8),
                        if (widget.experts.length > 1) ...[
                          PopupMenuButton<String>(
                              tooltip: '筛选博主',
                              onSelected: (v) => _filter(v.isEmpty ? null : v),
                              itemBuilder: (_) => [
                                    const PopupMenuItem(value: '', child: Text('全部博主')),
                                    for (final e in _people)
                                      PopupMenuItem(
                                          value: e['id'] as String, child: Text('${e['name']}'))
                                  ],
                              child: Container(
                                  height: 34,
                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                  decoration: BoxDecoration(
                                      color: const Color(0xe6131921),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: Colors.white24)),
                                  child: Row(children: [
                                    ConstrainedBox(
                                        constraints: BoxConstraints(maxWidth: tiny ? 56 : 112),
                                        child: Text(person ?? '全部博主',
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 12))),
                                    const Icon(Icons.expand_more, size: 17)
                                  ]))),
                          const SizedBox(width: 8)
                        ],
                        if (widget.personal && _topic == null) ...[
                          _button(_multi ? Icons.done : Icons.checklist, _multi ? '完成多选' : '多选主题',
                              () => setState(() => _multi = !_multi),
                              label: tiny
                                  ? null
                                  : _multi
                                      ? '完成多选'
                                      : '多选主题'),
                          const SizedBox(width: 8),
                        ],
                        _button(Icons.filter_list, '全部主题', () => _browse(groups: true),
                            label: tiny ? null : '主题'),
                      ]);
                      return Stack(clipBehavior: Clip.hardEdge, children: [
                        Positioned.fill(
                            child: InteractiveViewer(
                                transformationController: _view,
                                maxScale: 3,
                                scaleFactor: 350,
                                child: AnimatedSwitcher(
                                    duration: Duration(milliseconds: _reduced ? 0 : 470),
                                    switchInCurve: Curves.easeOutCubic,
                                    transitionBuilder: (child, a) => FadeTransition(
                                        opacity: a,
                                        child: ScaleTransition(
                                            scale: Tween(begin: .87, end: 1.0).animate(a),
                                            child: child)),
                                    child: Stack(
                                        key: ValueKey((_creator, _topic, _page)),
                                        fit: StackFit.expand,
                                        children: [
                                          RepaintBoundary(
                                              child: Image.asset('assets/images/knowledge_sky.webp',
                                                  fit: BoxFit.fill)),
                                          if (_topic == null)
                                            AnimatedBuilder(
                                              animation: _clock,
                                              child: RepaintBoundary(
                                                  child: Image.asset(
                                                      'assets/images/knowledge_disc.webp',
                                                      fit: BoxFit.contain)),
                                              builder: (_, disc) => Transform.rotate(
                                                  angle:
                                                      .012 * math.sin(_clock.value * 4 * math.pi),
                                                  child: disc),
                                            ),
                                          RepaintBoundary(
                                              child: CustomPaint(painter: _StarField(map, _hover))),
                                          IgnorePointer(
                                              child: RepaintBoundary(
                                                  child: CustomPaint(
                                                      painter: _LightFlow(map, _clock, _hover)))),
                                          ...map.widgets,
                                        ])))),
                        Positioned(
                            left: margin,
                            right: margin,
                            top: size.height < 400 ? 6 : 18,
                            child: Row(children: [
                              if (_topic != null) ...[
                                _button(Icons.arrow_back, '返回全景', () => _select(null),
                                    label: tiny ? null : '全景'),
                                const SizedBox(width: 12)
                              ],
                              ConstrainedBox(
                                  constraints: BoxConstraints(maxWidth: size.width * .20),
                                  child: Text(_topic ?? '知识图谱',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: slim ? 17 : 20,
                                          shadows: _shadow))),
                              if (widget.availability != null && _topic == null && _creator == null)
                                Expanded(child: Align(alignment: Alignment.centerLeft, child: widget.availability))
                              else if (!tiny) ...[
                                const SizedBox(width: 14),
                                Expanded(
                                    child: Text(
                                        _multi
                                            ? '点击主题添加或移除，工作台同步更新'
                                            : widget.personal
                                                ? '${range.length} 条方法${auto ? "  ·  部分主题自动归类" : ""}'
                                                : '${people.length} 位博主 ${_topic == null ? " ·  ${methods.length} 个主题 " : ""} ·  ${range.length} 条方法',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            color: _multi ? _mint : _muted,
                                            fontSize: 12,
                                            shadows: _shadow)))
                              ] else
                                const Spacer(),
                              actions,
                            ])),
                        if (_topic == null && !widget.personal)
                          Positioned(
                              left: margin,
                              bottom: 14,
                              child: Row(children: [
                                if (!tiny)
                                  const Text.rich(
                                      TextSpan(children: [
                                        TextSpan(text: '◯  ', style: TextStyle(color: _mint)),
                                        TextSpan(text: '博主    '),
                                        TextSpan(
                                            text: '●  ',
                                            style: TextStyle(color: Color(0xffafd3f6))),
                                        TextSpan(text: '主题    '),
                                        TextSpan(text: '◆  ', style: TextStyle(color: _gold)),
                                        TextSpan(text: '共同主题')
                                      ]),
                                      style: TextStyle(color: _muted, fontSize: 11)),
                                if (auto)
                                  Tooltip(
                                      message: '根据方法标题和步骤自动归类，可在方法详情调整。',
                                      child: Text('    ⓘ 部分主题自动归类',
                                          style: TextStyle(fontSize: 11, color: _muted))),
                              ])),
                        if (_topic == null && people.length > 4)
                          Positioned.fill(
                              child: Align(
                                  alignment: const Alignment(0, .95),
                                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                                    _button(
                                        Icons.chevron_left,
                                        '上一组',
                                        _page == 0
                                            ? null
                                            : () => setState(() {
                                                  _page--;
                                                  _view.value = Matrix4.identity();
                                                })),
                                    Text('  ${_page + 1} / ${(people.length / 4).ceil()}  '),
                                    _button(
                                        Icons.chevron_right,
                                        '下一组',
                                        (_page + 1) * 4 >= people.length
                                            ? null
                                            : () => setState(() {
                                                  _page++;
                                                  _view.value = Matrix4.identity();
                                                })),
                                  ]))),
                        Positioned(
                            bottom: 12,
                            left: _topic != null ? margin : null,
                            right: _topic == null ? margin : null,
                            child: Container(
                                decoration: BoxDecoration(
                                    color: const Color(0xdb111820),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: Colors.white24)),
                                child: Row(mainAxisSize: MainAxisSize.min, children: [
                                  if (!_reduced)
                                    _button(
                                        _paused ? Icons.play_arrow_outlined : Icons.pause_outlined,
                                        _paused ? '播放动效' : '暂停动效',
                                        () => setState(() {
                                              _paused = !_paused;
                                              _animate();
                                            }),
                                        bare: true),
                                  _button(Icons.remove, '缩小', () => _zoom(.8, size), bare: true),
                                  ValueListenableBuilder(
                                      valueListenable: _view,
                                      builder: (_, matrix, __) => InkWell(
                                          onTap: () => _view.value = Matrix4.identity(),
                                          child: Text(
                                              '${(matrix.getMaxScaleOnAxis() * 100).round()}%',
                                              style: const TextStyle(fontSize: 12)))),
                                  _button(Icons.add, '放大', () => _zoom(1.25, size), bare: true),
                                  _button(
                                      _wide ? Icons.fullscreen_exit : Icons.open_in_full,
                                      _wide ? '显示工作台' : '展开图谱',
                                      () => setState(() => _wide = !_wide),
                                      bare: true),
                                  _button(Icons.hub_outlined, '关系网络与散点', widget.onNetwork,
                                      bare: true),
                                ]))),
                        if (_active case final m?) ...[
                          Positioned(
                              bottom: 10,
                              left: size.width * .43,
                              child: _button(
                                  Icons.chevron_right, '查看全部方法', () => _browse(inTopic: true),
                                  label: '查看全部 ${range.length} 条方法', bare: true)),
                          Positioned(
                              right: slim ? 12 : 36,
                              top: size.height < 400 ? 46 : 73,
                              bottom: 16,
                              width: size.width * .30,
                              child: _detail(m, size.height < 470 || tiny)),
                        ],
                      ]);
                    })),
          if (!_wide)
            widget.workbench(_custom == null ? sources : () => _custom!.sources,
                _custom?.label ?? label, _custom != null || _topic != null || _creator != null),
        ]));
  }

  Widget _detail(KnowledgeMethod m, bool small) {
    return TweenAnimationBuilder<double>(
        key: ValueKey(m.topic),
        duration: Duration(milliseconds: _reduced ? 0 : 360),
        tween: Tween(begin: 0, end: 1),
        curve: Curves.easeOutCubic,
        builder: (_, t, child) => Opacity(
            opacity: t, child: Transform.translate(offset: Offset((1 - t) * 28, 0), child: child)),
        child: Container(
            padding: EdgeInsets.all(small ? 11 : 20),
            decoration: BoxDecoration(
                color: const Color(0xf311191f),
                borderRadius: BorderRadius.circular(17),
                border: Border.all(color: Colors.white24)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                roundtableCreatorAvatar(m.expert, 24),
                const SizedBox(width: 8),
                Expanded(
                    child: Text('${m.name} · ${m.manual ? '手动归类' : m.inferred ? '自动归类' : m.topic}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: _muted))),
                _button(Icons.close, '关闭详情', () => _select(null), bare: true)
              ]),
              Expanded(
                  child: ListView(
                      key: ValueKey(m),
                      primary: false,
                      padding: EdgeInsets.only(top: small ? 4 : 12),
                      children: [
                    Text(m.title,
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: small ? 15 : 18)),
                    if (widget.onTopicChanged != null)
                      Align(alignment: Alignment.centerLeft, child: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: _button(Icons.drive_file_move_outline, '调整方法主题',
                          () => _changeTopic(m), label: '调整主题'),
                      )),
                    for (final (i, step) in m.steps.indexed)
                      Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${i + 1}'.padLeft(2, '0'),
                                style: const TextStyle(color: _mint, fontSize: 12, height: 1.8)),
                            const SizedBox(width: 10),
                            Expanded(
                                child: Text(step,
                                    style: TextStyle(
                                        fontSize: small ? 12 : 14,
                                        height: 1.7,
                                        color: const Color(0xffdce5ea))))
                          ])),
                  ])),
              const Divider(height: 14, color: Colors.white12),
              if (!small)
                Text(m.sources.length <= 1 ? '来源作品' : '来源片段 · ${m.sources.length} 处，滚动查看',
                    style: const TextStyle(fontSize: 12, color: _muted)),
              if (m.sources.isEmpty)
                const Text('暂无来源作品')
              else
                SizedBox(
                    height: small || m.sources.length < 2 ? 36 : 72,
                    child: ListView(key: ValueKey(('sources', m)), primary: false, children: [
                      for (final source in m.sources)
                        Tooltip(
                            message: '${source['title'] ?? '查看作品'}\n${source['text'] ?? ''}',
                            child: InkWell(
                                onTap: () => widget.onOpenWork(m.creator, source),
                                child: SizedBox(
                                    height: 36,
                                    child: Row(children: [
                                      const Icon(Icons.play_circle_outline, size: 20),
                                      const SizedBox(width: 6),
                                      Expanded(
                                          child: Text('${source['title'] ?? '查看作品'}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(fontSize: 12))),
                                      const SizedBox(width: 6),
                                      Text(
                                          creatorShortTimecode(
                                              (source['start_ms'] as num?)?.toInt() ?? 0),
                                          style: const TextStyle(fontSize: 12, color: _mint))
                                    ])))),
                    ])),
              if (!small) const SizedBox(height: 10),
              FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: _single ? const Color(0xff233e3b) : _mint,
                      foregroundColor: _single ? _mint : const Color(0xff061916),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
                  onPressed: () => setState(() {
                        _single = !_single;
                        _wide = false;
                      }),
                  child: Text(_single ? '✓ 已选此方法 · 取消' : '+ 仅用这条方法生成',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
            ])));
  }

  Widget _pin(Offset p, String id, Color color, Widget child, VoidCallback tap, {String? hint}) {
    final hot = _hover == id;
    return Positioned(
        left: p.dx,
        top: p.dy,
        child: FractionalTranslation(
            translation: const Offset(-.5, -.5),
            child: MouseRegion(
                onEnter: (_) => setState(() => _hover = id),
                onExit: (_) {
                  if (_hover == id) setState(() => _hover = null);
                },
                child: Tooltip(
                    message: hint ?? '',
                    waitDuration: const Duration(milliseconds: 520),
                    child: TextButton(
                        onPressed: tap,
                        style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                            minimumSize: Size.zero,
                            backgroundColor: Colors.transparent,
                            side: BorderSide.none,
                            overlayColor: color.withValues(alpha: .25),
                            shape: const StadiumBorder(),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: const EdgeInsets.all(3)),
                        child: AnimatedScale(
                            duration: const Duration(milliseconds: 160),
                            scale: hot ? 1.06 : 1,
                            child: child))))));
  }

  void _avatar(_MapScene scene, Offset p, LocalRow e, Color color, int n, {bool selected = false}) {
    final id = e['id'] as String;
    final d = scene.compact ? 38.0 : 48.0;
    final light = selected ? _gold : color;
    scene.stars.add((p, light, n));
    scene.widgets.add(_pin(
        p,
        id,
        light,
        Stack(clipBehavior: Clip.none, children: [
          Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: light),
                  color: const Color(0xff0b1018),
                  boxShadow: [
                    BoxShadow(
                        color: light.withValues(alpha: _hover == id ? 0.6 : .3), blurRadius: 16)
                  ]),
              child: roundtableCreatorAvatar(e, d)),
          Positioned(
              top: d + 10,
              left: d / 2 + 4 - 68,
              width: 136,
              child: Text('${e['name']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: scene.compact ? 13 : 15,
                      fontWeight: FontWeight.bold,
                      shadows: _shadow)))
        ]),
        () => _filter(_creator == id ? null : id),
        hint: '${e['name']} · $n 条方法'));
  }

  void _label(_MapScene scene, Offset p, KnowledgeMethod m, Color color,
      {int shared = 1,
      bool branch = false,
      int? count,
      int? selectedCount,
      String? hint,
      VoidCallback? choose}) {
    final active = branch && m == _active || choose != null && color == _gold;
    final id = branch ? '${m.creator}/${m.index}' : m.topic;
    final text = branch ? m.title : m.topic;
    final hot = _hover == id;
    final maxWidth = scene.size.width *
        (branch
            ? 0.141
            : shared > 1
                ? 0.18
                : .13);
    final font = scene.compact ? 12.0 : 14.0;
    final span = TextSpan(
        text: text,
        style: TextStyle(
            fontSize: font,
            fontWeight: FontWeight.w600,
            color: color == _gold ? const Color(0xffffe0ad) : Colors.white,
            shadows: _shadow),
        children: [
          if (count != null)
            TextSpan(
                text: selectedCount == null ? '  $count' : '  $selectedCount/$count',
                style: TextStyle(
                    fontSize: font - 1,
                    fontWeight: FontWeight.normal,
                    color: active ? _gold : Colors.white70)),
          if (shared > 1)
            TextSpan(
                text: '  $shared 位博主',
                style: TextStyle(fontSize: font - 2, fontWeight: FontWeight.normal, color: _gold))
        ]);
    final painter = TextPainter(text: span, textDirection: TextDirection.ltr, maxLines: 1)
      ..layout(maxWidth: maxWidth);
    final width = painter.width;
    painter.dispose();
    final center = branch ? p + Offset(width / 2 + 9, 0) : p;
    final dot = center - Offset(width / 2 + 5, 0);
    scene.widgets.add(_pin(
        center,
        id,
        color,
        Container(
            padding: EdgeInsets.symmetric(horizontal: 9, vertical: scene.compact ? 4 : 7),
            decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                color: active
                    ? const Color(0xe92e2417)
                    : hot
                        ? const Color(0xd8132127)
                        : null,
                border: Border.all(
                    color: active || hot ? color.withValues(alpha: .55) : Colors.transparent)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Transform.rotate(
                  angle: shared > 1 ? 0.785 : 0,
                  child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                          color: color,
                          border: Border.all(color: Colors.white70),
                          shape: shared > 1 ? BoxShape.rectangle : BoxShape.circle,
                          boxShadow: [BoxShadow(color: color, blurRadius: 10, spreadRadius: 2)]))),
              const SizedBox(width: 10),
              SizedBox(
                  width: width,
                  child: RichText(text: span, maxLines: 1, overflow: TextOverflow.ellipsis))
            ])),
        choose ?? () => _select(m),
        hint: hint ??
            (choose != null
                ? (active ? '查看 $text 的方法' : '用 $text 生成')
                : branch
                    ? '${m.name} · $text'
                    : '$text · 点击查看方法')));
    scene.ends[id] = dot;
  }

  _MapScene _overview(Size size, List<LocalRow> people, Map<String, List<KnowledgeMethod>> topics) {
    final scene = _MapScene(size);
    final counts = <String, int>{}, owners = <String, Set<String>>{};
    for (final e in topics.entries) {
      for (final m in e.value) {
        counts.update(m.creator, (n) => n + 1, ifAbsent: () => 1);
        (owners[e.key] ??= {}).add(m.creator);
      }
    }
    people.sort((a, b) => counts[b['id']]!.compareTo(counts[a['id']]!));
    final shown = widget.personal ? const <LocalRow>[] : people.skip(_page * 4).take(4).toList();
    final positions = <String, Offset>{};
    final colors = <String, Color>{};
    const anchors = [Offset(940, 338), Offset(351, 211), Offset(876, 137), Offset(403, 429)];
    const tones = [_mint, _mint, Color(0xff89c1ff), Color(0xffbdaaff)];
    const slots = [
      [Offset(1107, 242), Offset(1153, 357), Offset(1037, 461)],
      [Offset(190, 135), Offset(131, 244), Offset(214, 338)],
      [Offset(1050, 144)],
      [Offset(230, 448)],
    ];
    for (final (i, e) in shown.indexed) {
      final id = e['id'] as String;
      final p = scene.point(anchors[i]);
      positions[id] = p;
      colors[id] = tones[i];
      const roots = [Offset(717, 278), Offset(567, 308), Offset(714, 286), Offset(560, 326)];
      scene.edges.add(_Beam(scene.point(roots[i]), p, [-.2, -.19, .15, .11][i], tones[i], '', id));
      _avatar(scene, p, e, tones[i], counts[id]!);
    }
    final ranked = topics.keys.toList()
      ..sort((a, b) {
        int score(String t) => t == '待归类' ? -1 : topics[t]!.length;
        return score(b).compareTo(score(a));
      });
    if (widget.personal) {
      const points = [
        Offset(325, 145),
        Offset(1010, 195),
        Offset(176, 282),
        Offset(762, 119),
        Offset(229, 420),
        Offset(1044, 345),
        Offset(426, 504),
        Offset(930, 474),
        Offset(681, 516)
      ];
      const palette = [
        _mint,
        _mint,
        Color(0xff89c1ff),
        _mint,
        _mint,
        Color(0xff89c1ff),
        Color(0xffbdaaff),
        Color(0xffbdaaff),
        _muted
      ];
      final chosen = _custom?.selectedFrom(_all) ?? <KnowledgeMethod>{};
      for (final (i, name) in ranked.take(points.length).indexed) {
        final items = topics[name]!;
        final label = '$name · ${items.length} 条方法';
        final selected = items.where(chosen.contains).length;
        final full = selected == items.length;
        final color = selected > 0 ? _gold : palette[i];
        _label(scene, scene.point(points[i]), items.first, color,
            count: items.length,
            selectedCount: selected > 0 && !full ? selected : null,
            hint: _multi ? (full ? '移除 $name' : '加入 $name') : null, choose: () {
          if (_multi) {
            if (full) {
              chosen.removeAll(items);
            } else {
              chosen.addAll(items);
            }
            _changeRange(AssetRange.fromMethods(_all.where(chosen.contains).toList()), multi: true);
          } else if (selected > 0) {
            _select(items.first);
          } else {
            _changeRange(AssetRange(knowledgeSources(items, label), label));
          }
        });
        final end = scene.ends[name]!;
        scene.stars.add((end, color, items.length));
        scene.edges
            .add(_Beam(size.center(Offset.zero), end, i.isEven ? .16 : -.16, color, '', name));
      }
      return scene;
    }
    final common = ranked
        .where((t) => t != '待归类' && owners[t]!.where(positions.containsKey).length > 1)
        .take(2)
        .toList();
    final used = <String>{};
    void add(String title, Offset anchor) {
      used.add(title);
      final ids = owners[title]!.where(positions.containsKey);
      final tone = owners[title]!.length > 1 ? _gold : colors[ids.first]!;
      _label(scene, scene.point(anchor), topics[title]!.first, tone, shared: owners[title]!.length);
      for (final id in ids) {
        final start = positions[id]!, end = scene.ends[title]!;
        scene.edges.add(_Beam(start, end,
            (end.dy > start.dy ? 0.16 : -.16) * (end.dx > start.dx ? 1 : -1), tone, id, title));
      }
    }

    for (final (i, title) in common.indexed) {
      add(title, i == 0 ? const Offset(565, 120) : const Offset(715, 450));
    }
    for (final (i, e) in shown.indexed) {
      final places = [
        ...slots[i],
        if (i + 2 < slots.length && shown.length <= i + 2) ...slots[i + 2]
      ];
      if (shown.length == 1) places.addAll([...slots[1], ...slots[3]]);
      final titles = ranked
          .where((t) => !used.contains(t) && owners[t]!.contains(e['id']))
          .take(places.length)
          .toList();
      for (final (j, t) in titles.indexed) {
        add(t, places[j]);
      }
    }
    return scene;
  }

  _MapScene _branches(Size size, List<KnowledgeMethod> range) {
    final scene = _MapScene(size, focus: true);
    final active = _active!;
    final hub = scene.point(const Offset(352, 296));
    final maxCount = ((size.height - 106) / 43).floor().clamp(2, 7);
    final authors = range.map((m) => m.creator).toSet().toList();
    final limit = ((size.height - 110) / 83).floor().clamp(1, 4);
    final visible = authors.take(limit).toList();
    if (!visible.contains(active.creator)) visible.last = active.creator;
    for (final (i, id) in visible.indexed) {
      final methods = range.where((m) => m.creator == id);
      final p = scene.point(
          Offset(130, 295 + (i - (visible.length - 1) * .5) * math.min(204, 324 / visible.length)));
      scene.edges.add(
          _Beam(p, hub, i.isEven ? 0.12 : -.12, active.creator == id ? _gold : _mint, id, 'hub'));
      _avatar(scene, p, methods.first.expert, _mint, methods.length,
          selected: active.creator == id);
    }
    final count = math.min(maxCount, range.length);
    final start = (range.indexOf(active) ~/ maxCount) * maxCount;
    final page = range.skip(start).take(count).toList();
    for (final (i, m) in page.indexed) {
      final y = page.length == 1
          ? 0.0
          : (i / (page.length - 1) - .5) * math.min(355, (page.length - 1) * 83);
      final p = Offset(size.width * (.49 - .045 * math.pow(y / 178, 2)),
          size.height * .51 + y / 580 * (size.height - 116) * 1.2);
      final color = m == active ? _gold : _mint;
      _label(scene, p, m, color, branch: true);
      final id = '${m.creator}/${m.index}';
      scene.edges.add(_Beam(hub, scene.ends[id]!, y * .00042, color, 'hub', id));
    }
    final diameter = scene.compact ? 88.0 : 106.0;
    scene.stars.add((hub, _mint, range.length));
    scene.widgets.add(_pin(
        hub,
        'hub',
        _mint,
        Container(
            width: diameter,
            height: diameter,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: _mint),
                color: const Color(0xe80b1a1e),
                boxShadow: [BoxShadow(color: _mint.withValues(alpha: .26), blurRadius: 22)]),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(_topic!,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: _mint,
                      fontSize: scene.compact ? 13 : 16,
                      fontWeight: FontWeight.bold)),
              Text('${range.length} 条方法', style: const TextStyle(fontSize: 12))
            ])),
        () => _browse(inTopic: true)));
    return scene;
  }
}

class _KnowledgePicker extends StatefulWidget {
  const _KnowledgePicker({required this.rows, required this.groups, required this.title});
  final List<KnowledgeMethod> rows;
  final bool groups;
  final String title;
  @override
  State<_KnowledgePicker> createState() => _KnowledgePickerState();
}

class _KnowledgePickerState extends State<_KnowledgePicker> {
  String _query = '';
  @override
  Widget build(BuildContext context) {
    final filtered = widget.rows
        .where((m) => '${m.topic} ${m.title} ${m.name}'.toLowerCase().contains(_query))
        .toList();
    final counts = <String, int>{};
    for (final m in filtered) {
      counts.update(m.topic, (n) => n + 1, ifAbsent: () => 1);
    }
    final rows =
        widget.groups ? {for (final m in filtered.reversed) m.topic: m}.values.toList() : filtered;
    if (widget.groups) rows.sort((a, b) => counts[b.topic]!.compareTo(counts[a.topic]!));
    return Dialog(
        backgroundColor: const Color(0xff161d24),
        child: Container(
            width: 510,
            height: 550,
            padding: const EdgeInsets.all(20),
            child: Column(children: [
              Row(children: [
                Expanded(
                    child: Text(widget.title,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18))),
                IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close))
              ]),
              const SizedBox(height: 10),
              TextField(
                  autofocus: true,
                  onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
                  onSubmitted: (_) {
                    if (rows.isNotEmpty) Navigator.pop(context, rows.first);
                  },
                  decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search), hintText: '搜索主题、方法或博主')),
              Expanded(
                  child: rows.isEmpty
                      ? const Center(child: Text('没有找到匹配的内容'))
                      : ListView.builder(
                          itemCount: rows.length,
                          itemBuilder: (_, i) {
                            final m = rows[i];
                            return ListTile(
                                title: Text(widget.groups ? m.topic : m.title),
                                subtitle: Text(widget.groups
                                    ? '${counts[m.topic]} 条方法'
                                    : '${m.name} · ${m.topic}${m.manual ? " · 手动归类" : m.inferred ? " · 自动归类" : ""}'),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => Navigator.pop(context, m));
                          })),
            ])));
  }
}

class _EditTopic extends StatefulWidget {
  const _EditTopic(this.method, this.topics);
  final KnowledgeMethod method;
  final Set<String> topics;
  @override
  State<_EditTopic> createState() => _EditTopicState();
}

class _EditTopicState extends State<_EditTopic> {
  late final field = TextEditingController(text: widget.method.topic);

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = field.text.trim();
    final suggested = widget.topics.where((t) => t != widget.method.topic);
    return AlertDialog(
      backgroundColor: const Color(0xff1d2026),
      title: const Text('调整主题'),
      content: SizedBox(width: 440, child: SingleChildScrollView(child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(widget.method.title, maxLines: 3, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 8),
          const Text('仅调整本机图谱和生成范围，保留原始方法和已生成的文件。', style: TextStyle(fontSize: 12, color: _muted)),
          const SizedBox(height: 14),
          TextField(controller: field, maxLength: 24,
            decoration: const InputDecoration(labelText: '选择下方主题，或输入新主题'),
            onChanged: (_) => setState(() {})),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final topic in suggested)
              ChoiceChip(label: Text(topic), selected: value == topic,
                onSelected: (_) => setState(() => field.text = topic))
          ])
        ]))),
      actions: [
        if (widget.method.manual)
          TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('恢复原分类')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: value.isEmpty || value == widget.method.topic || value.characters.length > 24
              ? null : () => Navigator.pop(context, value),
          child: const Text('保存主题')),
      ],
    );
  }
}
