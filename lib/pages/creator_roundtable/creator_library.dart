part of 'creator_roundtable_page.dart';

Widget _workCover(Widget image, Object? duration) => ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: SizedBox(
        width: 53,
        height: 65,
        child: Stack(
          fit: StackFit.expand,
          children: [
            FittedBox(fit: BoxFit.cover, child: image),
            if (duration is int && duration > 0)
              Positioned(
                right: 2,
                bottom: 2,
                child: Container(
                  color: Colors.black54,
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Text(
                    creatorShortTimecode(duration),
                    style: const TextStyle(fontSize: 10, color: Colors.white),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

extension _CreatorLibrary on _CreatorRoundtablePageState {
  Widget _library(
    LocalRow creator,
    List<LocalRow> works,
    LocalWorkspaceStore store,
    String? model,
    String back,
  ) {
    final id = creator['id'] as String;
    final news = _updates[id]?.works.length ?? 0;
    final assets = _creatorDetailTab == 1;

    final width = MediaQuery.sizeOf(context).width;
    final slim = width < 940;
    final tiny = width < 780;
    final query = _workSearch.text.trim().toLowerCase();
    final filtered = (_oldest ? works.reversed : works)
        .where((w) => '${w['title']}'.toLowerCase().contains(query))
        .toList();
    // Keep the previous selection for clearing the search, never for an unrelated result.
    final current = filtered.where((w) => w['id'] == _selectedWork).firstOrNull ??
        (query.isNotEmpty
            ? filtered.firstOrNull
            : works.where((w) =>
                (w['transcript'] as String? ?? '').trim().isNotEmpty &&
                creatorArchivedMediaName(_creatorWorkMetadata(w)) != null).firstOrNull ??
                works.firstOrNull);
    final header = Container(
      height: slim ? 67 : 78,
      decoration: const BoxDecoration(
        color: Color(0xff191b1f),
        border: Border(bottom: BorderSide(color: Colors.white10)),
      ),
      padding: EdgeInsets.only(left: Platform.isMacOS ? 80 : 12, right: 14),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                IconButton(
                  tooltip: back,
                  icon: const Icon(Icons.arrow_back, size: 19),
                  onPressed: () => _redraw(() {
                    _tab = 0;
                    _creatorDetailTab = 0;
                  }),
                ),
                if (!tiny) ...[
                  const SizedBox(width: 10),
                  roundtableCreatorAvatar(creator, slim ? 32 : 39),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${creator['name']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (CreatorPlatform.isSupportedChannel(
                          creator['channel']))
                        Builder(builder: (_) {
                          final platform = CreatorPlatform.fromChannel(
                              creator['channel'] as String?);
                          return Row(
                            children: [
                              roundtablePlatformIcon(platform, 14),
                              Text(
                                '  ${platform.label}',
                                style: const TextStyle(
                                    fontSize: 11, color: _recordInk),
                              ),
                            ],
                          );
                        }),
                    ],
                  ),
                ),
              ],
            ),
          ),
          for (final (i, label) in ['博主作品', '知识资产'].indexed)
            InkWell(
              onTap: () => _redraw(() => _creatorDetailTab = i),
              child: Container(
                width: tiny ? 82 : 115,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: i == _creatorDetailTab ? _mint : Colors.transparent,
                      width: 3,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (!tiny) ...[
                      Icon(
                        i == 0 ? Icons.movie_outlined : Icons.hub_outlined,
                        size: 17,
                        color: i == _creatorDetailTab ? Colors.white : _recordInk,
                      ),
                      const SizedBox(width: 8),
                    ],
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: i == _creatorDetailTab ? Colors.white : _recordInk,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (CreatorPlatform.isSupportedChannel(creator['channel']))
                  Flexible(
                    child: FutureBuilder<_CreatorRailJobs>(
                      future: _readCreatorRailJobs(store, id),
                      builder: (_, state) {
                        final running = _syncActive(creator);
                        final paused = !running && _isSyncPaused(state.data?.pendingImport);
                        final pending = state.data?.pendingImport != null ||
                            state.data?.pendingSync != null ||
                            _syncFailures.containsKey(id);
                        return OutlinedButton(
                          key: const ValueKey('library-sync'),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: const Color(0xff203630),
                            foregroundColor: _mint,
                            side: const BorderSide(color: Color(0xff386657)),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            minimumSize: const Size(0, 38),
                          ),
                          onPressed: () => _showLibrarySync(
                            context,
                            _SyncSheet(this, creator, works, store, model, state.data),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (running)
                                  const _SyncWave(color: _mint)
                                else
                                  Icon(paused ? Icons.pause_circle_outline : Icons.sync, size: 17),
                                const SizedBox(width: 7),
                                Text(running ? '同步中' : paused ? '同步已暂停' : '同步作品'),
                                if (running || paused)
                                  const Icon(Icons.keyboard_arrow_down, size: 17)
                                else if (pending || news > 0)
                                  Container(
                                    margin: const EdgeInsets.only(left: 8),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _mint,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      pending ? '待继续' : '$news 条待同步',
                                      style: const TextStyle(
                                        color: Color(0xff12322b),
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    return ColoredBox(
      color: const Color(0xff15161a),
      child: Column(
        children: [
          header,
          if (assets)
            Expanded(
              child: _knowledge(
                store,
                [creator],
                model,
                scopedCreator: creator,
              ),
            )
          else ...[
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: tiny
                        ? 202
                        : slim
                            ? 234
                            : 270,
                    decoration: const BoxDecoration(
                      color: Color(0xff191a1e),
                      border: Border(right: BorderSide(color: Colors.white10)),
                    ),
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
                          child: Row(
                            children: [
                              const Text(
                                '作品',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text('  ${filtered.length}', style: _caption),
                              const Spacer(),
                              TextButton(
                                onPressed: () => _redraw(() => _oldest = !_oldest),
                                child: Text(
                                  _oldest ? '↑ 最早发布' : '↓ 最新发布',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: _recordInk,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: TextField(
                            key: const ValueKey('library-search'),
                            controller: _workSearch,
                            onChanged: (_) => _redraw(() {}),
                            style: _caption,
                            decoration: InputDecoration(
                              suffixIcon: _workSearch.text.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: '清除作品搜索',
                                      onPressed: () => _redraw(_workSearch.clear),
                                      icon: const Icon(Icons.close, size: 16),
                                    ),
                              isDense: true,
                              filled: true,
                              fillColor: _shelf,
                              hintText: '搜索作品',
                              prefixIcon: const Icon(Icons.search, size: 16),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Expanded(
                          child: filtered.isEmpty
                              ? Center(
                                  child: Text(
                                    works.isEmpty ? '暂无作品' : '没有匹配的作品',
                                    style: _caption,
                                  ),
                                )
                              : ListView.builder(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                  ),
                                  itemCount: filtered.length,
                                  itemBuilder: (_, i) {
                                    final w = filtered[i];
                                    final active = current?['id'] == w['id'];
                                    final meta = _creatorWorkMetadata(w);
                                    return Material(
                                      color: active ? const Color(0xff243331) : Colors.transparent,
                                      borderRadius: BorderRadius.circular(10),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(10),
                                        onTap: () => _redraw(() {
                                          _selectedWork = w['id'] as String?;
                                          _playingWork = null;
                                        }),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 10,
                                            horizontal: 9,
                                          ),
                                          child: Row(
                                            children: [
                                              _workCover(
                                                _workThumbnail(w),
                                                meta['duration_ms'],
                                              ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      '${w['title']}',
                                                      style: TextStyle(
                                                        fontSize: 13,
                                                        fontWeight: FontWeight.w600,
                                                        color: active ? _mint : Colors.white,
                                                      ),
                                                      maxLines: 2,
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                    const SizedBox(height: 6),
                                                    Text(
                                                      _recordDate(
                                                        w['published_at'] as int? ?? 0,
                                                      ),
                                                      style: const TextStyle(
                                                        fontSize: 11,
                                                        color: _recordInk,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: current == null
                        ? Center(
                            child: Text(
                              works.isEmpty ? '尚无已同步的作品' : '换个关键词，或清除搜索查看全部作品',
                              style: _caption,
                            ),
                          )
                        : _libraryDetail(current, store, creator, model),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _libraryDetail(LocalRow w, LocalWorkspaceStore store, LocalRow creator, String? model) {
    final meta = _creatorWorkMetadata(w);
    final media = creatorArchivedMediaName(meta);
    if (_workType(w) != '视频') {
      return SingleChildScrollView(
        key: ValueKey(w['id']),
        child: _workDetail(w, store),
      );
    }
    final disabled = _importingSubtitles || _syncActive(creator);
    final id = creator['id'] as String;
    void transcribeOriginal() => _importSubtitles(store, w, media: true, archivedMedia: media);
    return _LibraryVideo(
      key: ValueKey((w['id'], media, w['updated'], w['source_version'])),
      store: store,
      creatorId: id,
      progress: _progressForWork(w),
      updating: _expertCancels.containsKey(id),
      updateKnowledge: disabled ? null : () => _updateAfterReview(store, creator, model),
      canConfigure: model == null,
      review: disabled ? null : (cues, text, playback) => _reviewTranscript(store, w, cues, text, playback),
      retranscribe: disabled || media == null ? null : transcribeOriginal,
      work: w,
      metadata: meta,
      media: media,
      read: _mediaFile,
      notice: _showNotice,
      cover: media == null ? FittedBox(fit: BoxFit.cover, child: _workThumbnail(w)) : null,
      archive: disabled ? null : () => _archiveWorkMedia(store, w),
      tools: (canRetranscribe) => PopupMenuButton<String>(
        tooltip: '更多操作',
        enabled: !disabled,
        onSelected: (v) {
          if (v == 'retranscribe') {
            transcribeOriginal();
          } else if (v == 'archive') {
            _archiveWorkMedia(store, w);
          } else {
            _importSubtitles(
              store,
              w,
              media: v != 'sub',
            );
          }
        },
        itemBuilder: (_) => [
          if (canRetranscribe)
            const PopupMenuItem(value: 'retranscribe', child: Text('重新转写')),
          const PopupMenuItem(value: 'sub', child: Text('导入字幕')),
          const PopupMenuItem(value: 'local', child: Text('转写本地音视频')),
          const PopupMenuDivider(),
          PopupMenuItem(
            value: 'archive',
            child: Text(media == null ? '归档本地音视频' : '更换归档媒体'),
          ),
        ],
        child: const Padding(
          padding: EdgeInsets.all(9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('更多操作', style: _caption),
              SizedBox(width: 4),
              Icon(Icons.expand_more, size: 16, color: RoundtablePalette.secondary),
            ],
          ),
        ),
      ),
    );
  }
}

class _LibraryVideo extends StatefulWidget {
  const _LibraryVideo({
    super.key,
    required this.work,
    required this.metadata,
    required this.media,
    required this.read,
    required this.cover,
    required this.archive,
    required this.tools,
    required this.store,
    required this.creatorId,
    required this.progress,
    required this.updating,
    required this.canConfigure,
    required this.updateKnowledge,
    required this.review,
    required this.retranscribe,
    required this.notice,
  });
  final LocalRow work;
  final Map metadata;
  final String? media;
  final Widget? cover;
  final VoidCallback? archive;
  final Future<File> Function(String) read;
  final Widget Function(bool canRetranscribe) tools;
  final LocalWorkspaceStore store;
  final String creatorId;
  final String? progress;
  final bool updating, canConfigure;
  final VoidCallback? updateKnowledge, retranscribe;
  final void Function(List<CreatorSubtitle>, String, NativePlaybackController?)? review;
  final ValueChanged<String> notice;
  @override
  State<_LibraryVideo> createState() => _LibraryVideoState();
}

class _LibraryVideoState extends State<_LibraryVideo> {
  final playback = NativePlaybackController();
  late final file = widget.read(widget.media!);
  late final target = widget.media == null
      ? null
      : file.then(
          (f) => f.existsSync()
              ? AttachmentPreviewTarget(
                  url: f.uri.toString(),
                  name: widget.media!,
                  mime: widget.media!.endsWith('.mov') ? 'video/quicktime' : 'video/mp4',
                )
              : null,
        );
  late final _storedCues = <CreatorSubtitle>[
    for (final c in (widget.metadata['transcript_cues'] as List? ?? []).whereType<Map>())
      if (c['start_ms'] is int && c['text'] is String)
        (
          startMs: c['start_ms'] as int,
          endMs: c['end_ms'] as int? ?? (c['start_ms'] as int) + 5000,
          text: c['text'] as String,
        ),
  ];
  // Retranscribed text can include timecodes. Check the actual cue text first.
  late final _storedText = widget.work['transcript'] as String? ?? '';
  late final _musicOnly = widget.metadata['transcript_source'] == 'local_asr' &&
      (_storedCues.isNotEmpty
          ? _storedCues.every((c) => isCreatorMusicMarker(c.text))
          : isCreatorMusicMarker(_storedText));
  late final cues = _musicOnly ? const <CreatorSubtitle>[] : _storedCues;
  late final text = _musicOnly
      ? ''
      : _storedText.trim().isNotEmpty
          ? _storedText
          : cues.map((c) => c.text).join('\n');
  late Future<bool> needsUpdate = _checkVersion();

  Future<bool> _checkVersion() async {
    if (cues.isEmpty || widget.work['source_version'] == null) return false;
    final expert = await widget.store.latestCreatorExpert(widget.creatorId);
    if (expert == null) return widget.metadata['transcript_source'] == 'manual_review';
    final refs = jsonDecode(expert['evidence'] as String? ?? '[]') as List;
    return !refs.whereType<Map>().any((ref) =>
      ref['work_id'] == widget.work['id'] && ref['source_version'] == widget.work['source_version']);
  }

  @override
  void didUpdateWidget(_LibraryVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.updating && !widget.updating) needsUpdate = _checkVersion();
  }

  bool searching = false;
  String query = '';
  @override
  void dispose() {
    playback.dispose();
    super.dispose();
  }

  Future<void> save(bool txt) async {
    try {
      final ext = txt ? 'txt' : widget.media!.split('.').last;
      final name = '${widget.work['title']}'
          .replaceAll(RegExp(r'[\\/:*?"<>|\r\n]'), ' ')
          .characters
          .take(45);
      final dst = await getSaveLocation(suggestedName: '$name.$ext');
      if (dst == null) return;
      if (txt) {
        await File(dst.path).writeAsString(text);
      } else {
        await (await file).copy(dst.path);
      }
      if (mounted) widget.notice('已保存到 ${dst.path}');
    } catch (_) {
      if (mounted) widget.notice('保存失败，请检查文件及存储位置。');
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: target,
        builder: _content,
      );

  String? get _source => switch (widget.metadata['transcript_source']) {
    'manual_review' => '已人工校对',
    'local_asr' => '自动转写',
    'embedded_subtitle' => '内嵌字幕',
    'local_subtitle' => '导入字幕',
    'platform_subtitle' => '平台字幕',
    _ => null,
  };

  void _closeSearch() => setState(() {
    searching = false;
    query = '';
  });

  Widget _transcriptHeader(bool hasMedia) {
    if (searching) {
      return CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _closeSearch},
        child: TextField(
          autofocus: true,
          decoration: InputDecoration(
            hintText: '搜索逐字稿',
            isDense: true,
            prefixIcon: const Icon(Icons.search, size: 17),
            suffixIcon: IconButton(
              tooltip: '关闭搜索',
              onPressed: _closeSearch,
              icon: const Icon(Icons.close, size: 16),
            ),
          ),
          onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
        ),
      );
    }
    const iconStyle = ButtonStyle(
      foregroundColor: WidgetStatePropertyAll(RoundtablePalette.secondary),
      minimumSize: WidgetStatePropertyAll(Size.square(34)),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return Row(
      children: [
        const Expanded(
          child: Text('逐字稿', maxLines: 1, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        ),
        if (text.isNotEmpty) ...[
          IconButton(
            style: iconStyle,
            tooltip: '搜索逐字稿',
            onPressed: () => setState(() => searching = true),
            icon: const Icon(Icons.search, size: 18),
          ),
          IconButton(
            style: iconStyle,
            tooltip: '复制全文',
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (mounted) widget.notice('已复制逐字稿');
            },
            icon: const Icon(Icons.copy_outlined, size: 16),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            style: roundtableSecondaryButtonStyle(minHeight: 30),
            onPressed: widget.review == null
                ? null
                : () => widget.review!(cues, text, hasMedia ? playback : null),
            child: const Text('校对'),
          ),
        ] else if (!_musicOnly && hasMedia && widget.progress == null)
          OutlinedButton(
            style: roundtableSecondaryButtonStyle(minHeight: 30),
            onPressed: widget.retranscribe,
            child: const Text('转写原片'),
          ),
      ],
    );
  }

  Widget _content(BuildContext context, AsyncSnapshot<AttachmentPreviewTarget?> s) {
    final missing = widget.media != null && s.connectionState == ConnectionState.done && !s.hasData;
    final w = widget.work;
    final title = '${w['title']}';
    final matches = cues.where((c) => c.text.toLowerCase().contains(query)).toList();
    final slim = MediaQuery.sizeOf(context).width < 960;
    return Padding(
      padding: EdgeInsets.fromLTRB(slim ? 14 : 26, 18, slim ? 14 : 26, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title.split(RegExp(r'[#\n]')).first.trim().isEmpty
                          ? title
                          : title.split(RegExp(r'[#\n]')).first,
                      style: TextStyle(
                        fontSize: slim ? 17 : 20,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '${_recordDate(w['published_at'] as int? ?? 0)}   ·   ${creatorShortTimecode(widget.metadata['duration_ms'] as int? ?? 0)}',
                            style: _caption,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        TextButton(
                          onPressed: () => showRoundtableDialog<void>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('作品详情'),
                              content: SingleChildScrollView(
                                child: SelectableText(
                                  '$title\n\n点赞 ${w["likes"] ?? "—"}    评论 ${w["comments"] ?? "—"}    收藏 ${w["collects"] ?? "—"}',
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => launchUrl(
                                    Uri.parse('${w['source_url']}'),
                                    mode: LaunchMode.externalApplication,
                                  ),
                                  child: const Text('打开原作品'),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx),
                                  child: const Text('关闭'),
                                ),
                              ],
                            ),
                          ),
                          style: _analysisLink,
                          child: const Text('作品详情 ﹀', style: _caption),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (s.hasData || text.isNotEmpty)
                PopupMenuButton<bool>(
                  tooltip: '下载',
                  onSelected: save,
                  itemBuilder: (_) => [
                    if (s.hasData)
                      const PopupMenuItem(value: false, child: Text('下载原片')),
                    if (text.isNotEmpty) const PopupMenuItem(value: true, child: Text('下载逐字稿')),
                  ],
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: _shelf,
                      border: Border.all(color: Colors.white12),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.download_outlined, size: 17),
                        Text(' 下载 '),
                        Icon(Icons.expand_more, size: 16),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 39,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: widget.media == null
                        ? Stack(
                            fit: StackFit.expand,
                            children: [
                              if (widget.cover != null) widget.cover!,
                              const ColoredBox(color: Colors.black54),
                              Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Text(
                                      '本机暂无原片',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    OutlinedButton(
                                      onPressed: () => launchUrl(
                                        Uri.parse('${w['source_url']}'),
                                        mode: LaunchMode.externalApplication,
                                      ),
                                      child: const Text('打开原作品'),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          )
                        : s.data == null
                            ? Center(
                                child: Text(
                                  s.connectionState == ConnectionState.done
                                      ? '找不到原片，请重新归档'
                                      : '正在打开原片…',
                                  style: _caption,
                                ),
                              )
                            : NativeMediaPlayerPanel(
                                target: s.requireData!,
                                playback: playback,
                                showHeader: false,
                                onClose: () {},
                              ),
                  ),
                ),
                SizedBox(width: slim ? 10 : 22),
                Expanded(
                  flex: 61,
                  child: Column(
                    children: [
                      SizedBox(height: 40, child: _transcriptHeader(s.hasData)),
                      if (widget.progress case final String progress)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(progress, style: _caption, maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                      FutureBuilder<bool>(future: needsUpdate, builder: (_, snapshot) {
                        if (snapshot.data != true) return const SizedBox.shrink();
                        return Row(children: [
                          Expanded(child: Text(widget.updating ? '正在更新知识资产…' : '这版逐字稿尚未用于蒸馏',
                            style: _caption, maxLines: 1, overflow: TextOverflow.ellipsis)),
                          if (!widget.updating)
                            TextButton(onPressed: widget.updateKnowledge,
                              child: Text(widget.canConfigure ? '去配置模型' : '更新知识')),
                        ]);
                      }),
                      if (_musicOnly && widget.progress == null)
                        const Expanded(
                          child: Center(
                            child: SingleChildScrollView(
                              padding: EdgeInsets.all(18),
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                Icon(CupertinoIcons.music_note_2, size: 24, color: RoundtablePalette.muted),
                                SizedBox(height: 12),
                                Text('仅检测到背景音乐', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                                SizedBox(height: 8),
                                Text('未识别到人声，可在「更多操作」中导入字幕。',
                                    textAlign: TextAlign.center, style: _caption),
                              ]),
                            ),
                          ),
                        )
                      else Expanded(
                        child: cues.isEmpty
                            ? SingleChildScrollView(
                                child: SelectableText(
                                  text.isEmpty
                                      ? widget.progress != null
                                          ? ''
                                          : s.hasData
                                              ? '暂无逐字稿'
                                              : '暂无逐字稿，可在「更多操作」中导入字幕。'
                                      : !text.toLowerCase().contains(query)
                                          ? '没有匹配的内容'
                                          : text.split('\n').where((line) =>
                                              line.toLowerCase().contains(query)).join('\n'),
                                  style: const TextStyle(height: 1.8),
                                ),
                              )
                            : matches.isEmpty
                                ? const Center(child: Text('没有匹配的内容'))
                                : _TimedTranscript(
                                    cues: matches,
                                    playback: playback,
                                    follow: !searching,
                                    canPlay: s.hasData,
                                    notice: widget.notice,
                                  ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _gap,
          const Divider(height: 1, color: Colors.white10),
          Row(
            children: [
              if (text.isNotEmpty && _source != null) ...[
                Text(_source!, style: const TextStyle(fontSize: 12, color: _recordInk)),
                const Text('  ·  ', style: TextStyle(color: _recordInk)),
              ],
              Expanded(
                child: Text(
                  s.hasData
                      ? (text.isEmpty ? '原片已归档' : '原片和逐字稿已保存')
                      : text.isNotEmpty
                          ? '已保存逐字稿'
                          : missing ? '原片不可用' : widget.media == null ? '尚未归档' : '正在检查原片…',
                  style: const TextStyle(fontSize: 12, color: _recordInk),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              widget.tools(s.hasData && (text.isNotEmpty || _musicOnly)),
              if (widget.media == null || missing)
                OutlinedButton(
                  onPressed: widget.archive,
                  child: const Text('归档本地原片'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
