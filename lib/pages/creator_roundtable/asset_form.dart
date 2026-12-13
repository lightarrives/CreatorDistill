part of 'creator_asset_dialog.dart';

extension _StudioForm on _CreatorAssetDialogState {
  Widget _studioForm(VoidCallback close, LocalRow? resume) {
    final kind = widget.kind;
    final label = kind.displayName;
    final narrow = MediaQuery.sizeOf(context).width < 725;
    const subtle = TextStyle(fontSize: 13, color: Color(0xffb7bfca), height: 1.6);
    const field = TextStyle(fontSize: 13, fontWeight: FontWeight.w600);
    final form = Padding(
        padding: EdgeInsets.all(narrow ? 20 : 28),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                    child: Text(resume == null ? '生成$label' : '继续生成$label',
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
                IconButton(tooltip: '关闭', onPressed: close, icon: const Icon(Icons.close, size: 18))
              ]),
              if (resume != null)
                Text('${_resumeTitle(resume)}将从保存的进度继续，沿用原来的博主资料和模型。', style: subtle)
              else ...[
                Text(
                    [
                      '按主题整理成带目录的 PDF，方便阅读和打印。',
                      '把所选方法整理成可在浏览器打开的互动网页。',
                      '将方法和步骤打包成 AI 助手可用的技能。'
                    ][kind.index],
                    style: subtle),
                const SizedBox(height: 24),
                const Text('生成范围', style: field),
                const SizedBox(height: 9),
                Material(
                    color: const Color(0xff24262b),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                        side: const BorderSide(color: Colors.white10)),
                    child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: widget.available!.isEmpty ? null : _changeRange,
                        child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(children: [
                              if (_range.sources.isNotEmpty) ...[
                                roundtableCreatorAvatar(_range.sources.first, 36),
                                const SizedBox(width: 12)
                              ],
                              Expanded(
                                  child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                    Text(_range.sources.isEmpty ? '尚无可用知识' : _range.names,
                                        maxLines: 1, overflow: TextOverflow.ellipsis, style: field),
                                    Text(_range.label,
                                        maxLines: 1, overflow: TextOverflow.ellipsis, style: subtle)
                                  ])),
                              if (widget.available!.isNotEmpty)
                                const Text('更改范围',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: RoundtablePalette.accent,
                                        fontWeight: FontWeight.bold))
                            ])))),
                const SizedBox(height: 23),
                Text('$label名称', style: field),
                const SizedBox(height: 9),
                TextField(
                    controller: _title,
                    key: const ValueKey('roundtable-asset-title'),
                    maxLength: 80,
                    style: field,
                    decoration: InputDecoration(
                        counterText: '',
                        isDense: true,
                        filled: true,
                        fillColor: const Color(0xff17181b),
                        contentPadding: const EdgeInsets.all(13),
                        suffixText: '.${kind.extension}',
                        suffixStyle: subtle,
                        hintText: '输入$label名称',
                        enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(9),
                            borderSide: const BorderSide(color: Colors.white12)))),
                if (_error != null)
                  Text(_error!, style: const TextStyle(color: RoundtablePalette.warningInk))
              ],
              const SizedBox(height: 28),
              const Divider(height: 1, color: Colors.white10),
              const SizedBox(height: 20),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                OutlinedButton(
                    onPressed: close,
                    style: roundtableSecondaryButtonStyle(minHeight: 40),
                    child: const Text('取消')),
                const SizedBox(width: 10),
                FilledButton.icon(
                    key: const ValueKey('confirm-asset'),
                    onPressed: () => _generate(retry: resume),
                    style: roundtablePrimaryButtonStyle(minHeight: 40),
                    icon: Icon(
                        resume == null ? Icons.auto_awesome_outlined : Icons.play_arrow_outlined,
                        size: 17),
                    label: Text(resume == null ? '生成$label' : '继续生成'))
              ])
            ]));
    return Dialog(
        backgroundColor: const Color(0xff1f2125),
        insetPadding: const EdgeInsets.all(20),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Colors.white12)),
        child: SizedBox(
            width: resume != null || narrow ? 464 : 800,
            child: SingleChildScrollView(
                child: Row(children: [
              if (!narrow && resume == null)
                Expanded(
                    flex: 42,
                    child: SizedBox(
                        height: 426,
                        child: ValueListenableBuilder(
                            valueListenable: _title,
                            builder: (_, v, __) => _Cover(kind, v.text, _range.names)))),
              Expanded(flex: 58, child: form)
            ]))));
  }
}

class _Cover extends StatelessWidget {
  const _Cover(this.kind, this.title, this.author);
  final CreatorAssetKind kind;
  final String title, author;
  @override
  Widget build(BuildContext context) {
    final book = kind == CreatorAssetKind.ebook;
    final hue = const [Color(0xff2f6666), Color(0xff39538a), Color(0xff664f90)][kind.index];
    return DecoratedBox(
        decoration: BoxDecoration(
            gradient: RadialGradient(
                center: const Alignment(-.3, -.15),
                radius: .95,
                colors: [hue, Color.lerp(hue, const Color(0xff0a0e13), .75)!])),
        child: Stack(alignment: Alignment.center, children: [
          if (kind == CreatorAssetKind.skill)
            Image.asset('assets/images/knowledge_skill.png', width: 228)
          else
            Transform(
                transform: Matrix4.identity()
                  ..setEntry(3, 2, .001)
                  ..rotateZ(-.05)
                  ..rotateY(-.21),
                alignment: Alignment.center,
                child: Container(
                    width: book ? 207 : 265,
                    height: book ? 288 : 182,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [
                          hue,
                          book ? const Color(0xff09202a) : const Color(0xff101934)
                        ]),
                        border: Border.all(color: Colors.white24),
                        borderRadius: BorderRadius.circular(7),
                        boxShadow: [
                          if (book) const BoxShadow(color: Color(0xffa2bdb4), offset: Offset(4, 1)),
                          const BoxShadow(
                              color: Colors.black45, offset: Offset(5, 12), blurRadius: 23)
                        ]),
                    child: CustomPaint(
                        painter: _Waves(book),
                        child: Padding(
                            padding: EdgeInsets.fromLTRB(book ? 24 : 17, book ? 22 : 10, 14, 16),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(book ? '${author.toUpperCase()}  /  实用手册' : '●  ●  ●',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 9, letterSpacing: 1.4, color: Color(0xffabf4df))),
                              const SizedBox(height: 14),
                              Text(
                                  book && title.characters.length == 8
                                      ? '${title.characters.take(4)}\n${title.characters.skip(4)}'
                                      : title,
                                  maxLines: book ? 3 : 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: book ? 22 : 18,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white)),
                              const Spacer(),
                              Text('$author    /    ${kind.extension.toUpperCase()}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 10, color: Colors.white70))
                            ]))))),
          Positioned(
              bottom: 26,
              child: Text('${kind.displayName}样式示意',
                  style: const TextStyle(fontSize: 12, color: Colors.white70)))
        ]));
  }
}

class _Waves extends CustomPainter {
  const _Waves(this.book);
  final bool book;
  @override
  void paint(Canvas c, Size size) {
    final w = size.width, h = size.height;
    if (book) {
      c.drawRect(
          Rect.fromLTWH(0, 0, 16, h),
          Paint()
            ..shader =
                const LinearGradient(colors: [Colors.white24, Colors.black45, Colors.transparent])
                    .createShader(Rect.fromLTWH(0, 0, 16, h)));
    }
    final sun = Offset(w * .66, h * (book ? .59 : .46));
    c.drawCircle(
        sun,
        29,
        Paint()
          ..color = Colors.amber.shade200
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 21));
    c.drawCircle(sun, 16, Paint()..color = const Color(0xffffe7ac));
    for (int i = 0; i < 64; i++) {
      final f = i / 64;
      final path = Path()
        ..moveTo(0, h * (.78 + .07 * f))
        ..cubicTo(
            w * .38, h * (.74 + .25 * f), w * .36, h * (.5 + .43 * f), w * .56, h * (.65 + .19 * f))
        ..cubicTo(
            w * .78, h * (.76 + .12 * f), w * .72, h * (.28 + .7 * f), w, h * (.59 + .29 * f));
      if (i == 0) {
        c.drawPath(
            Path.from(path)
              ..lineTo(w, h)
              ..lineTo(0, h)
              ..close(),
            Paint()..color = book ? const Color(0xff0a3038) : const Color(0xff192e48));
      }
      c.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = .55
            ..color = (book ? const Color(0xff85f8d6) : const Color(0xff99cdff))
                .withValues(alpha: .33 + .22 * math.cos(f * 16)));
    }
  }

  @override
  bool shouldRepaint(_Waves old) => book != old.book;
}
