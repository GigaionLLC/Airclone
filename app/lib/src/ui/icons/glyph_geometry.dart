/// The small vector system behind our own icons: shapes on a 24 grid, and what
/// turns them into device pixels. The drawings themselves are in `glyphs.dart`.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// How a layout wants its icons drawn. All come from the same shapes.
enum GlyphStyle {
  /// Thin lines and tight corners, for the Windows-style layout.
  sharp(weight: 1.4, corner: .5, join: StrokeJoin.miter),

  /// A little heavier and rounder, for the Mac-style layout.
  soft(weight: 1.8, corner: 1.3, join: StrokeJoin.round),

  /// Thick lines with round ends, for the Linux-style layout.
  bold(weight: 2.3, corner: 1.2, join: StrokeJoin.round);

  const GlyphStyle({
    required this.weight,
    required this.corner,
    required this.join,
  });

  /// Line width on the 24 grid.
  final double weight;

  /// What a corner radius is multiplied by.
  final double corner;
  final StrokeJoin join;
}

/// One shape of a glyph, on the 24 grid: x to the right, y down.
sealed class Mark {
  const Mark({this.fill = false});

  /// Filled instead of outlined. It covers what the outline would, so a filled
  /// glyph is as big as the one it belongs to.
  final bool fill;

  /// Runs across the pixels rather than along them. Such a line spreads over
  /// two pixels and looks paler than a straight one, so it is drawn heavier.
  bool get _across => true;

  void _stems(_Fit fit);
  void _draw(Path to, _Fit fit);

  /// The same shape as solid pieces, to cut out of a filled one.
  List<Path> _solid(_Fit fit) {
    final p = Path();
    _draw(p, fit);
    return [p];
  }
}

/// A rectangle, with corners of [radius].
class Box extends Mark {
  const Box(
    this.left,
    this.top,
    this.right,
    this.bottom, [
    this.radius = 2,
    bool fill = false,
  ]) : super(fill: fill);

  final double left, top, right, bottom, radius;

  @override
  bool get _across => false;

  @override
  void _stems(_Fit fit) {
    fit.x
      ..stem(left)
      ..stem(right);
    fit.y
      ..stem(top)
      ..stem(bottom);
  }

  @override
  void _draw(Path to, _Fit fit) {
    final r = Rect.fromLTRB(
      fit.x.at(left),
      fit.y.at(top),
      fit.x.at(right),
      fit.y.at(bottom),
    ).inflate(fill ? fit.width / 2 : 0);
    to.addRRect(
      RRect.fromRectAndRadius(
        r,
        Radius.circular(math.min(fit.corner(radius), r.shortestSide * .3)),
      ),
    );
  }
}

/// A circle. A whole one stays a circle at every size.
class Ring extends Mark {
  const Ring(this.cx, this.cy, this.radius, {super.fill});

  final double cx, cy, radius;

  @override
  void _stems(_Fit fit) {
    fit.x.ring(cx, radius);
    fit.y.ring(cy, radius);
  }

  @override
  void _draw(Path to, _Fit fit) =>
      to.addOval(fit.circle(cx, cy, radius).inflate(fill ? fit.width / 2 : 0));
}

/// An upright oval inside a box.
class Oval extends Mark {
  const Oval(this.left, this.top, this.right, this.bottom);

  final double left, top, right, bottom;

  @override
  void _stems(_Fit fit) {
    fit.x
      ..stem(left)
      ..stem(right);
  }

  @override
  void _draw(Path to, _Fit fit) => to.addOval(
    Rect.fromLTRB(
      fit.x.at(left),
      fit.y.at(top),
      fit.x.at(right),
      fit.y.at(bottom),
    ),
  );
}

/// A piece of a circle, in degrees: 0 points right, and it turns clockwise.
class Arc extends Mark {
  const Arc(this.cx, this.cy, this.radius, this.from, this.sweep);

  final double cx, cy, radius, from, sweep;

  @override
  void _stems(_Fit fit) {
    fit.x
      ..stem(cx)
      ..ring(cx, radius);
    fit.y
      ..stem(cy)
      ..ring(cy, radius);
  }

  @override
  void _draw(Path to, _Fit fit) => to.addArc(
    fit.circle(cx, cy, radius),
    from * math.pi / 180,
    sweep * math.pi / 180,
  );
}

/// A dot as heavy as the lines around it, [scale] times that when bigger.
class Dot extends Mark {
  const Dot(this.cx, this.cy, [this.scale = 1]) : super(fill: true);

  final double cx, cy, scale;

  @override
  void _stems(_Fit fit) {
    fit.x.stem(cx);
    fit.y.stem(cy);
  }

  @override
  void _draw(Path to, _Fit fit) => to.addOval(
    Rect.fromCircle(
      center: Offset(fit.x.at(cx), fit.y.at(cy)),
      radius: fit.width * .9 * scale,
    ),
  );
}

/// Straight lines through the points x, y, x, y ... with corners of [radius].
class Line extends Mark {
  const Line(
    this.points, {
    this.radius = 0,
    this.round = false,
    this.closed = false,
    super.fill,
  });

  /// A closed outline.
  const Line.shape(this.points, {this.radius = 1, super.fill})
    : closed = true,
      round = false;

  final List<double> points;
  final double radius;
  final bool closed;

  /// Corners as round as they can be, in every style.
  final bool round;

  @override
  bool get _across {
    final n = points.length;
    for (var i = 0; i < n - (closed ? 0 : 2); i += 2) {
      final dx = (points[i] - points[(i + 2) % n]).abs();
      final dy = (points[i + 1] - points[(i + 3) % n]).abs();
      if (dx > .01 && dy > .01 && (dx - dy).abs() > .01) return true;
    }
    return false;
  }

  @override
  void _stems(_Fit fit) {
    final n = points.length;
    for (var i = 0; i < n - (closed ? 0 : 2); i += 2) {
      final (x1, y1) = (points[i], points[i + 1]);
      final (x2, y2) = (points[(i + 2) % n], points[(i + 3) % n]);
      if (x1 == x2) fit.x.stem(x1);
      if (y1 == y2) fit.y.stem(y1);
      // A slope of 45 degrees is sharp when it runs from pixel to pixel.
      if (((x1 - x2).abs() - (y1 - y2).abs()).abs() < .01) {
        fit.x.slope(x1, x2);
        fit.y.slope(y1, y2);
      }
    }
  }

  @override
  void _draw(Path to, _Fit fit) {
    final at = [
      for (var i = 0; i < points.length; i += 2)
        Offset(fit.x.at(points[i]), fit.y.at(points[i + 1])),
    ];
    addPolyline(
      to,
      fill ? _grown(at, fit.width / 2) : at,
      radius: round ? double.infinity : fit.corner(radius),
      closed: closed,
    );
  }

  /// The outline through [p], which runs clockwise, moved out by [by].
  static List<Offset> _grown(List<Offset> p, double by) => [
    for (final (i, b) in p.indexed)
      () {
        final a = p[(i - 1 + p.length) % p.length], c = p[(i + 1) % p.length];
        final (u, v) = ((b - a) / (b - a).distance, (c - b) / (c - b).distance);
        final out = Offset(u.dy + v.dy, -u.dx - v.dx);
        return b + out * (by * 2 / out.distanceSquared);
      }(),
  ];

  @override
  List<Path> _solid(_Fit fit) {
    final r = fit.width * .5 + fit.k * .15;
    return [
      for (var i = 0; i + 3 < points.length; i += 2)
        _capsule(
          Offset(fit.x.at(points[i]), fit.y.at(points[i + 1])),
          Offset(fit.x.at(points[i + 2]), fit.y.at(points[i + 3])),
          r,
        ),
    ];
  }

  static Path _capsule(Offset a, Offset b, double r) {
    final d = b - a;
    final turn = d.direction, c = math.cos(turn), s = math.sin(turn);
    return (Path()..addRRect(
          RRect.fromLTRBR(-r, -r, d.distance + r, r, Radius.circular(r)),
        ))
        .transform(
          Float64List(16)
            ..[0] = c
            ..[1] = s
            ..[4] = -s
            ..[5] = c
            ..[10] = 1
            ..[12] = a.dx
            ..[13] = a.dy
            ..[15] = 1,
        );
  }
}

/// A closed curve: a start point, then two handles and an end per piece.
class Curve extends Mark {
  const Curve(this.points, {this.closed = true, super.fill});

  final List<double> points;
  final bool closed;

  @override
  void _stems(_Fit fit) {
    // Where the curve runs level or upright, it has an edge worth fitting.
    for (var i = 2; i + 5 < points.length; i += 6) {
      final (hx, hy) = (points[i + 2], points[i + 3]);
      final (x, y) = (points[i + 4], points[i + 5]);
      if (hx == x) fit.x.stem(x);
      if (hy == y) fit.y.stem(y);
    }
  }

  @override
  void _draw(Path to, _Fit fit) {
    final path = fill ? Path() : to;
    double x(int i) => fit.x.at(points[i]);
    double y(int i) => fit.y.at(points[i]);
    path.moveTo(x(0), y(1));
    for (var i = 2; i + 5 < points.length; i += 6) {
      path.cubicTo(x(i), y(i + 1), x(i + 2), y(i + 3), x(i + 4), y(i + 5));
    }
    if (closed) path.close();
    if (!fill) return;
    final r = path.getBounds(), big = r.inflate(fit.width / 2);
    final (sx, sy) = (big.width / r.width, big.height / r.height);
    to.addPath(
      path,
      Offset.zero,
      matrix4: Float64List(16)
        ..[0] = sx
        ..[5] = sy
        ..[10] = 1
        ..[12] = big.left - r.left * sx
        ..[13] = big.top - r.top * sy
        ..[15] = 1,
    );
  }
}

/// Adds lines through [p] with rounded corners. A radius that does not fit is
/// made smaller.
void addPolyline(
  Path to,
  List<Offset> p, {
  double radius = 0,
  bool closed = false,
}) {
  final n = p.length;
  // How much of the side from i to the next one a corner at its end may use.
  double room(int i) {
    final length = (p[(i + 1) % n] - p[i]).distance;
    final free = !closed && (i == 0 || i == n - 2) && n > 2;
    return free && !(i == 0 && i == n - 2) ? length : length / 2;
  }

  if (!closed) to.moveTo(p.first.dx, p.first.dy);
  for (var i = closed ? 0 : 1; i < (closed ? n : n - 1); i++) {
    final a = p[(i - 1 + n) % n], b = p[i], c = p[(i + 1) % n];
    final back = (a - b) / (a - b).distance;
    final on = (c - b) / (c - b).distance;
    final cos = (back.dx * on.dx + back.dy * on.dy).clamp(-1.0, 1.0);
    final half = math.acos(cos) / 2, tan = math.tan(half);
    // A sharp corner loses more to the same radius, so it gets a smaller one.
    final own = math.min(1, math.sin(half) * math.sqrt2) * radius;
    final cut = math.min(
      tan < 1e-6 ? 0.0 : own / tan,
      math.min(room((i - 1 + n) % n), room(i)),
    );
    final start = b + back * cut, end = b + on * cut;
    if (closed && i == 0) {
      to.moveTo(start.dx, start.dy);
    } else {
      to.lineTo(start.dx, start.dy);
    }
    if (cut > 1e-3 && cos > -.9999) {
      to.arcToPoint(
        end,
        radius: Radius.circular(cut * tan),
        clockwise: back.dx * on.dy - back.dy * on.dx < 0,
      );
    }
  }
  closed ? to.close() : to.lineTo(p.last.dx, p.last.dy);
}

/// A glyph made ready for one size and style, in device pixels.
class GlyphPaths {
  const GlyphPaths._(
    this.lines,
    this.fills,
    this.accentLines,
    this.accentFills,
  );

  /// What to stroke, each with its width in device pixels.
  final List<(Path, double)> lines, accentLines;
  final Path? fills, accentFills;

  /// Fits [marks] and [accent] into [px] by [px] device pixels. [cut] takes the
  /// lines under it away, which makes room for a badge; [holes] are left open in
  /// the filled marks.
  factory GlyphPaths.fit({
    required List<Mark> marks,
    required List<Mark> accent,
    required List<Mark> cut,
    required List<Mark> holes,
    required int px,
    required GlyphStyle style,
    bool flip = false,
    bool bold = false,
  }) {
    final fit = _Fit(px, style, bold);
    for (final m in [...marks, ...accent, ...holes]) {
      m._stems(fit);
    }
    fit
      ..x.settle()
      ..y.settle();

    Path? draw(Iterable<Mark> some, {Path? hole, List<Mark> open = const []}) {
      if (some.isEmpty) return null;
      var path = Path()..fillType = PathFillType.evenOdd;
      for (final m in some) {
        m._draw(path, fit);
      }
      if (hole != null) path = _without(path, hole);
      for (final m in open) {
        for (final part in m._solid(fit)) {
          path = Path.combine(PathOperation.difference, path, part);
        }
      }
      return flip
          ? path.transform(
              (Float64List(16)
                ..[0] = -1
                ..[5] = 1
                ..[10] = 1
                ..[12] = px.toDouble()
                ..[15] = 1),
            )
          : path;
    }

    List<(Path, double)> strokes(List<Mark> from, [Path? hole]) => [
      for (final across in const [false, true])
        if (draw(from.where((m) => !m.fill && m._across == across), hole: hole)
            case final path?)
          (path, across ? fit.across : fit.width),
    ];

    Path? hole;
    if (cut.isNotEmpty) {
      hole = Path();
      for (final m in cut) {
        m._draw(hole, fit);
      }
    }
    return GlyphPaths._(
      strokes(marks, hole),
      draw(marks.where((m) => m.fill), open: holes),
      strokes(accent),
      draw(accent.where((m) => m.fill)),
    );
  }

  /// The parts of [lines] outside [hole], so that their ends stay round.
  static Path _without(Path lines, Path hole) {
    const step = .25;
    final out = Path();
    for (final m in lines.computeMetrics()) {
      double? from;
      for (var d = 0.0; ; d = math.min(d + step, m.length)) {
        final at = m.getTangentForOffset(d)!.position;
        final free = !hole.contains(at);
        if (free) from ??= d;
        if (from != null && (!free || d >= m.length)) {
          if (d - from > step) {
            final whole = from == 0 && d >= m.length;
            final piece = m.extractPath(from, d);
            if (whole && m.isClosed) piece.close();
            out.addPath(piece, Offset.zero);
          }
          from = null;
        }
        if (d >= m.length) break;
      }
    }
    return out;
  }
}

/// Where the 24 grid lands on the pixels of one size.
class _Fit {
  /// Any heavier and small icons fill up and leave their square.
  static const double _most = 2.34;

  _Fit(int px, this.style, bool bold) : k = px / 24 {
    final heavy = math.max(style.weight, math.min(style.weight * 1.3, _most));
    final w = math.max(1.0, (bold ? heavy : style.weight) * k);
    // What a thin line has beyond whole pixels is a grey edge on both sides. It
    // keeps some of it, to stay as heavy as it should be, but not all.
    final whole = w.floor(), rest = w - whole;
    width = (w - w.round()).abs() < .18
        ? w.roundToDouble()
        : whole + (whole == 1 && rest < .6 ? rest * .6 : rest);
    across = px < 16 ? width : math.max(width, math.min(1.25, w * 1.2));
    // A line an odd number of pixels wide is sharp around the middle of one. What
    // it has beyond whole pixels then falls evenly on both sides.
    final off = (width + .25).floor().isOdd ? .5 : 0.0;
    x = _Axis(px, k, off);
    y = _Axis(px, k, off);
  }

  final double k;
  final GlyphStyle style;
  late final double width;

  /// The width of lines that run across the pixels. Only thin ones need more,
  /// and below 16 there is no room for it.
  late final double across;
  late final _Axis x, y;

  double corner(double radius) => radius * style.corner * k;

  Rect circle(double cx, double cy, double r) =>
      Rect.fromLTRB(x.at(cx - r), y.at(cy - r), x.at(cx + r), y.at(cy + r));
}

/// Fits one direction: the straight edges of a glyph (its stems) go to whole
/// pixels, and everything between them moves along.
class _Axis {
  _Axis(this.px, this.k, this.off);

  final int px;
  final double k;

  /// Where in a pixel the middle of a line belongs: 0 or .5.
  final double off;

  final _plain = <double>{};
  final _rings = <(double, double)>{};
  final _slopes = <(double, double)>{};
  final _from = <double>[];
  final _to = <double>[];

  void stem(double v) => _plain.add(v);
  void ring(double c, double r) => _rings.add((c, r));
  void slope(double a, double b) => _slopes.add((a, b));

  void settle() {
    final half = px / 2;
    final centred =
        _plain.contains(12) ||
        _rings.any((r) => r.$1 == 12) ||
        _slopes.any((s) => s.$1 == 12 || s.$2 == 12);
    double onGrid(double v) => (v - off + 1e-6).floorToDouble() + off;
    // A glyph with something on its middle line is symmetric around that line;
    // one without is symmetric around the middle of its square.
    final middle = centred ? onGrid(half) : half;
    final between = ((middle - off) % 1).abs() > .01;
    double snap(double v) {
      final d = (v - 12) * k;
      if (!between) return middle + d.sign * (d.abs() + 1e-6).roundToDouble();
      return middle +
          d.sign * (math.max(0, (d.abs() - .5 + 1e-6).round()) + .5);
    }

    final fitted = <double, double>{};
    for (final (c, r) in _rings) {
      // Whole pixels across, so that it is as wide as it is high.
      final wide = math.max(2, (2 * r * k).round());
      final double mid;
      final int across;
      if (c == 12 || _plain.contains(c)) {
        // Something runs through its middle, which has to be sharp too.
        mid = c == 12 ? middle : snap(c);
        across = math.max(1, (r * k + 1e-6).round()) * 2;
      } else {
        across = wide;
        final raw = middle + (c - 12) * k;
        mid = across.isEven ? snap(c) : (raw - off).floorToDouble() + off + .5;
      }
      fitted.putIfAbsent(c, () => mid);
      fitted.putIfAbsent(c - r, () => mid - across / 2);
      fitted.putIfAbsent(c + r, () => mid + across / 2);
    }
    for (final v in _plain) {
      fitted.putIfAbsent(v, () => snap(v));
    }
    if (centred) fitted[12] = middle;
    // The same length in both directions, or the slope is not 45 degrees.
    double along(double d) =>
        d.sign * math.max(1, (d.abs() * k + 1e-6).round());
    final open = _slopes.toList();
    while (open.isNotEmpty) {
      final i = open.indexWhere(
        (s) => fitted.containsKey(s.$1) || fitted.containsKey(s.$2),
      );
      final (a, b) = open.removeAt(math.max(0, i));
      if (!fitted.containsKey(b)) {
        fitted[b] = fitted.putIfAbsent(a, () => snap(a)) + along(b - a);
      } else {
        fitted.putIfAbsent(a, () => fitted[b]! + along(a - b));
      }
    }
    var last = double.negativeInfinity;
    for (final v in fitted.keys.toList()..sort()) {
      last = math.max(last, fitted[v]!);
      _from.add(v);
      _to.add(last);
    }
    if (_from.isEmpty) {
      _from.add(12);
      _to.add(half);
    }
  }

  double at(double v) {
    if (v <= _from.first) return _to.first + (v - _from.first) * k;
    if (v >= _from.last) return _to.last + (v - _from.last) * k;
    var i = 1;
    while (_from[i] < v) {
      i++;
    }
    final t = (v - _from[i - 1]) / (_from[i] - _from[i - 1]);
    return _to[i - 1] + (_to[i] - _to[i - 1]) * t;
  }
}
