part of 'creator_roundtable_page.dart';

class VideoAnalysisPanel extends StatefulWidget {
  const VideoAnalysisPanel({super.key, required this.analysis, required this.input, this.analyze});
  final VideoAnalysis analysis;
  final VideoAnalyzer? analyze;
  final TextEditingController input;

  @override
  State<VideoAnalysisPanel> createState() => _VideoAnalysisPanelState();
}

class _VideoAnalysisPanelState extends State<VideoAnalysisPanel> {
  VideoTask? _current;
  String _filter = '';
  bool _authorizing = false;
  final _linksFocus = FocusNode();
  @override
  void dispose() {
    _linksFocus.dispose();
    super.dispose();
  }

  static const _sub = TextStyle(fontSize: 13, color: RoundtablePalette.secondary);
  void _notice(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _submit([VideoTask? task]) async {
    if (_authorizing) return;
    final parsed = parseVideoLinks(widget.input.text);
    if (task == null && parsed.links.isEmpty) {
      _notice('请粘贴抖音或小红书视频的 HTTPS 链接，暂不支持主页或图文');
      return;
    }
    setState(() => _authorizing = true);
    try {
      if (task == null || task.needsLogin) {
        final platforms = task != null
            ? {task.platform}
            : {
                for (final link in parsed.links)
                  CreatorPlatform.detectFromText(link) ?? CreatorPlatform.douyin,
              };
        for (final platform in platforms) {
          final cookie = await widget.analysis.sessionFor(platform);
          if (!mounted) return;
          if (cookie.isEmpty || task?.needsLogin == true) {
            final ok = await showRoundtableDialog<bool>(
                context: context,
                barrierDismissible: false,
                builder: (_) => PlatformAuthorizationDialog(
                      platform: platform,
                      priorSession: cookie,
                      debugOnLoginPageLoaded:
                          CreatorRoundtablePage.debugOnLoginPageLoaded,
                    ));
            if (!mounted || ok != true) return;
          }
        }
      }
      if (task != null) {
        widget.analysis.retry(task);
        return;
      }
      final batch = widget.analysis.submit(parsed.links);
      widget.input.clear();
      setState(() {
        _filter = '';
        _current = widget.analysis.tasks.firstWhere((e) => e.batch == batch);
      });
    } on PlatformWebViewException catch (error) {
      _notice(error.message);
    } on XhsSessionCheckException catch (error) {
      _notice(error.message);
    } catch (_) {
      _notice('无法检查平台登录状态，请重新授权后再试。');
    } finally {
      if (mounted) setState(() => _authorizing = false);
    }
  }

  Future<void> _file(VideoTask t, {bool txt = false, VideoAudioTrack? audio}) async {
    final name =
        t.label.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ').characters.take(50).join().trim();
    final ext = txt
        ? 'txt'
        : audio == null
            ? 'mp4'
            : 'm4a';
    final suffix = audio == null ? '' : '-${audio.label}';
    try {
      final source = txt ? null : await widget.analysis.findVideo(t);
      if (!txt && source == null) {
        if (mounted) {
          setState(() {
            t.video = null;
            t.status = '原视频文件缺失，请重新获取';
          });
        }
        return;
      }
      if (!mounted) return;
      final dest = await getSaveLocation(
        suggestedName: '$name$suffix.$ext',
        acceptedTypeGroups: audio == null
            ? const []
            : const [
                XTypeGroup(
                    label: 'M4A 音频',
                    extensions: ['m4a'],
                    uniformTypeIdentifiers: ['public.mpeg-4-audio']),
              ],
      );
      if (dest == null || !mounted) return;
      if (txt) {
        await File(dest.path).writeAsString(
            t.cues.map((e) => '${creatorShortTimecode(e.startMs)}  ${e.text}').join('\n'));
      } else {
        File? file = source!;
        if (audio != null) {
          final hit = await VideoAudioExport().cached(source, audio);
          if (!mounted) return;
          file = hit ??
              await showRoundtableDialog<File>(
                context: context,
                barrierDismissible: false,
                builder: (_) => _AudioExportDialog(video: source, track: audio),
              );
          if (file == null || !mounted) return;
        }
        final target = File(dest.path);
        if (await target.exists() &&
            (await FileSystemEntity.identical(file.path, target.path) ||
                await FileSystemEntity.identical(source.path, target.path))) {
          _notice('请选择其他保存位置，避免覆盖源文件。');
          return;
        }
        await file.copy(dest.path);
      }
      _notice('${audio?.label ?? "文件"}已保存');
    } on CreatorWorkflowException catch (e) {
      _notice(e.message);
    } catch (_) {
      _notice('文件操作失败，请检查文件和保存位置。');
    }
  }

  String _date(int batch) {
    final d = DateTime.fromMicrosecondsSinceEpoch(batch);
    return d.toString().substring(0, 16);
  }

  String _summary(List<VideoTask> group) {
    final done = group.where((t) => t.complete).length;
    final music = group.where((t) => t.hasVideo && t.musicOnly && !t.busy).length;
    final pending = group.where((t) => t.busy).length;
    final failed =
        group.where((t) => !t.complete && !t.busy && !(t.hasVideo && t.musicOnly)).length;
    return [
      if (done > 0) '$done 份逐字稿',
      if (music > 0) '$music 条仅音乐',
      if (pending > 0) '$pending 条处理中',
      if (failed > 0) '$failed 条可重试',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: RoundtablePalette.canvas),
        Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
                height: 340,
                width: double.infinity,
                child: ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (r) => const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x55ffffff), Colors.transparent]).createShader(r),
                    child: Image.asset(ClientAssets.path('assets/images/studio_room.png'),
                        fit: BoxFit.cover, alignment: const Alignment(0, -.53))))),
        ListenableBuilder(
            listenable: widget.analysis,
            builder: (context, _) {
              final groups = <int, List<VideoTask>>{};
              for (final t in widget.analysis.tasks) {
                (groups[t.batch] ??= []).add(t);
              }
              final selected = _current;
              if (selected != null) {
                return _AnalysisResult(
                  group: groups[selected.batch]!,
                  task: selected,
                  analysis: widget.analysis,
                  analyze: widget.analyze,
                  covers: widget.analysis.covers,
                  retry: _authorizing ? null : () => _submit(selected),
                  download: () => _file(selected),
                  downloadAudio: (track) => _file(selected, audio: track),
                  export: () => _file(selected, txt: true),
                  notice: _notice,
                  onSelect: (task) => setState(() => _current = task),
                  onBack: (create) {
                    setState(() {
                      _current = null;
                      _filter = '';
                    });
                    if (create) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _linksFocus.requestFocus();
                      });
                    }
                  },
                );
              }
              final visible = groups.values.where((g) => g.any(_matches)).toList();
              return Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 860),
                      child:
                          ListView(padding: const EdgeInsets.fromLTRB(20, 36, 20, 28), children: [
                        const Icon(Icons.graphic_eq_rounded,
                            size: 48, color: RoundtablePalette.accent),
                        const SizedBox(height: 10),
                        const Text('视频解析',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 9),
                        const Text('粘贴链接，获取原片、逐字稿和互动数据，拆解视频创作方法',
                            textAlign: TextAlign.center, style: TextStyle(fontSize: 16)),
                        const SizedBox(height: 24),
                        Container(
                            decoration: roundtableCardDecoration(
                                radius: 22,
                                color: const Color(0xff26282c),
                                borderColor: const Color(0xff52746e)),
                            padding: const EdgeInsets.all(17),
                            child: Column(children: [
                              TextField(
                                  key: const ValueKey('video-links'),
                                  focusNode: _linksFocus,
                                  controller: widget.input,
                                  enabled: !_authorizing,
                                  maxLines: 4,
                                  style: const TextStyle(fontSize: 16, height: 1.55),
                                  decoration: const InputDecoration(
                                      isCollapsed: true,
                                      border: InputBorder.none,
                                      hintText: '粘贴抖音或小红书视频链接，支持多条链接和分享文案…',
                                      filled: false,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none)),
                              const SizedBox(height: 12),
                              Row(children: [
                                TextButton.icon(
                                    icon: const Icon(Icons.content_paste_rounded, size: 16),
                                    label: const Text('粘贴链接'),
                                    onPressed: () async {
                                      final data = await Clipboard.getData('text/plain');
                                      if (!mounted || data?.text == null) {
                                        return;
                                      }
                                      final input = widget.input;
                                      input.text = [
                                        if (input.text.isNotEmpty) input.text,
                                        data!.text!
                                      ].join('\n');
                                    }),
                                const SizedBox(width: 12),
                                Expanded(
                                    child: ValueListenableBuilder(
                                        valueListenable: widget.input,
                                        builder: (context, value, _) {
                                          final parsed = parseVideoLinks(value.text);
                                          return Text(
                                              value.text.trim().isEmpty
                                                  ? '仅保存在解析记录中，不添加博主，不参与蒸馏。'
                                                  : [
                                                      '已识别 ${parsed.links.length} 个视频',
                                                      if (parsed.duplicates > 0)
                                                        '去重 ${parsed.duplicates} 条',
                                                      if (parsed.skipped > 0)
                                                        '跳过 ${parsed.skipped} 条无效链接',
                                                    ].join(' · '),
                                              style: _sub);
                                        })),
                                FilledButton.icon(
                                    onPressed: _authorizing ? null : () => _submit(),
                                    icon: const Icon(Icons.graphic_eq, size: 18),
                                    label: const Text('开始解析')),
                              ])
                            ])),
                        const SizedBox(height: 32),
                        Row(children: [
                          const Expanded(
                              child: Text('解析记录',
                                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold))),
                          SizedBox(
                              width: 215,
                              child: TextField(
                                  onChanged: (v) =>
                                      setState(() => _filter = v.trim().toLowerCase()),
                                  decoration: const InputDecoration(
                                      isDense: true,
                                      hintText: '搜索标题或博主',
                                      prefixIcon: Icon(Icons.search, size: 18))))
                        ]),
                        const SizedBox(height: 12),
                        if (visible.isEmpty)
                          Padding(
                              padding: const EdgeInsets.all(30),
                              child: Text(_filter.isEmpty ? '解析后可以在这里找回视频和逐字稿' : '没有匹配的解析记录',
                                  textAlign: TextAlign.center, style: _sub)),
                        for (final g in visible) ...[_historyRow(g), const Divider()]
                      ])));
            })
      ]);
  Widget _historyRow(List<VideoTask> group) {
    final selected = group.firstWhere(
      (t) => _matches(t) && t.complete,
      orElse: () => group.firstWhere(_matches),
    );
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: _icon(selected),
      title: Text('${selected.label}${group.length > 1 ? "  等 ${group.length} 个视频" : ""}',
          maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('${_date(selected.batch)}   ·   ${_summary(group)}', style: _sub),
      trailing: const Text('查看结果  ›', style: _sub),
      onTap: () => setState(() => _current = selected),
    );
  }

  bool _matches(VideoTask t) => '${t.title} ${t.label} ${t.author}'.toLowerCase().contains(_filter);
  Widget _icon(VideoTask t) => Container(
      width: 42,
      height: 42,
      alignment: Alignment.center,
      decoration:
          roundtableCardDecoration(color: RoundtablePalette.soft, elevated: false, radius: 10),
      child: t.busy
          ? const CupertinoActivityIndicator()
          : Icon(
              t.musicOnly && t.hasVideo
                  ? Icons.music_note_outlined
                  : t.complete
                      ? Icons.play_circle_outline
                      : Icons.error_outline,
              color: t.complete
                  ? RoundtablePalette.accent
                  : t.musicOnly && t.hasVideo
                      ? RoundtablePalette.muted
                      : RoundtablePalette.warningDot));
}

const _analysisMuted = TextStyle(fontSize: 13, color: RoundtablePalette.muted);
final _analysisLink = TextButton.styleFrom(
  backgroundColor: Colors.transparent,
  foregroundColor: RoundtablePalette.secondary,
  padding: const EdgeInsets.symmetric(horizontal: 6),
  minimumSize: const Size(0, 32),
  side: BorderSide.none,
);

class _AnalysisResult extends StatefulWidget {
  const _AnalysisResult(
      {required this.task,
      required this.analysis,
      required this.analyze,
      required this.group,
      required this.covers,
      required this.onSelect,
      required this.onBack,
      required this.download,
      required this.downloadAudio,
      required this.export,
      required this.retry,
      required this.notice});
  final VideoTask task;
  final VideoAnalysis analysis;
  final VideoAnalyzer? analyze;
  final List<VideoTask> group;
  final VideoCovers covers;
  final ValueChanged<VideoTask> onSelect;
  final ValueChanged<bool> onBack;
  final VoidCallback download, export;
  final ValueChanged<VideoAudioTrack> downloadAudio;
  final VoidCallback? retry;
  final ValueChanged<String> notice;

  @override
  State<_AnalysisResult> createState() => _AnalysisResultState();
}

class _AnalysisResultState extends State<_AnalysisResult> {
  final _batchScroll = ScrollController();
  late NativePlaybackController _playback;
  AttachmentPreviewTarget? _target;
  bool _follow = true;
  bool _waiting = false;
  bool _waitingStats = false;
  int _tab = 0;

  void _scheduleLoad() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _waiting = task.busy;
      if (task.busy || !task.hasVideo) return;
      if (_tab == 2 && task.info.commentTime == null) {
        _comments();
      } else if (task.info.updated == null && task.link.startsWith('https://')) {
        widget.analysis.refreshStats(task);
      }
      if (_tab == 1 && task.info.breakdown == null && widget.analyze != null) {
        widget.analysis.analyzeVideo(task, widget.analyze!);
      }
    });
  }

  Future<void> _comments({bool more = false}) async {
    final t = task;
    if (t.info.loading.contains('stats')) {
      _waitingStats = true;
      return;
    }
    if (t.info.loading.contains('comments')) return;
    await widget.analysis.readComments(t, more: more);
    if (mounted &&
        t == task &&
        t.info.comments.isNotEmpty &&
        widget.analyze != null &&
        !t.info.errors.containsKey('comments') &&
        t.info.comments.length <= 100) {
      await widget.analysis.summarize(t, widget.analyze!);
    }
  }

  void _selectTab(int i) {
    if (i == _tab) return;
    _playback.clearRange();
    setState(() => _tab = i);
    _scheduleLoad();
  }

  double _stride = 0;
  VideoTask get task => widget.task;

  @override
  void initState() {
    super.initState();
    _playback = NativePlaybackController();
    _scheduleLoad();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _batchScroll.hasClients && task.index > 1) {
        _batchScroll
            .jumpTo(math.min(_stride * (task.index - 1), _batchScroll.position.maxScrollExtent));
      }
    });
  }

  @override
  void didUpdateWidget(_AnalysisResult oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_waitingStats && !task.info.loading.contains('stats')) {
      _waitingStats = false;
      if (_tab == 2) _scheduleLoad();
    }
    if (_waiting && !task.busy) {
      _waiting = false;
      _scheduleLoad();
    }
    if (oldWidget.task != task) {
      _playback.dispose();
      _playback = NativePlaybackController();
      _target = null;
      _scheduleLoad();
    }
    if (_target?.url != task.video?.uri.toString()) _target = null;
  }

  @override
  void dispose() {
    _batchScroll.dispose();
    _playback.dispose();
    super.dispose();
  }

  Future<void> _description() => showRoundtableDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
            title: Row(children: [
              const Expanded(child: Text('发布文案')),
              IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close, size: 18))
            ]),
            content: SizedBox(
                width: 470,
                child: SingleChildScrollView(
                    child: SelectableText(task.title,
                        style: const TextStyle(fontSize: 15, height: 1.75)))),
          ));

  Widget _video() {
    final file = task.video;
    if (file == null) {
      return ColoredBox(
          color: RoundtablePalette.inputFill,
          child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (task.busy)
              const CupertinoActivityIndicator()
            else
              const Icon(Icons.videocam_off_outlined, color: RoundtablePalette.muted),
            const SizedBox(height: 10),
            Text(task.status, style: _caption, textAlign: TextAlign.center),
            if (!task.busy) ...[const SizedBox(height: 10), _retryButton()],
          ])));
    }
    // Keep the same target object while the rest of the batch reports progress.
    _target ??= AttachmentPreviewTarget(
        url: file.uri.toString(), name: '${task.label}.mp4', mime: 'video/mp4');
    return NativeMediaPlayerPanel(
        key: ValueKey(task.key),
        target: _target!,
        playback: _playback,
        showHeader: false,
        onClose: () => widget.onBack(false));
  }

  Widget _retryButton() => OutlinedButton.icon(
      onPressed: widget.retry,
      icon: const Icon(Icons.refresh, size: 16),
      label: Text(task.needsLogin
          ? '登录后重试'
          : task.hasVideo
              ? '重新转写'
              : '重新获取'));

  Widget _details() => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(task.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Row(children: [
            roundtablePlatformIcon(task.platform, 16),
            const SizedBox(width: 6),
            Flexible(
                child: Text(task.author.isEmpty
                    ? task.platform.label
                    : '${task.platform.label}  ·  ${task.author}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: _analysisMuted)),
            if ((task.info.published ?? 0) > 0 && MediaQuery.sizeOf(context).width > 1000)
              Text(' · ${_recordDate(task.info.published! * 1000)}', style: _analysisMuted),
            if (task.title.isNotEmpty) ...[
              const SizedBox(width: 8),
              const SizedBox(height: 12, child: VerticalDivider()),
              TextButton(
                  onPressed: _description,
                  style: _analysisLink,
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('发布文案'),
                    SizedBox(width: 4),
                    Icon(Icons.keyboard_arrow_down, size: 16)
                  ])),
            ],
          ]),
        ])),
        if (task.hasVideo) ...[
          const SizedBox(width: 10),
          _DownloadButton(onVideo: widget.download, onAudio: widget.downloadAudio),
        ],
      ]);

  void _page(int direction) {
    final position = _batchScroll.position;
    _batchScroll.animateTo(
        (_batchScroll.offset + direction * _stride * 3).clamp(0.0, position.maxScrollExtent),
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut);
  }

  Widget _batch(double width, bool compact) {
    final group = widget.group;
    final itemWidth = (width - 24) / 3;
    _stride = itemWidth + 12;
    final coverHeight = math.min(compact ? 78.0 : 118.0, itemWidth * 9 / 16);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Divider(height: 1),
      SizedBox(
          height: compact ? 42 : 54,
          child: Row(children: [
            const Text('本批视频', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            const SizedBox(width: 10),
            Text('${task.index + 1} / ${group.length}', style: _analysisMuted),
            const Spacer(),
            if (group.length > 3)
              for (final direction in [-1, 1])
                IconButton(
                    tooltip: direction < 0 ? '上一组' : '下一组',
                    icon: Icon(
                        direction < 0 ? CupertinoIcons.chevron_left : CupertinoIcons.chevron_right,
                        size: 16),
                    onPressed: () => _page(direction)),
          ])),
      SizedBox(
          height: coverHeight + 62,
          child: ListView.separated(
              controller: _batchScroll,
              scrollDirection: Axis.horizontal,
              itemCount: group.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final item = group[index];
                final selected = item == task;
                final file = item.video;
                final status = item.busy
                    ? item.status
                    : !item.hasVideo
                        ? '待重新获取'
                        : item.musicOnly
                            ? '仅音乐'
                            : !item.complete
                                ? '转写失败'
                                : '有逐字稿';
                return SizedBox(
                    width: itemWidth,
                    child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          key: ValueKey('video-switch-${item.index}'),
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => widget.onSelect(item),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Container(
                                width: itemWidth,
                                height: coverHeight,
                                clipBehavior: Clip.antiAlias,
                                decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10),
                                    color: RoundtablePalette.surface),
                                foregroundDecoration: selected
                                    ? BoxDecoration(
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: _mint, width: 2))
                                    : null,
                                child: FutureBuilder<VideoCover?>(
                                    key: ValueKey(file?.path ?? item.key),
                                    future: file == null ? null : widget.covers.load(file),
                                    builder: (context, snapshot) {
                                      final cover = snapshot.data;
                                      if (cover == null) {
                                        return Center(
                                            child: item.busy ||
                                                    snapshot.connectionState ==
                                                        ConnectionState.waiting
                                                ? const CupertinoActivityIndicator()
                                                : const Icon(Icons.movie_outlined,
                                                    color: RoundtablePalette.muted));
                                      }
                                      return Stack(fit: StackFit.expand, children: [
                                        Image.memory(cover.jpeg, fit: BoxFit.cover),
                                        if (cover.duration != null)
                                          Positioned(
                                              bottom: 6,
                                              right: 6,
                                              child: Container(
                                                  decoration: BoxDecoration(
                                                      color: Color(0xb8000000),
                                                      borderRadius: BorderRadius.circular(5)),
                                                  padding: const EdgeInsets.symmetric(
                                                      horizontal: 5, vertical: 2),
                                                  child: Text(
                                                      creatorShortTimecode(
                                                          cover.duration!.inMilliseconds),
                                                      style: const TextStyle(
                                                          fontSize: 11, color: Colors.white)))),
                                      ]);
                                    })),
                            const SizedBox(height: 8),
                            Text(item.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: selected ? _mint : RoundtablePalette.ink)),
                            const SizedBox(height: 4),
                            Row(children: [
                              if (!item.busy) ...[
                                Icon(item.musicOnly && item.hasVideo
                                    ? Icons.music_note_rounded
                                    : item.complete ? Icons.subtitles_outlined : Icons.error_outline,
                                    size: 14, color: selected ? _mint : RoundtablePalette.muted),
                                const SizedBox(width: 4),
                              ],
                              Expanded(
                                  child: Text(status,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: selected ? _mint : RoundtablePalette.muted))),
                            ]),
                          ]),
                        )));
              })),
    ]);
  }

  Widget _emptyTranscript() {
    final music = task.musicOnly;
    final error = task.promptEcho;
    return Center(
        child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (task.busy)
                const CupertinoActivityIndicator()
              else
                Icon(music ? CupertinoIcons.music_note_2 : Icons.info_outline,
                    size: 24, color: RoundtablePalette.muted),
              const SizedBox(height: 12),
              Text(
                  task.busy
                      ? task.status
                      : !task.hasVideo
                          ? '等待获取原视频'
                          : error
                              ? '逐字稿转写异常'
                              : task.status,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
              if (!task.busy && task.hasVideo) ...[
                const SizedBox(height: 8),
                Text(
                    error
                        ? '只返回了转写提示词，未生成有效逐字稿。'
                        : music
                            ? '没有检测到人声，无需转写。可播放原视频，或在下载菜单中导出音频。'
                            : '已保留原视频，可以单独重试转写。',
                    style: _analysisMuted,
                    textAlign: TextAlign.center),
                if (!music) ...[
                  const SizedBox(height: 16),
                  _retryButton(),
                ],
              ],
            ])));
  }

  Widget _right() => Container(
        decoration:
            roundtableCardDecoration(radius: 16, elevated: false, borderColor: Colors.white10),
        child: Column(children: [
          SizedBox(
              height: 54,
              child: Row(children: [
                for (final (i, name) in ['逐字稿', '爆款拆解', '评论洞察'].indexed)
                  Expanded(
                      child: InkWell(
                          onTap: () => _selectTab(i),
                          child: Container(
                              decoration: BoxDecoration(
                                  border: Border(
                                      bottom: BorderSide(
                                          width: 2,
                                          color: _tab == i ? _mint : Colors.transparent))),
                              alignment: Alignment.center,
                              child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                                    Icon(
                                        [
                                          Icons.notes,
                                          Icons.auto_awesome_outlined,
                                          Icons.forum_outlined
                                        ][i],
                                        size: 16,
                                        color: i == _tab ? _mint : _recordInk),
                                    const SizedBox(width: 6),
                                    Text(name,
                                        style: TextStyle(
                                            color: i == _tab ? _mint : _recordInk,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600))
                                  ])))))
              ])),
          const Divider(height: 1, color: Colors.white10),
          if (_tab != 0)
            Expanded(
                child: task.busy
                    ? Center(child: Text(task.status, style: _caption))
                    : _InsightPanel(
                        key: ValueKey((task.key, _tab)),
                        task: task,
                        analysis: widget.analysis,
                        analyze: widget.analyze,
                        playback: _playback,
                        comments: _tab == 2,
                        loadComments: _comments,
                        notice: widget.notice))
          else ...[
            if (task.cues.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(
                      height: 46,
                      child: Row(children: [
                        const Spacer(),
                        if (task.cues.isNotEmpty) ...[
                          TextButton.icon(
                              style: _analysisLink,
                              onPressed: () async {
                                await Clipboard.setData(ClipboardData(text: task.text));
                                if (mounted) widget.notice('已复制逐字稿');
                              },
                              icon: const Icon(Icons.copy_outlined, size: 15),
                              label: const Text('复制全文')),
                          const SizedBox(width: 6),
                          TextButton.icon(
                              style: _analysisLink,
                              onPressed: widget.export,
                              icon: const Icon(CupertinoIcons.doc_text, size: 16),
                              label: const Text('导出 TXT')),
                        ],
                      ]))),
            const Divider(height: 1, indent: 16, endIndent: 16),
            Expanded(
                child: task.cues.isEmpty
                    ? _emptyTranscript()
                    : _TimedTranscript(
                        key: ValueKey(task.key),
                        cues: task.cues,
                        playback: _playback,
                        follow: _follow,
                        canPlay: task.hasVideo,
                        notice: widget.notice)),
            if (task.hasVideo && task.cues.isNotEmpty) ...[
              const Divider(height: 1),
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(
                      height: 48,
                      child: Row(children: [
                        const Icon(Icons.ads_click, size: 15, color: RoundtablePalette.muted),
                        const SizedBox(width: 6),
                        const Expanded(child: Text('点句子跳转播放', style: _analysisMuted)),
                        const Text('跟随播放', style: _caption),
                        const SizedBox(width: 8),
                        CupertinoSwitch(
                            activeTrackColor: _mint,
                            thumbColor: RoundtablePalette.canvas,
                            value: _follow,
                            onChanged: (value) => setState(() => _follow = value)),
                      ]))),
            ],
          ]
        ]),
      );

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: RoundtablePalette.canvas,
        child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            child: Column(children: [
              SizedBox(
                  height: 64,
                  child: Row(children: [
                    TextButton.icon(
                        onPressed: () => widget.onBack(false),
                        style: _analysisLink,
                        icon: const Icon(Icons.arrow_back, size: 16),
                        label: const Text('解析记录')),
                    const SizedBox(height: 16, child: VerticalDivider(width: 24)),
                    const Text('本次解析', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    const SizedBox(width: 10),
                    Text('${widget.group.length} 条视频', style: _analysisMuted),
                    const Spacer(),
                    FilledButton.icon(
                        onPressed: () => widget.onBack(true),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('新建解析')),
                  ])),
              Expanded(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(
                    flex: 55,
                    child: LayoutBuilder(builder: (context, box) {
                      final compact = box.maxHeight < 560;
                      final multi = widget.group.length > 1;
                      final room = box.maxHeight - (multi ? (compact ? 292.0 : 357.0) : 135.0);
                      return SingleChildScrollView(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        SizedBox(
                            height: math.min(
                                box.maxWidth * 9 / 16, math.max(compact ? 150.0 : 200.0, room)),
                            child: ClipRRect(
                                borderRadius: BorderRadius.circular(14), child: _video())),
                        SizedBox(height: compact ? 12 : 18),
                        _details(),
                        if (task.hasVideo)
                          _VideoStats(task.info, () => _selectTab(2),
                              () => widget.analysis.refreshStats(task)),
                        if (multi) ...[
                          SizedBox(height: compact ? 10 : 20),
                          _batch(box.maxWidth, compact)
                        ],
                      ]));
                    })),
                const SizedBox(width: 24),
                Expanded(flex: 45, child: _right()),
              ])),
            ])),
      );
}

class _TimedTranscript extends StatefulWidget {
  const _TimedTranscript(
      {super.key,
      required this.cues,
      required this.playback,
      required this.follow,
      required this.canPlay,
      required this.notice});
  final List<CreatorSubtitle> cues;
  final NativePlaybackController playback;
  final bool follow, canPlay;
  final ValueChanged<String> notice;
  @override
  State<_TimedTranscript> createState() => _TimedTranscriptState();
}

class _TimedTranscriptState extends State<_TimedTranscript> {
  final _scroll = ScrollController();
  final _activeKey = GlobalKey();
  int _active = -1;

  @override
  void initState() {
    super.initState();
    widget.playback.addListener(_tick);
    _active = _currentIndex();
    if (widget.follow) _reveal();
  }

  @override
  void didUpdateWidget(_TimedTranscript oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.cues != oldWidget.cues ||
        widget.canPlay != oldWidget.canPlay ||
        widget.follow != oldWidget.follow) {
      _active = _currentIndex();
      if (widget.follow) _reveal();
    }
  }

  @override
  void dispose() {
    widget.playback.removeListener(_tick);
    _scroll.dispose();
    super.dispose();
  }

  int _currentIndex() {
    if (!widget.canPlay) return -1;
    final ms = widget.playback.value.inMilliseconds;
    final cues = widget.cues;
    var lo = 0, hi = cues.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (cues[mid].startMs <= ms) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo > 0 && ms < cues[lo - 1].endMs ? lo - 1 : -1;
  }

  void _tick() {
    final next = _currentIndex();
    if (next == _active) return;
    setState(() => _active = next);
    if (widget.follow) _reveal();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.follow || !_scroll.hasClients) return;
      final row = _activeKey.currentContext?.findRenderObject();
      if (row is! RenderBox || !row.attached) return;
      final viewport = _scroll.position.context.storageContext.findRenderObject();
      if (viewport is! RenderBox) return;
      final top = row.localToGlobal(Offset.zero).dy - viewport.localToGlobal(Offset.zero).dy;
      if (top >= 0 && top + row.size.height <= _scroll.position.viewportDimension) {
        return;
      }
      _scroll.position.ensureVisible(row,
          alignment: .3, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
    });
  }

  Future<void> _seek(CreatorSubtitle cue) async {
    try {
      await widget.playback.seekAndPlay(Duration(milliseconds: cue.startMs));
    } catch (_) {
      if (mounted) widget.notice('无法跳转，请检查原视频。');
    }
  }

  @override
  Widget build(BuildContext context) => SelectionArea(
      child: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.all(10),
          child: Column(children: [
            for (final (i, cue) in widget.cues.indexed)
              Material(
                  key: i == _active ? _activeKey : null,
                  color: i == _active ? RoundtablePalette.soft : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    key: ValueKey('video-cue-$i'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: widget.canPlay ? () => _seek(cue) : null,
                    child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          SizedBox(
                              width: widget.cues.last.startMs >= 3600000 ? 78 : 56,
                              child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerRight,
                                  child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                                    if (i == _active) ...[
                                      const Icon(Icons.graphic_eq, size: 14, color: _mint),
                                      const SizedBox(width: 4)
                                    ],
                                    Text(creatorShortTimecode(cue.startMs),
                                        style: TextStyle(
                                            fontSize: 12,
                                            height: 2,
                                            color: i == _active ? _mint : RoundtablePalette.muted,
                                            fontFeatures: const [FontFeature.tabularFigures()])),
                                  ]))),
                          const SizedBox(width: 13),
                          Expanded(
                              child: Text(cue.text,
                                  style: TextStyle(
                                      fontSize: 15,
                                      height: 1.7,
                                      color: i == _active
                                          ? RoundtablePalette.userBubbleInk
                                          : const Color(0xffe2e1e6)))),
                        ])),
                  )),
          ])));
}

class _DownloadButton extends StatelessWidget {
  const _DownloadButton({required this.onVideo, required this.onAudio});
  final VoidCallback onVideo;
  final ValueChanged<VideoAudioTrack> onAudio;

  @override
  Widget build(BuildContext context) => Material(
        color: RoundtablePalette.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: RoundtablePalette.inputBorder),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          InkWell(
            onTap: onVideo,
            child: const SizedBox(
                height: 36,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(CupertinoIcons.arrow_down_to_line, size: 15),
                    SizedBox(width: 7),
                    Text('下载视频', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  ]),
                )),
          ),
          const SizedBox(
              height: 18, child: VerticalDivider(width: 1, color: RoundtablePalette.inputBorder)),
          PopupMenuButton<VideoAudioTrack>(
            key: const ValueKey('video-download-audio'),
            tooltip: '下载视频原声、背景音乐或纯人声',
            position: PopupMenuPosition.under,
            offset: const Offset(0, 6),
            color: RoundtablePalette.surface,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: RoundtablePalette.line)),
            onSelected: onAudio,
            itemBuilder: (_) => [
              for (final track in VideoAudioTrack.values)
                PopupMenuItem(
                  value: track,
                  height: 48,
                  child: Row(children: [
                    Icon(
                        switch (track) {
                          VideoAudioTrack.original => Icons.graphic_eq,
                          VideoAudioTrack.music => Icons.music_note_outlined,
                          VideoAudioTrack.voice => Icons.mic_none_rounded,
                        },
                        size: 18,
                        color: RoundtablePalette.secondary),
                    const SizedBox(width: 10),
                    Text('下载${track.label}',
                        style: const TextStyle(fontSize: 14, color: RoundtablePalette.ink)),
                    const Spacer(),
                    const SizedBox(width: 16),
                    Text(track == VideoAudioTrack.original ? 'M4A' : 'AI 分离',
                        style: _analysisMuted),
                  ]),
                ),
            ],
            child: const SizedBox(
                width: 33, height: 36, child: Icon(Icons.keyboard_arrow_down, size: 18)),
          )
        ]),
      );
}

class _AudioExportDialog extends StatefulWidget {
  const _AudioExportDialog({required this.video, required this.track});
  final File video;
  final VideoAudioTrack track;
  @override
  State<_AudioExportDialog> createState() => _AudioExportDialogState();
}

class _AudioExportDialogState extends State<_AudioExportDialog> {
  final _job = VideoAudioExport();
  String _status = '正在准备音频…';
  bool _failed = false;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _export();
  }

  Future<void> _export() async {
    try {
      final result = await _job.extract(widget.video, widget.track, (message) {
        if (mounted && !_closed) setState(() => _status = message);
      });
      if (mounted && !_closed) {
        _closed = true;
        Navigator.pop(context, result);
      }
    } catch (e) {
      if (!mounted || _closed) return;
      setState(() {
        _failed = true;
        _status = e is CreatorWorkflowException ? e.message : '音频导出失败，请检查磁盘空间和文件权限。';
      });
    }
  }

  @override
  void dispose() {
    _job.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final percent = RegExp(r'(\d+)%$').firstMatch(_status);
    return AlertDialog(
      title: Text('下载${widget.track.label}',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
      content: SizedBox(
          width: 350,
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_status, style: const TextStyle(fontSize: 14)),
                if (!_failed) ...[
                  const SizedBox(height: 16),
                  LinearProgressIndicator(
                      value: percent == null ? null : int.parse(percent[1]!) / 100,
                      color: RoundtablePalette.accent,
                      backgroundColor: RoundtablePalette.line,
                      borderRadius: BorderRadius.circular(3)),
                  const SizedBox(height: 12),
                  Text(
                      widget.track == VideoAudioTrack.original
                          ? '保存为 M4A 音频，包含原视频中的全部声音。'
                          : '在本机分离，完成后背景音乐和人声均可直接下载。',
                      style: _analysisMuted)
                ]
              ])),
      actions: [
        OutlinedButton(
            onPressed: () {
              _closed = true;
              _job.cancel();
              Navigator.pop(context);
            },
            child: Text(_failed ? '关闭' : '取消')),
      ],
    );
  }
}
