part of 'knowledge_space.dart';

class _MapScene {
  _MapScene(this.size, {this.focus = false});
  final Size size;
  final bool focus;
  bool get compact => size.width < 1080 || size.height < 460;
  final stars = <(Offset, Color, int)>[];
  final edges = <_Beam>[];
  final ends = <String, Offset>{};
  final widgets = <Widget>[];
  Offset point(Offset p) =>
      Offset(p.dx * size.width / 1280, (p.dy - 290) * (size.height - 132) / 448 + size.height / 2);
}

class _Beam {
  _Beam(this.start, this.end, double bend, this.color, this.from, this.to) {
    final delta = end - start;
    control = (start + end) * .5 + Offset(-delta.dy, delta.dx) * bend * 2;
  }
  final Offset start, end;
  late final Offset control;
  final Color color;
  final String from, to;
  Offset at(double t) => start * ((1 - t) * (1 - t)) + control * (2 * t * (1 - t)) + end * (t * t);
  bool matches(String? id) => id != null && (id == from || id == to);
}

void _glow(Canvas canvas, Offset p, double radius, Color c, double intensity) {
  final paint = Paint()
    ..blendMode = BlendMode.plus
    ..shader = RadialGradient(colors: [
      c.withValues(alpha: intensity),
      c.withValues(alpha: intensity * .21),
      c.withValues(alpha: 0)
    ], stops: const [
      0,
      .32,
      1
    ]).createShader(Rect.fromCircle(center: p, radius: radius));
  canvas.drawCircle(p, radius, paint);
}

class _StarField extends CustomPainter {
  const _StarField(this.scene, this.hover);
  final _MapScene scene;
  final String? hover;

  @override
  void paint(Canvas canvas, Size size) {
    final rng = math.Random(842);
    final r = rng.nextDouble;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..blendMode = BlendMode.plus;
    final star = Paint()..blendMode = BlendMode.plus;
    for (final (center, color, count) in scene.stars) {
      final radius = (scene.focus ? 85.0 : 75 + math.sqrt(count) * 6).clamp(55.0, 169.0) *
          math.min(size.width / 1200, size.height / 520);
      _glow(canvas, center, radius * 1.3, color, .14);
      if (scene.focus && center.dx > size.width * .2) {
        canvas.save();
        canvas.translate(center.dx, center.dy);
        canvas.rotate(-.39);
        for (int i = 0; i < 16; i++) {
          canvas.drawOval(
              Rect.fromCenter(center: Offset.zero, width: 126 + i * 20, height: 109 + i * 5),
              line
                ..strokeWidth = .6
                ..color = color.withValues(alpha: .24 - i * .013));
        }
        canvas.restore();
      }
      for (int i = 0; i < 30; i++) {
        final a = r() * math.pi * 2;
        final end = center +
            Offset(math.cos(a), math.sin(a) * .74 - math.cos(a) * .2) * (radius * (.4 + r() * .72));
        final ray = _Beam(center, end, .18, color, '', '');
        canvas.drawPath(
            Path()
              ..moveTo(center.dx, center.dy)
              ..quadraticBezierTo(ray.control.dx, ray.control.dy, end.dx, end.dy),
            line
              ..color = color.withValues(alpha: .18)
              ..strokeWidth = .52);
        for (int j = 0; j < 5; j++) {
          final p = ray.at(.2 + .8 * r());
          final tip = p + Offset.fromDirection(a + r() * 2.4 - 1.2, radius * r() * .24);
          canvas.drawLine(p, tip, line..color = color.withValues(alpha: .13));
          canvas.drawCircle(tip, r() * 1.1, star..color = color.withValues(alpha: .32 + r() * .6));
        }
      }
      for (int i = 0; i < math.min(count, 560); i++) {
        final a = i * 2.39996;
        final p = center +
            Offset(math.cos(a), math.sin(a) * .63 - math.cos(a) * .16) *
                (radius * (.2 + .85 * r()));
        if (i % 8 == 0) _glow(canvas, p, 11, color, .7);
        canvas.drawCircle(
            p, .48 + r() * 1.18, star..color = color.withValues(alpha: .4 + r() * .54));
      }
    }
    for (final edge in scene.edges) {
      final bright = edge.matches(hover) || edge.color == _gold && scene.focus;
      final dim = hover != null && !bright;
      final c = edge.color;
      final a = edge.start, b = edge.end;
      for (int j = 0; j < 12; j++) {
        final jitter = Offset.fromDirection(r() * 6.28, r() * (bright ? 26 : 18));
        final control = edge.control + jitter;
        canvas.drawPath(
            Path()
              ..moveTo(a.dx, a.dy)
              ..quadraticBezierTo(control.dx, control.dy, b.dx, b.dy),
            line
              ..strokeWidth = j == 0 ? 1 : .46
              ..color = c.withValues(alpha: (j == 0 ? 0.45 : .06 + r() * .095) * (dim ? 0.35 : 1)));
        for (int i = 0; i < 42; i++) {
          final t = r();
          final p =
              edge.at(t) + jitter * (2 * t * (1 - t)) + Offset.fromDirection(r() * 6.28, r() * 2);
          canvas.drawCircle(
              p, .22 + r() * .53, star..color = c.withValues(alpha: r() * (dim ? 0.27 : .77)));
        }
      }
      if (bright) {
        canvas.drawPath(
            Path()
              ..moveTo(a.dx, a.dy)
              ..quadraticBezierTo(edge.control.dx, edge.control.dy, b.dx, b.dy),
            line
              ..strokeWidth = 1.45
              ..color = c.withValues(alpha: .87));
      }
      _glow(canvas, b, 19, c, .32);
    }
  }

  @override
  bool shouldRepaint(_StarField old) => old.scene != scene || old.hover != hover;
}

// Static dust is isolated above. Only the moving highlights repaint each tick.
class _LightFlow extends CustomPainter {
  _LightFlow(this.scene, this.clock, this.hover) : super(repaint: clock);
  final _MapScene scene;
  final Animation<double> clock;
  final String? hover;
  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    final line = Paint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke;
    final point = Paint()..blendMode = BlendMode.plus;
    if (!scene.focus) {
      canvas.save();
      canvas.translate(size.width * .5, size.height * 297 / 580);
      canvas.scale(size.width / 1280, size.height / 580);
      canvas.rotate(-.235);
      for (int j = 0; j < 3; j++) {
        final phase = (6 * t + j / 3) % 1;
        canvas.drawOval(
            Rect.fromCenter(
                center: Offset.zero, width: 120 + phase * 950, height: 42 + phase * 310),
            line
              ..strokeWidth = 1
              ..color = _mint.withValues(alpha: math.pow(1 - phase, 3) * .32));
      }
      for (int i = 0; i < 108; i++) {
        final a = t * math.pi * 2 * (2 + i % 5) + i * 2.399;
        final d = 61.0 + (i * 31) % 260;
        final p = Offset(math.cos(a) * d, math.sin(a) * d * .32);
        canvas.drawCircle(p, .85, point..color = (d < 115 ? _gold : _mint).withValues(alpha: .56));
        if (i % 9 == 0) _glow(canvas, p, 7, _mint, .52);
      }
      canvas.restore();
    }
    for (final (i, e) in scene.edges.indexed) {
      final hot = e.matches(hover);
      final intense = hot || scene.focus && e.color == _gold;
      for (int j = 0; j < (intense ? 4 : 2); j++) {
        final phase = (t * (6 + i % 4) + i * .187 + j * .47) % 1;
        final alpha =
            (math.sin(phase * math.pi) * (hover == null || intense ? 1 : .32)).clamp(0.0, 1.0);
        final p = e.at(phase);
        _glow(canvas, p, intense ? 17 : 11, e.color, alpha * .82);
        canvas.drawCircle(
            p, intense ? 1.6 : 1.1, point..color = Colors.white.withValues(alpha: alpha));
        for (int k = 0; k < 10; k++) {
          if (phase < (k + 1) * .008) break;
          canvas.drawLine(
              e.at(phase - k * .008),
              e.at(phase - (k + 1) * .008),
              line
                ..color = e.color.withValues(alpha: alpha * (10 - k) * .082)
                ..strokeWidth = 1.1);
        }
      }
    }
    for (final (p, c, n) in scene.stars) {
      for (int j = 0; j < 9; j++) {
        final seed = j * 7.22 + n;
        final pos = p + Offset(math.cos(seed), math.sin(seed) * .7) * (38.0 + j * 6);
        final alpha = (1 + math.sin(t * math.pi * 2 * (6 + j % 3) + seed)) * .46;
        _glow(canvas, pos, 10, c, alpha);
        canvas.drawCircle(pos, 1.1, point..color = Colors.white.withValues(alpha: alpha));
      }
    }
  }

  @override
  bool shouldRepaint(_LightFlow old) => old.scene != scene || old.hover != hover;
}
