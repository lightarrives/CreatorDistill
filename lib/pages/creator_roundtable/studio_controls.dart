part of 'creator_roundtable_page.dart';

const _mint = RoundtablePalette.accent;
const _caption = TextStyle(fontSize: 13, color: RoundtablePalette.secondary);
const _headline = TextStyle(fontSize: 21, fontWeight: FontWeight.w700);
const _gap = SizedBox(height: 16);

Widget _brandLogo(double size) => Image.asset(
      ClientAssets.path('assets/images/creator_roundtable_brand.png'),
      width: size,
      height: size,
      filterQuality: FilterQuality.high,
      excludeFromSemantics: true,
    );

enum _GuideAction {
  add(Icons.person_add_alt, '添加博主', '粘贴抖音主页或作品链接，开始蒸馏'),
  authorize(Icons.link, '平台授权', '登录抖音或重新连接账号'),
  seats(Icons.chair_outlined, '调整席位',
      '选择圆桌上展示的博主，最多 $creatorRoundtableMaxSeats 位',
      needsCreator: true),
  speakers(Icons.chat_bubble_outline, '谁来回答', '从已完成蒸馏的博主中选择回答者',
      needsCreator: true),
  video(Icons.graphic_eq, '视频解析', '粘贴一个或多个链接，获取原视频和逐字稿');

  const _GuideAction(this.icon, this.title, this.description,
      {this.needsCreator = false});

  final IconData icon;
  final String title;
  final String description;
  final bool needsCreator;
}

class _StudioGuide extends StatelessWidget {
  const _StudioGuide({required this.hasCreators});

  final bool hasCreators;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      backgroundColor: RoundtablePalette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: RoundtablePalette.line),
      ),
      child: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 14, 12),
              child: Row(children: [
                const Expanded(
                  child: Text('使用指南', style: _headline),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(CupertinoIcons.xmark, size: 18),
                ),
              ]),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final action in _GuideAction.values) ...[
                      if (action != _GuideAction.values.first)
                        const SizedBox(height: 9),
                      _actionButton(context, action),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actionButton(BuildContext context, _GuideAction action) {
    final enabled = hasCreators || !action.needsCreator;
    bool highlighted(Set<WidgetState> states) =>
        states.contains(WidgetState.hovered) ||
        states.contains(WidgetState.focused) ||
        states.contains(WidgetState.pressed);
    return OutlinedButton(
      key: ValueKey('roundtable-guide-${action.name}'),
      onPressed: enabled ? () => Navigator.pop(context, action) : null,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        minimumSize: const Size.fromHeight(74),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: _mint,
        disabledForegroundColor: RoundtablePalette.muted,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ).copyWith(
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (!enabled) return RoundtablePalette.surface;
          if (states.contains(WidgetState.pressed)) {
            return RoundtablePalette.selected;
          }
          return highlighted(states)
              ? RoundtablePalette.soft
              : RoundtablePalette.aiCardFill;
        }),
        side: WidgetStateProperty.resolveWith((states) => BorderSide(
              color: enabled && highlighted(states)
                  ? _mint
                  : RoundtablePalette.line,
            )),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      child: Row(children: [
        Icon(action.icon, size: 23),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(action.title,
                  style: TextStyle(
                    color: enabled
                        ? RoundtablePalette.ink
                        : RoundtablePalette.muted,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  )),
              const SizedBox(height: 4),
              Text(
                enabled ? action.description : '请先添加一位博主',
                style: _caption.copyWith(fontWeight: FontWeight.normal),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        if (enabled)
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _mint.withValues(alpha: .12),
            ),
            child: const Icon(CupertinoIcons.arrow_right, size: 17),
          )
        else
          const Icon(CupertinoIcons.lock, size: 18),
      ]),
    );
  }
}

class _StudioWelcome extends StatelessWidget {
  const _StudioWelcome({required this.controller, required this.onSubmit});

  final TextEditingController controller;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, bounds) {
      final scale = math
          .min(bounds.maxWidth / 1080, bounds.maxHeight / 680)
          .clamp(.85, 1.3);
      return DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -.49),
            radius: .49,
            colors: [Color(0xe2071221), Color(0xa3071121), Color(0x00071121)],
            stops: [0, .57, 1],
          ),
        ),
        child: Align(
          alignment: const Alignment(0, -.54),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: 568 * scale,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('邀请第一位博主入席',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 34 * scale,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 2,
                          height: 1.3)),
                  SizedBox(height: 9 * scale),
                  Text('从一条抖音链接开始，把博主的作品变成可以对话的知识。',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: const Color(0xffd6dfe9),
                          shadows: const [Shadow(blurRadius: 5)],
                          fontSize: 15 * scale,
                          letterSpacing: .6,
                          height: 1.5)),
                  SizedBox(height: 27 * scale),
                  Container(
                    padding: EdgeInsets.all(7 * scale),
                    decoration: BoxDecoration(
                      color: const Color(0xea111c2b),
                      border: Border.all(color: Colors.white38),
                      borderRadius: BorderRadius.circular(16 * scale),
                      boxShadow: const [
                        BoxShadow(color: Colors.black26, blurRadius: 20),
                      ],
                    ),
                    child: Row(children: [
                      SizedBox(width: 11 * scale),
                      Icon(CupertinoIcons.link,
                          size: 21 * scale, color: Colors.white70),
                      SizedBox(width: 13 * scale),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('roundtable-welcome-link'),
                          controller: controller,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => onSubmit(),
                          style: TextStyle(
                              color: Colors.white, fontSize: 15 * scale),
                          decoration: InputDecoration(
                              isCollapsed: true,
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              hintText: '粘贴抖音主页或作品链接',
                              hintStyle: TextStyle(
                                  fontSize: 15 * scale, color: Colors.white70)),
                        ),
                      ),
                      SizedBox(width: 10 * scale),
                      FilledButton.icon(
                        onPressed: onSubmit,
                        style: FilledButton.styleFrom(
                          backgroundColor: _mint,
                          foregroundColor: const Color(0xff071c1c),
                          minimumSize: Size(128 * scale, 43 * scale),
                          padding: EdgeInsets.symmetric(horizontal: 16 * scale),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(11 * scale)),
                          textStyle: Theme.of(context)
                              .textTheme
                              .labelLarge
                              ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15 * scale),
                        ),
                        iconAlignment: IconAlignment.end,
                        icon:
                            Icon(Icons.arrow_forward_rounded, size: 20 * scale),
                        label: const Text('添加博主'),
                      ),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
    });
  }
}

extension _DesktopStudio on _CreatorRoundtablePageState {
  void _navigate(int tab) => _redraw(() {
        _tab = tab;
        _creatorListExpanded = false;
        _previewSeats = null;
      });

  Widget _studioHeader(
      List<LocalRow> creators, LocalWorkspaceStore store, String? model) {
    final news = _updates.values.fold(0, (v, u) => v + u.works.length);
    return Material(
        color: const Color(0xff171517),
        child: SizedBox(
            width: double.infinity,
            height: 66,
            child: LayoutBuilder(builder: (context, bounds) {
              final showBalance = bounds.maxWidth >= 840;
              return Stack(alignment: Alignment.center, children: [
                Positioned(
                    left: Platform.isMacOS ? 88 : 18,
                    child: Row(key: const ValueKey('roundtable-brand'), children: [
                      _brandLogo(38),
                      const SizedBox(width: 5),
                      const Text('博主蒸馏',
                          style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1))
                    ])),
                Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                        color: const Color(0xff292628),
                        borderRadius: BorderRadius.circular(30),
                        border: Border.all(color: Colors.white24)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      for (final (tab, label) in [
                        (0, '博主圆桌'),
                        (2, '知识资产'),
                        (3, '视频解析')
                      ])
                        TextButton(
                            onPressed: _savingSeats ? null : () => _navigate(tab),
                            style: TextButton.styleFrom(
                                foregroundColor: _tab == tab
                                    ? Colors.white
                                    : const Color(0xffd8d3d6),
                                backgroundColor: _tab == tab
                                    ? Colors.white24
                                    : Colors.transparent,
                                side: BorderSide.none,
                                minimumSize: const Size(103, 33),
                                shape: const StadiumBorder()),
                            child: Text(label))
                    ])),
                Positioned(
                    // Keep the centered tabs clear even with a long balance.
                    left: showBalance ? bounds.maxWidth / 2 + 170 : null,
                    right: 18,
                    child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      if (showBalance) const Flexible(child: BeeHeaderBalance()),
                      IconButton(
                          tooltip: '使用指南',
                          icon: const Icon(CupertinoIcons.question_circle,
                              size: 21),
                          onPressed: () => _help(creators, store, model)),
                      IconButton(
                          tooltip: news > 0 ? '$news 条新作待同步' : '检查更新',
                          icon: Badge(
                              isLabelVisible: news > 0,
                              backgroundColor: const Color(0xffffaa56),
                              child: const Icon(CupertinoIcons.bell, size: 21)),
                          onPressed: () {
                            _navigate(0);
                            if (creators.isEmpty) {
                              _showNotice('添加博主后，就能在这里检查更新。');
                              return;
                            }
                            _redraw(() => _creatorListExpanded = true);
                            if (news == 0) {
                              unawaited(_checkUpdates(store, creators));
                            }
                          }),
                      IconButton(
                          key: const ValueKey('roundtable-configure-model'),
                          tooltip: '配置',
                          icon: ListenableBuilder(
                            listenable: desktopUpdate,
                            builder: (_, child) => Badge(
                              isLabelVisible: desktopUpdate.pending,
                              backgroundColor: RoundtablePalette.accent,
                              child: child,
                            ),
                            child: const Icon(CupertinoIcons.gear_alt, size: 21),
                          ),
                          onPressed: () => context
                              .go('${RoutePaths.modelService}?scope=roundtable')),
                    ]))
              ]);
            })));
  }

  Future<void> _help(
      List<LocalRow> creators, LocalWorkspaceStore store, String? model) async {
    final choice = await showRoundtableDialog<_GuideAction>(
      context: context,
      builder: (_) => _StudioGuide(hasCreators: creators.isNotEmpty),
    );
    if (!mounted || choice == null) return;

    switch (choice) {
      case _GuideAction.add:
        _navigate(0);
        return _addCreator(store, model);
      case _GuideAction.authorize:
        return _configureChannel();
      case _GuideAction.seats:
        _navigate(0);
        _editSeats(creators);
      case _GuideAction.speakers:
        _navigate(0);
        // The picker anchors to the composer, including when coming from another tab.
        await WidgetsBinding.instance.endOfFrame;
        if (mounted) {
          await _openRoundtableChat(creators, store, model, pickExperts: true);
        }
      case _GuideAction.video:
        _navigate(3);
    }
  }

  Widget _pill(IconData icon, String title, VoidCallback? tap,
          {bool primary = false, Key? key}) =>
      FilledButton.icon(
          key: key,
          onPressed: tap,
          style: FilledButton.styleFrom(
              minimumSize: const Size(0, 40),
              backgroundColor: primary ? _mint : const Color(0xdf141922),
              foregroundColor: primary ? const Color(0xff062923) : Colors.white,
              side: primary
                  ? BorderSide.none
                  : const BorderSide(color: Colors.white38),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              shape: const StadiumBorder(),
              textStyle: const TextStyle(
                  fontFamily: 'PingFang SC',
                  fontFamilyFallback: ['Microsoft YaHei', 'sans-serif'],
                  fontSize: 14,
                  fontWeight: FontWeight.w600)),
          icon: Icon(icon, size: 17),
          label: Text(title));

  List<Widget> _studioActions(List<LocalRow> creators,
      LocalWorkspaceStore store, String? model, Map<int, LocalRow> seats) {
    if (creators.isEmpty) {
      return [
        Positioned.fill(
            child: _StudioWelcome(
                controller: _creatorDraft,
                onSubmit: () => _addCreator(store, model, fromWelcome: true))),
      ];
    }
    void add() => unawaited(_addCreator(store, model));
    return [
      Positioned(
          left: 22,
          top: 20,
          child: _pill(
              Icons.chair_outlined,
              '调整席位  ${seats.length} / $creatorRoundtableMaxSeats',
              () => _editSeats(creators),
              key: const ValueKey('roundtable-seat-settings'))),
      Positioned(
          right: 22,
          top: 20,
          child: Row(children: [
            _pill(CupertinoIcons.person_2, '我的博主  ${creators.length}',
                () => _redraw(() => _creatorListExpanded = true),
                key: const ValueKey('roundtable-open-creators')),
            const SizedBox(width: 10),
            _pill(Icons.add, '添加博主', add, primary: true)
          ])),
      if (seats.isEmpty)
        Align(
            alignment: const Alignment(0, -.5),
            child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 42, vertical: 26),
                decoration: roundtableCardDecoration(
                    color: const Color(0xf51b1a1f),
                    borderColor: Colors.white24,
                    radius: 25),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('我的圆桌',
                      style: TextStyle(color: _mint, fontSize: 14)),
                  const SizedBox(height: 10),
                  const Text('选择要展示的博主',
                      style:
                          TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 9),
                  const Text('生成全身形象后就能入席。未入席也可以参与回答。', style: _caption),
                  _gap,
                  _pill(Icons.chair_outlined, '安排博主入席',
                      () => _editSeats(creators),
                      primary: true),
                ])))
    ];
  }

  Widget _studioBadge(LocalRow creator, bool ready, bool selected, bool pending,
      VoidCallback tap) {
    final name = '${creator["name"]}';
    final color = pending
        ? RoundtablePalette.warningDot
        : selected
            ? _mint
            : Colors.white54;
    return Tooltip(
        message: ready
            ? '$name · 点击${selected ? "取消选择" : "选择回答"}'
            : '$name · 查看处理进度',
        child: Material(
            color: pending ? const Color(0xe6372417) : const Color(0xd9121720),
            shape: StadiumBorder(
                side: BorderSide(color: color.withValues(alpha: .68))),
            child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: tap,
                child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                    constraints: const BoxConstraints(maxWidth: 145),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(pending ? Icons.hourglass_top_rounded : Icons.circle,
                          size: pending ? 13 : 7, color: color),
                      const SizedBox(width: 7),
                      Flexible(
                          child: Text(name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600))),
                      if (pending)
                        const Text(' · 暂不可问',
                            style: TextStyle(
                                color: RoundtablePalette.warningInk,
                                fontSize: 11))
                    ])))));
  }

  Widget _studioComposer(List<LocalRow> experts, VoidCallback open,
          VoidCallback choose, VoidCallback expand) =>
      ConstrainedBox(
          key: _stageComposerKey,
          constraints: const BoxConstraints(maxWidth: 870),
          child: Container(
              key: const ValueKey('roundtable-stage-composer'),
              height: 68,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: roundtableCardDecoration(
                  color: const Color(0xef241e21),
                  borderColor: Colors.white38,
                  radius: 23),
              child: Row(children: [
                TextButton(
                    key: const ValueKey('roundtable-stage-experts'),
                    onPressed: choose,
                    style: TextButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        side: BorderSide.none,
                        foregroundColor: Colors.white),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      for (final expert in experts.take(3))
                        roundtableCreatorAvatar(expert, 29),
                      const SizedBox(width: 9),
                      Text(experts.isEmpty
                          ? '谁来回答？'
                          : '问 ${experts.length} 位博主'),
                      const Icon(Icons.expand_more, size: 18)
                    ])),
                const SizedBox(
                    height: 25, child: VerticalDivider(color: Colors.white24)),
                Expanded(
                    child: TextField(
                        key: const ValueKey('roundtable-stage-question'),
                        readOnly: true,
                        onTap: open,
                        decoration: const InputDecoration(
                            isCollapsed: true,
                            border: InputBorder.none,
                            hintText: '向圆桌提问…',
                            filled: false,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            hintStyle: TextStyle(
                                color: Colors.white70, fontSize: 17)))),
                IconButton(
                    tooltip: '全屏展开对话',
                    onPressed: expand,
                    icon: const Icon(CupertinoIcons.fullscreen, size: 18)),
                const SizedBox(width: 9),
                IconButton.filled(
                    onPressed: open,
                    tooltip: '发送',
                    icon: const Icon(Icons.arrow_upward_rounded),
                    style: IconButton.styleFrom(
                        backgroundColor: _mint, foregroundColor: Colors.black))
              ])));

  Widget _studioTab(List<LocalRow> creators, LocalWorkspaceStore store,
      String? model, String? distillModel) {
    final edit = _previewSeats != null;
    final drawer = edit || _creatorListExpanded;
    return LayoutBuilder(builder: (context, box) {
      final width = math.min(404.0, box.maxWidth * .43);
      return Stack(fit: StackFit.expand, children: [
        Positioned.fill(
            right: edit ? width + 24 : 0,
            child:
                _roundtable(creators, store, model, studioModel: distillModel)),
        if (edit)
          Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: width + 25,
              child: const ColoredBox(color: RoundtablePalette.canvas)),
        if (drawer) ...[
          GestureDetector(
              onTap: _savingSeats
                  ? null
                  : () => _redraw(() {
                        _creatorListExpanded = false;
                        _previewSeats = null;
                      }),
              child: ColoredBox(
                  color: edit ? Colors.transparent : const Color(0x5909090a))),
          Positioned(
              top: 14,
              bottom: 14,
              right: 14,
              width: width,
              child: Material(
                  key: const ValueKey('roundtable-creators-panel'),
                  clipBehavior: Clip.antiAlias,
                  color: const Color(0xff212124),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(23),
                      side: const BorderSide(color: Colors.white24)),
                  child: Padding(
                      padding: const EdgeInsets.all(9),
                      child: edit
                          ? _seatDrawer(creators)
                          : _creatorRail(creators,
                              store: store,
                              model: distillModel,
                              close: () =>
                                  _redraw(() => _creatorListExpanded = false),
                              onConfigure: () => unawaited(_configureChannel()),
                              onAdd: () =>
                                  unawaited(_addCreator(store, distillModel)),
                              onSelect: _openCreatorWorks))))
        ]
      ]);
    });
  }

  void _editSeats(List<LocalRow> creators) {
    if (creators.isEmpty) {
      _showNotice('请先添加一位博主');
      return;
    }
    _redraw(() {
      _creatorListExpanded = false;
      _previewSeats = List.generate(
          creatorRoundtableMaxSeats,
          (i) =>
              i < _seatIds.length && creators.any((c) => c['id'] == _seatIds[i])
                  ? _seatIds[i]
                  : '');
    });
  }

  Future<void> _changeSeat(LocalRow person, List<LocalRow> creators,
      {bool regenerate = false}) async {
    final draft = _previewSeats!;
    final id = person['id'] as String;
    final occupied = draft.indexOf(id);
    if (occupied >= 0 && !regenerate) {
      _redraw(() => draft[occupied] = '');
      return;
    }
    int slot = _firstAvailableSeatSlot(draft, id);
    if (slot < 0) {
      final result = await showRoundtableDialog<int>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: Text('让${person["name"]}替换谁？'),
                  content: SizedBox(
                      width: 415,
                      child: SingleChildScrollView(
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const Text('被替换的博主只会离开画面，作品和提问资格都保留。', style: _caption),
                        _gap,
                        for (final c
                            in creators.where((c) => draft.contains(c['id'])))
                          ListTile(
                              leading: roundtableCreatorAvatar(c, 34),
                              title: Text('${c["name"]}'),
                              trailing: const Icon(Icons.swap_horiz),
                              onTap: () => Navigator.pop(
                                  ctx, draft.indexOf(c['id'] as String)))
                      ]))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('取消'))
                  ]));
      if (!mounted || result == null || !identical(draft, _previewSeats)) {
        return;
      }
      slot = result;
    }
    final previous = draft[slot];
    _redraw(() {
      _seatBusy.add(id);
      _seatBusy.add(previous);
    });
    try {
      final exists = await _seatPortrait(person, slot) != null;
      if (!mounted || !identical(draft, _previewSeats)) return;
      if ((regenerate || !exists) &&
          !await _generateSeatPortrait(person, slot,
              onOpenModelConfig: () => _navigate(0))) {
        return;
      }
      if (mounted &&
          identical(draft, _previewSeats) &&
          draft[slot] == previous) {
        _redraw(() => draft[slot] = id);
      }
    } catch (_) {
      _showNotice('形象读取失败，请重试。');
    } finally {
      if (mounted) {
        _redraw(() {
          _seatBusy.remove(id);
          _seatBusy.remove(previous);
        });
      }
    }
  }

  Future<void> _saveSeats() async {
    final next = List<String>.of(_previewSeats!);
    _redraw(() => _savingSeats = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setStringList(_seatsPreference, next)) {
        throw StateError('save');
      }
      if (mounted) {
        _redraw(() {
          _seatIds = next;
          _previewSeats = null;
        });
      }
    } catch (_) {
      _showNotice('席位保存失败，请重试');
    } finally {
      if (mounted) _redraw(() => _savingSeats = false);
    }
  }

  Widget _seatDrawer(List<LocalRow> creators) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () {
        if (!_savingSeats) _navigate(0);
      }
    },
    child: Focus(autofocus: true, child: _seatContent(creators)),
  );

  Widget _seatContent(List<LocalRow> creators) {
    final draft = _previewSeats!;
    final n = draft.where((id) => id.isNotEmpty).length;
    final full = n == creatorRoundtableMaxSeats;
    final order = [
      for (final seated in [false, true])
        ...creators.where((c) => draft.contains(c['id']) == seated)
    ];
    return Padding(
        padding: const EdgeInsets.all(10),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Expanded(child: Text('调整席位', style: _headline)),
            IconButton(
                onPressed: _savingSeats ? null : () => _navigate(0),
                icon: const Icon(Icons.close, size: 19))
          ]),
          const Text('离席后作品仍保留，提问时也能选这位博主。', style: _caption),
          _gap,
          Row(children: [
            Text('已入席 $n / $creatorRoundtableMaxSeats'),
            const Spacer(),
            Text(full ? '已满，可换人' : '还有 ${creatorRoundtableMaxSeats - n} 个空位',
                style: _caption)
          ]),
          const SizedBox(height: 10),
          Row(children: [
            for (int i = 0; i < creatorRoundtableMaxSeats; i++)
              Expanded(
                  child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      height: 5,
                      decoration: BoxDecoration(
                          color: i < n ? _mint : Colors.white24,
                          borderRadius: BorderRadius.circular(4))))
          ]),
          const SizedBox(height: 8),
          Expanded(
              child: ListView.separated(
                  itemCount: order.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (ctx, i) {
                    final c = order[i];
                    final id = c['id'] as String;
                    final seated = draft.contains(id);
                    final busy = _seatBusy.contains(id) ||
                        _pendingSeatWrites.contains(id);
                    final enabled = !_savingSeats && _seatBusy.isEmpty;
                    return SizedBox(
                        height: order.length > 6 ? 62 : 74,
                        child: Row(children: [
                          roundtableCreatorAvatar(c, 38),
                          const SizedBox(width: 12),
                          Expanded(
                              child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                Text('${c["name"]}',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600)),
                                if (!_hasSeatAvatar(c))
                                  const Text('缺少头像', style: _caption)
                                else if (busy)
                                  const Text('正在准备形象…', style: _caption)
                                else if (seated)
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(0, 26),
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      padding: const EdgeInsets.symmetric(horizontal: 7),
                                      backgroundColor: const Color(0xff233632),
                                      foregroundColor: _mint,
                                      side: const BorderSide(color: Color(0xff38564e)),
                                    ),
                                    onPressed: enabled
                                        ? () => _changeSeat(c, creators, regenerate: true)
                                        : null,
                                    icon: const Icon(Icons.refresh, size: 14),
                                    label: const Text('重新生成形象', style: TextStyle(fontSize: 12)),
                                  )
                              ])),
                          if (busy)
                            const CupertinoActivityIndicator()
                          else if (!seated && full)
                            OutlinedButton.icon(
                                onPressed: enabled && _hasSeatAvatar(c)
                                    ? () => _changeSeat(c, creators)
                                    : null,
                                icon: const Icon(Icons.swap_horiz, size: 16),
                                label: const Text('换入',
                                    style: TextStyle(color: _mint)))
                          else ...[
                            Text(seated ? '已入席' : '未入席',
                                style: _caption.copyWith(
                                    color: seated ? _mint : null)),
                            Switch(
                                value: seated,
                                activeTrackColor: _mint,
                                activeThumbColor: const Color(0xff0e3028),
                                onChanged:
                                    enabled && (seated || _hasSeatAvatar(c))
                                        ? (_) => _changeSeat(c, creators)
                                        : null)
                          ]
                        ]));
                  })),
          const Divider(),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            OutlinedButton(
                onPressed: _savingSeats ? null : () => _navigate(0),
                child: const Text('取消')),
            FilledButton(
                onPressed:
                    _savingSeats || _seatBusy.isNotEmpty ? null : _saveSeats,
                child: const Text('保存席位'))
          ])
        ]));
  }
}
