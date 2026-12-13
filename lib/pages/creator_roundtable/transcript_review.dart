part of 'creator_roundtable_page.dart';

extension _TranscriptActions on _CreatorRoundtablePageState {
  Future<void> _reviewTranscript(
    LocalWorkspaceStore store,
    LocalRow work,
    List<CreatorSubtitle> cues,
    String text,
    NativePlaybackController? player,
  ) async {
    final metadata = _creatorWorkMetadata(work);
    final saved = await showRoundtableDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _TranscriptReview(
        cues: cues,
        text: text,
        player: player,
        save: (edits) async {
          final updated = [
            for (final (i, cue) in cues.indexed)
              {'start_ms': cue.startMs, 'end_ms': cue.endMs, 'text': edits[i]},
          ];
          await store.saveCreatorTranscript(
            workId: work['id'] as String,
            sourceVersion: work['source_version'] as int,
            source: 'manual_review',
            archivedMedia: metadata['transcript_media_file'] as String?,
            transcript: edits.join('\n'),
            cues: updated,
          );
        },
      ),
    );
    if (!mounted || saved != true) return;
    _refreshAfterWorkEdit(work);
    _showNotice(cues.isEmpty ? '校对已保存。导入带时间点的字幕后可用于蒸馏。' : '校对已保存，可点击「更新知识」重新蒸馏。');
  }

  Future<void> _updateAfterReview(
    LocalWorkspaceStore store,
    LocalRow creator,
    String? model,
  ) async {
    if (model == null) return _openDistillSettings();
    final confirmed = await showRoundtableDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('更新这位博主的知识？'),
        content: const Text('将使用这位博主最新的作品和逐字稿重新蒸馏，可能产生模型费用。已生成的文件不会改变。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('开始更新')),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    try {
      final id = creator['id'] as String;
      final works = await store.creatorWorks(id);
      if (!mounted) return;
      if (_syncActive(creator)) {
        _showNotice('作品正在同步，请完成后再更新。');
        return;
      }
      final done = await _distillCreator(store, creator, works, model);
      if (mounted) _showNotice(done ? '知识资产已更新' : _expertMessages[id] ?? '知识未更新，请重试');
    } catch (_) {
      if (mounted) _showNotice('知识更新失败，已保留校对内容。');
    }
  }
}

class _TranscriptReview extends StatefulWidget {
  const _TranscriptReview({
    required this.cues,
    required this.text,
    required this.player,
    required this.save,
  });
  final List<CreatorSubtitle> cues;
  final String text;
  final NativePlaybackController? player;
  final Future<void> Function(List<String>) save;

  @override
  State<_TranscriptReview> createState() => _TranscriptReviewState();
}

class _TranscriptReviewState extends State<_TranscriptReview> {
  late final original = widget.cues.isEmpty
      ? [widget.text]
      : widget.cues.map((c) => c.text).toList();
  late final edits = List<String>.of(original);
  final changed = <int>{};
  bool saving = false;
  String? error;

  Future<void> _commit() async {
    final blank = edits.indexWhere((s) => s.trim().isEmpty);
    if (blank >= 0) {
      setState(() => error = '第 ${blank + 1} 段不能为空');
      return;
    }
    if (utf8.encode(edits.join('\n')).length > maxCreatorSubtitleBytes) {
      setState(() => error = '逐字稿不能超过 2 MB');
      return;
    }
    setState(() => saving = true);
    try {
      await widget.save(edits.map((e) => e.trim()).toList());
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        saving = false;
        error = e is StateError ? e.message.toString() : '保存失败，请检查本地存储后重试。';
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: Dialog(
      child: SizedBox(
        width: 680,
        height: 580,
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('校对逐字稿', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text(
                widget.cues.isEmpty
                    ? '纯文本无时间点，校对后可复制或下载。'
                    : widget.player == null
                    ? '本机没有原片，可直接修改文字。保存时保留时间点。'
                    : '点击时间回听这一段。保存后可单独更新知识资产。',
                style: _caption,
              ),
              const SizedBox(height: 14),
              Expanded(
                child: ListView.separated(
                  itemCount: edits.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (_, i) {
                    final cue = widget.cues.isEmpty ? null : widget.cues[i];
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (cue != null) ...[
                          TextButton.icon(
                            onPressed: widget.player == null
                                ? null
                                : () async {
                                    try {
                                      await widget.player!.seekAndPlay(
                                        Duration(milliseconds: cue.startMs),
                                        stopAt: Duration(milliseconds: cue.endMs),
                                      );
                                    } catch (_) {
                                      if (mounted) setState(() => error = '原片暂时无法播放');
                                    }
                                  },
                            icon: const Icon(Icons.play_arrow, size: 16),
                            label: Text(creatorShortTimecode(cue.startMs)),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: TextFormField(
                            key: ValueKey('review-cue-$i'),
                            initialValue: edits[i],
                            readOnly: saving,
                            maxLines: null,
                            minLines: 2,
                            style: const TextStyle(height: 1.55, fontSize: 14),
                            onChanged: (value) => setState(() {
                              edits[i] = value;
                              if (value.trim() == original[i].trim()) {
                                changed.remove(i);
                              } else {
                                changed.add(i);
                              }
                              error = null;
                            }),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const Divider(height: 28),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      error ?? '已修改 ${changed.length} 段',
                      style: error == null ? _caption : const TextStyle(color: Color(0xffffbd91)),
                    ),
                  ),
                  TextButton(
                    onPressed: saving ? null : () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: changed.isEmpty || saving ? null : _commit,
                    child: Text(saving ? '正在保存…' : '保存校对'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
