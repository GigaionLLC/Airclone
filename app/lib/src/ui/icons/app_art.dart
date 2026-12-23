import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'app_glyph.dart';
import 'glyph_geometry.dart';

/// Our own colored pictures of files, folders and places, for rows, tiles and
/// panes. Show one with [AppArt].
enum Art {
  folder(Color(0xFFF6C253)),
  folderOpen(Color(0xFFF6C253)),

  /// A folder with something in it.
  folderPeek(Color(0xFFF6C253)),
  document(Color(0xFF5C6B7A)),
  sheet(Color(0xFF1F8A52)),
  image(Color(0xFF3B86C8)),
  video(Color(0xFF55509E)),
  audio(Color(0xFFDD7538)),
  archive(Color(0xFFC79A52)),
  code(Color(0xFF6A5BD0)),
  app(Color(0xFF3B86C8)),
  unknown(Color(0xFF7D8A97)),
  drive(Color(0xFF8A95A1)),

  /// The drive the computer starts from.
  systemDrive(Color(0xFF3F83C4)),
  removableDrive(Color(0xFF4C86C6)),
  network(Color(0xFF8A95A1)),
  server(Color(0xFF7D8A97)),
  cloud(Color(0xFF3F93DD)),
  phone(Color(0xFF4A5562)),
  computer(Color(0xFF55616E)),
  home(Color(0xFF4A92D6)),
  downloads(Color(0xFF229A6C));

  const Art(this.tint);

  /// Its main color, unless the caller has a better one.
  final Color tint;
}

/// One of our own pictures, flat or soft as the layout's [GlyphStyle] is. The
/// same drawing serves 16 and 256: its edges are fitted to the pixels, and the
/// finer parts are left out when it is small.
class AppArt extends StatelessWidget {
  const AppArt(
    this.art, {
    super.key,
    required this.size,
    this.style,
    this.tint,
    this.mark = '',
    this.semanticLabel,
  });

  final Art art;
  final double size;
  final GlyphStyle? style;

  /// Instead of the color the picture has by itself.
  final Color? tint;

  /// The type written on a document that is big enough: "pdf".
  final String mark;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    final picture = PixelSnap(
      pixelRatio: ratio,
      child: CustomPaint(
        size: Size.square(size),
        painter: ArtPainter(
          art,
          style: style ?? GlyphStyleScope.of(context),
          tint: tint,
          mark: mark,
          fontFamily: DefaultTextStyle.of(context).style.fontFamily,
          pixelRatio: ratio,
        ),
      ),
    );
    final label = semanticLabel;
    return label == null
        ? ExcludeSemantics(child: picture)
        : Semantics(label: label, image: true, child: picture);
  }
}

/// Draws an [Art] in the square it is given.
class ArtPainter extends CustomPainter {
  const ArtPainter(
    this.art, {
    this.style = GlyphStyle.sharp,
    this.tint,
    this.mark = '',
    this.fontFamily,
    this.pixelRatio = 1,
  });

  final Art art;
  final GlyphStyle style;
  final Color? tint;
  final String mark;
  final String? fontFamily;
  final double pixelRatio;

  static const _keep = 300;
  static final _ready =
      <(Art, GlyphStyle, int, Color?, String, String?), ui.Picture>{};

  @override
  void paint(Canvas canvas, Size size) {
    final px = (size.shortestSide * pixelRatio).round();
    if (px < 1) return;
    final key = (art, style, px, tint, mark, fontFamily);
    var picture = _ready.remove(key);
    if (picture == null) {
      if (_ready.length >= _keep) _ready.remove(_ready.keys.first)!.dispose();
      final recorder = ui.PictureRecorder();
      _Pen(
        Canvas(recorder),
        px,
        style,
        tint ?? _own(art, style),
        mark,
        fontFamily,
      ).draw(art);
      picture = recorder.endRecording();
    }
    _ready[key] = picture;
    canvas.save();
    canvas.scale(1 / pixelRatio);
    canvas.drawPicture(picture);
    canvas.restore();
  }

  /// Folders are yellow in the one layout and blue in the other.
  static Color _own(Art art, GlyphStyle style) => switch (art) {
    Art.folder ||
    Art.folderOpen ||
    Art.folderPeek when style == GlyphStyle.soft => const Color(0xFF6FAAE8),
    _ => art.tint,
  };

  @override
  bool shouldRepaint(ArtPainter old) =>
      old.art != art ||
      old.style != style ||
      old.tint != tint ||
      old.mark != mark ||
      old.fontFamily != fontFamily ||
      old.pixelRatio != pixelRatio;
}

Color _light(Color c, double by) => Color.lerp(c, Colors.white, by)!;
Color _deep(Color c, double by) => Color.lerp(c, Colors.black, by)!;

/// Draws on a 48 grid whose edges land on whole pixels.
class _Pen {
  _Pen(this.c, this.px, this.style, this.tint, this.mark, this.fontFamily)
    : k = px / 48,
      soft = style == GlyphStyle.soft;

  final Canvas c;
  final int px;
  final double k;
  final GlyphStyle style;
  final bool soft;
  final Color tint;
  final String mark;
  final String? fontFamily;

  /// Room for the finer parts.
  late final bool fine = px >= 28;

  static const _paper = Color(0xFFFDFDFE);
  static const _edge = Color(0xFF8C96A1);
  static const _ink = Color(0xFFB4BCC5);
  static const _white = Color(0xFFFFFFFF);

  // ---- tools ----

  /// The whole pixel nearest to [v], the same on both sides of the middle.
  double _at(double v) {
    final d = (v - 24) * k;
    return px.isEven
        ? px / 2 + d.sign * (d.abs() + 1e-6).roundToDouble()
        : px / 2 + d.sign * (math.max(0, (d.abs() - .5).round()) + .5);
  }

  Rect _box(double l, double t, double r, double b) {
    final (x, y) = (_at(l), _at(t));
    // Never thinner than a pixel.
    return Rect.fromLTRB(
      x,
      y,
      math.max(x + 1, _at(r)),
      math.max(y + 1, _at(b)),
    );
  }

  double _round(double radius) => radius * k * (soft ? 1.5 : .7);

  /// Even in the flat look, lit from above in the soft one.
  Paint _paint(Color color, Rect r, {bool plain = false}) {
    if (!soft || plain) return Paint()..color = color;
    return Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [_light(color, .2), _deep(color, .07)],
      ).createShader(r);
  }

  void rect(
    double l,
    double t,
    double r,
    double b,
    Color color, {
    double radius = 0,
    bool plain = false,
    bool top = true,
    bool bottom = true,
  }) {
    final box = _box(l, t, r, b);
    final corner = Radius.circular(
      math.min(_round(radius), box.shortestSide / 2),
    );
    c.drawRRect(
      RRect.fromRectAndCorners(
        box,
        topLeft: top ? corner : Radius.zero,
        topRight: top ? corner : Radius.zero,
        bottomLeft: bottom ? corner : Radius.zero,
        bottomRight: bottom ? corner : Radius.zero,
      ),
      _paint(color, box, plain: plain),
    );
  }

  /// A thin light along the top edge of a soft shape.
  void shine(double l, double t, double r, double b, double radius) {
    if (!soft || !fine) return;
    final box = _box(l, t, r, b);
    final line = math.max(1.0, k * .7);
    c.drawRRect(
      RRect.fromRectAndRadius(
        box,
        Radius.circular(_round(radius)),
      ).deflate(line / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = line
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_white.withValues(alpha: .55), _white.withValues(alpha: 0)],
          stops: const [0, .45],
        ).createShader(box),
    );
  }

  Path _path(List<double> xy, {double radius = 0, bool closed = true}) {
    final p = Path();
    addPolyline(
      p,
      [
        for (var i = 0; i < xy.length; i += 2)
          Offset(_at(xy[i]), _at(xy[i + 1])),
      ],
      radius: _round(radius),
      closed: closed,
    );
    return p;
  }

  void shape(
    List<double> xy,
    Color color, {
    double radius = 0,
    bool plain = false,
  }) {
    final p = _path(xy, radius: radius);
    c.drawPath(p, _paint(color, p.getBounds(), plain: plain));
  }

  void line(List<double> xy, double width, Color color, {double radius = 0}) {
    final p = Path();
    addPolyline(p, [
      for (var i = 0; i < xy.length; i += 2) Offset(xy[i] * k, xy[i + 1] * k),
    ], radius: _round(radius));
    c.drawPath(
      p,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.1, width * k)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void dot(double x, double y, double radius, Color color) => c.drawCircle(
    Offset(x * k, y * k),
    math.max(.6, radius * k),
    Paint()..color = color,
  );

  void oval(double l, double t, double r, double b, Color color) =>
      c.drawOval(_box(l, t, r, b), Paint()..color = color);

  // ---- pictures ----

  void draw(Art art) => switch (art) {
    Art.folder => _folder(),
    Art.folderOpen => _folderOpen(),
    Art.folderPeek => _folderPeek(),
    Art.document => _document(),
    Art.sheet => _document(sheet: true),
    Art.image => _image(),
    Art.video => _video(),
    Art.audio => _audio(),
    Art.archive => _archive(),
    Art.code => _code(),
    Art.app => _app(),
    Art.unknown => _unknown(),
    Art.drive || Art.systemDrive => _drive(),
    Art.removableDrive => _removable(),
    Art.network => _network(),
    Art.server => _server(),
    Art.cloud => _cloud(),
    Art.phone => _phone(),
    Art.computer => _computer(),
    Art.home => _home(),
    Art.downloads => _downloads(),
  };

  Color get _back => _deep(tint, soft ? .22 : .16);

  void _folderBack() => shape(
    const [
      4, 38, 4, 8, 18, 8, 22, 13, 44, 13, 44, 38, //
    ],
    _back,
    radius: 3,
  );

  void _label(double l, double t) {
    if (fine) {
      rect(
        l,
        t,
        l + 11,
        t + 3,
        soft ? _white.withValues(alpha: .5) : _back.withValues(alpha: .75),
        radius: 1.5,
        plain: true,
      );
    }
  }

  void _folder() {
    _folderBack();
    rect(4, 18, 44, 41, tint, radius: 3);
    shine(4, 18, 44, 41, 3);
    _label(9, 33);
  }

  void _folderOpen() {
    _folderBack();
    shape(const [13.5, 23, 47, 23, 41, 41, 4, 41], tint, radius: 3);
    if (fine) {
      line(
        const [16, 24.2, 44.5, 24.2],
        .8,
        _white.withValues(alpha: soft ? .5 : .35),
      );
    }
  }

  void _folderPeek() {
    _folderBack();
    _sheet(9, 5, 30, 30);
    rect(13, 9, 23, 11, _ink, plain: true);
    rect(20, 9, 40, 30, _paper, radius: 1, plain: true);
    rect(22, 11, 38, 30, const Color(0xFF8CCBF3), plain: true);
    if (fine) dot(33.5, 14.5, 1.8, const Color(0xFFF6BC45));
    rect(4, 20, 44, 41, tint, radius: 3);
    shine(4, 20, 44, 41, 3);
    _label(9, 33);
  }

  /// A plain sheet with a hairline around it.
  void _sheet(double l, double t, double r, double b) {
    rect(l, t, r, b, _edge, radius: 1.5, plain: true);
    final box = _box(l, t, r, b).deflate(math.max(1, (k * .7).roundToDouble()));
    c.drawRRect(
      RRect.fromRectAndRadius(box, Radius.circular(_round(1))),
      Paint()..color = _paper,
    );
  }

  /// A sheet with its corner folded over.
  void _page([Color paper = _paper]) {
    final hair = math.max(1.0, (k * .7).roundToDouble()), h = hair / 2;
    final (l, t, r, b) = (_at(10), _at(3), _at(38), _at(45));
    final (fx, fy) = (_at(28), t + r - _at(28));
    final page = Path();
    addPolyline(
      page,
      [
        Offset(l + h, t + h),
        Offset(fx, t + h),
        Offset(r - h, fy),
        Offset(r - h, b - h),
        Offset(l + h, b - h),
      ],
      radius: _round(2.5),
      closed: true,
    );
    final fold = Path();
    addPolyline(fold, [
      Offset(fx, t + h),
      Offset(fx, fy),
      Offset(r - h, fy),
    ], radius: _round(1.5));
    final edge = Paint()
      ..color = _edge
      ..style = PaintingStyle.stroke
      ..strokeWidth = hair
      ..strokeJoin = StrokeJoin.round;
    c.drawPath(page, _paint(paper, page.getBounds(), plain: true));
    c.drawPath(fold, Paint()..color = const Color(0xFFDDE3E9));
    c.drawPath(page, edge);
    c.drawPath(fold, edge);
  }

  void _document({bool sheet = false}) {
    _page();
    if (sheet) {
      if (fine) {
        final p = Paint()..color = _ink;
        final area = _box(15, 17, 33, 27);
        final hair = math.max(1.0, (k * .8).roundToDouble());
        for (final y in [15.5, 20.0, 24.5]) {
          c.drawRect(Rect.fromLTWH(area.left, _at(y), area.width, hair), p);
        }
        for (final x in [15.0, 21.0, 27.0, 33.0]) {
          c.drawRect(
            Rect.fromLTRB(_at(x), _at(15.5), _at(x) + hair, _at(28)),
            p,
          );
        }
      } else {
        rect(15, 14, 20, 17, tint, plain: true);
        rect(22, 14, 33, 17, _ink, plain: true);
        rect(15, 21, 20, 24, tint, plain: true);
        rect(22, 21, 33, 24, _ink, plain: true);
      }
    } else {
      rect(15, 11, 24, 13, _ink, plain: true);
      rect(15, 17.5, 33, 19.5, _ink, plain: true);
      rect(15, 23, 33, 25, _ink, plain: true);
    }
    rect(10, 30, 38, 45, tint, radius: 2.5, top: false);
    if (mark.isEmpty || px < 40) {
      rect(
        15,
        36.5,
        px < 28 ? 27 : 29,
        39,
        _white.withValues(alpha: .8),
        plain: true,
      );
      return;
    }
    final text = TextPainter(
      text: TextSpan(
        text: mark.toUpperCase(),
        style: TextStyle(
          fontFamily: fontFamily,
          color: _white,
          fontSize: 10.5 * k,
          height: 1,
          fontWeight: FontWeight.w700,
        ),
      ),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    c.save();
    c.translate(24 * k, 37.5 * k);
    c.scale(math.min(1, 24 * k / text.width));
    text.paint(c, Offset(-text.width / 2, -text.height / 2));
    c.restore();
    text.dispose();
  }

  void _code() {
    _page();
    final w = fine ? 2.6 : 3.2;
    line(const [19, 22, 14, 28, 19, 34], w, tint);
    line(const [29, 22, 34, 28, 29, 34], w, tint);
    if (fine) line(const [26, 20.5, 22, 35.5], w, _light(tint, .3));
  }

  void _unknown() {
    // Greyer than a page of code, which is as small a sign on as white a page.
    _page(const Color(0xFFE4E8EC));
    final w = math.max(1.2, 3 * k);
    final p = Paint()
      ..color = tint
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;
    final r = Rect.fromCircle(center: Offset(24 * k, 23 * k), radius: 5 * k);
    c.drawPath(
      Path()
        ..addArc(r, math.pi, math.pi * 1.25)
        ..lineTo(24 * k, 30 * k)
        ..lineTo(24 * k, 31.5 * k),
      p,
    );
    dot(24, 37, 2, tint);
  }

  void _image() {
    rect(4, 8, 44, 40, tint, radius: 3);
    final inside = _box(7, 11, 41, 37);
    c.save();
    c.clipRRect(RRect.fromRectAndRadius(inside, Radius.circular(_round(1.2))));
    rect(7, 11, 41, 37, const Color(0xFFC5E6FA), plain: true);
    dot(32.5, 18, fine ? 3.4 : 4, const Color(0xFFF6BC45));
    shape(
      const [
        5, 36, 17, 20, 31, 39, 5, 39, //
      ],
      const Color(0xFF58B48C),
      radius: 1.5,
      plain: true,
    );
    shape(
      const [
        19, 39, 32, 26, 44, 37, 44, 39, //
      ],
      const Color(0xFF2E8F6A),
      radius: 1.5,
      plain: true,
    );
    c.restore();
    shine(4, 8, 44, 40, 3);
  }

  void _video() {
    rect(4, 17, 44, 41, tint, radius: 3);
    shine(4, 17, 44, 41, 3);
    // The clapper on top.
    final bar = _box(4, 7, 44, 15);
    c.save();
    c.clipRRect(RRect.fromRectAndRadius(bar, Radius.circular(_round(2))));
    c.drawRect(bar, Paint()..color = _deep(tint, .3));
    final w = 6.5 * k;
    for (var x = bar.left - w / 2; x < bar.right + w; x += 2 * w) {
      c.drawPath(
        Path()
          ..moveTo(x, bar.bottom)
          ..lineTo(x + w, bar.bottom)
          ..lineTo(x + w * 1.8, bar.top)
          ..lineTo(x + w * .8, bar.top)
          ..close(),
        Paint()..color = _light(tint, .65),
      );
    }
    c.restore();
    shape(const [20, 22.5, 31, 29, 20, 35.5], _paper, radius: 1, plain: true);
  }

  void _audio() {
    rect(5, 5, 43, 43, tint, radius: 5.5);
    shine(5, 5, 43, 43, 5.5);
    // One note with a flag.
    oval(13, 28, 25, 37, _paper);
    rect(22, 11, 25, 32, _paper, plain: true);
    shape(
      const [
        22, 11, 25, 11, 34, 19, 34, 26, 31, 26, 31, 22, 25, 18, 22, 18, //
      ],
      _paper,
      radius: 1.5,
      plain: true,
    );
  }

  void _archive() {
    rect(8, 3, 40, 45, tint, radius: 4);
    shine(8, 3, 40, 45, 4);
    final dark = _deep(tint, .42), pale = _light(tint, .75);
    if (!fine) {
      for (var y = 3; y < 9; y++) {
        rect(
          y.isEven ? 21 : 24,
          y * 3.0,
          y.isEven ? 24 : 27,
          y * 3.0 + 3,
          dark,
          plain: true,
        );
      }
      rect(21, 27, 27, 36, dark, plain: true);
      return;
    }
    rect(20, 3, 28, 30, _deep(tint, .2), plain: true);
    for (var i = 0; i < 9; i++) {
      final y = 4 + i * 3.0;
      final x = i.isEven ? 20.5 : 24.0;
      c.drawRect(
        Rect.fromLTWH(x * k, y * k, 3.5 * k, 1.8 * k),
        Paint()..color = pale,
      );
    }
    rect(19, 28, 29, 40, dark, radius: 2, plain: true);
    rect(22, 33.5, 26, 37.5, pale, radius: 1, plain: true);
  }

  void _app() {
    rect(4, 7, 44, 41, _edge, radius: 3, plain: true);
    final hair = math.max(1.0, (k * .8).roundToDouble());
    final inside = _box(4, 7, 44, 41).deflate(hair);
    c.save();
    c.clipRRect(
      RRect.fromRectAndRadius(inside, Radius.circular(_round(3) - hair / 2)),
    );
    c.drawRect(inside, Paint()..color = _paper);
    rect(4, 7, 44, 16, tint);
    c.restore();
    if (fine) {
      for (final x in const [32.0, 36.0, 40.0]) {
        dot(x, 11.8, 1.1, _white.withValues(alpha: .85));
      }
    }
    rect(9, 21, 21, 34, _light(tint, .35), radius: 1.5);
    rect(25, 22, 39, 24.5, _ink, plain: true);
    if (fine) rect(25, 27, 39, 29.5, _ink, plain: true);
    rect(25, 32, 34, 34.5, _ink, plain: true);
  }

  void _drive() {
    rect(4, 12, 44, 36, _light(Art.drive.tint, .45), radius: 4);
    shine(4, 12, 44, 36, 4);
    rect(4, 24, 44, 36, tint, radius: 4, top: false);
    rect(9, 28.5, 21, 31, _deep(tint, .4), plain: true);
    dot(37.5, 29.9, 2, const Color(0xFF7BE495));
  }

  void _removable() {
    rect(16, 3, 32, 17, const Color(0xFFBFC8D1), radius: 1);
    final hole = const Color(0xFF66727F);
    rect(19, 7, 22, 10, hole, plain: true);
    rect(26, 7, 29, 10, hole, plain: true);
    rect(12, 15, 36, 45, tint, radius: 4);
    shine(12, 15, 36, 45, 4);
    rect(21, 35, 27, 38, _white.withValues(alpha: .75), radius: 1.5);
  }

  void _network() {
    rect(6, 7, 42, 25, _light(tint, .45), radius: 3.5);
    shine(6, 7, 42, 25, 3.5);
    rect(6, 16, 42, 25, tint, radius: 3.5, top: false);
    rect(11, 19, 21, 21.5, _deep(tint, .4), plain: true);
    dot(36, 20.5, 1.7, const Color(0xFF7BE495));
    const cable = Color(0xFF3F93DD);
    rect(22.5, 25, 25.5, 38, cable, plain: true);
    rect(5, 36, 43, 39, cable, radius: 1.5, plain: true);
    rect(19, 32.5, 29, 42.5, cable, radius: 3);
  }

  void _server() {
    for (final y in const [3.0, 18.0, 33.0]) {
      rect(8, y, 40, y + 12, tint, radius: 2.5);
      shine(8, y, 40, y + 12, 2.5);
      dot(14.5, y + 6, 1.9, const Color(0xFF7BE495));
      rect(23, y + 4.5, 35, y + 7, _white.withValues(alpha: .65), plain: true);
    }
  }

  void _cloud() {
    final to = _box(2.5, 9.5, 45.5, 39.5);
    // The outline of the cloud glyph, 19 by 13.5 from 2.5, 5.
    final p =
        (Path()
              ..moveTo(4.5, 13.5)
              ..cubicTo(2, 13.5, 0, 11.6, 0, 9.25)
              ..cubicTo(0, 7, 1.7, 5.25, 3.9, 5.1)
              ..cubicTo(3.9, 2.2, 6.4, 0, 9.5, 0)
              ..cubicTo(12.4, 0, 14.6, 1.8, 15.2, 4.4)
              ..cubicTo(17.4, 4.6, 19, 6.5, 19, 8.9)
              ..cubicTo(19, 11.5, 17, 13.5, 14.5, 13.5)
              ..close())
            .transform(
              Float64List(16)
                ..[0] = to.width / 19
                ..[5] = to.height / 13.5
                ..[10] = 1
                ..[12] = to.left
                ..[13] = to.top
                ..[15] = 1,
            );
    c.drawPath(p, _paint(tint, to));
    if (!fine) return;
    // A lighter puff in front, inside the outline.
    c.save();
    c.clipPath(p);
    c.drawCircle(
      Offset(15 * k, 39 * k),
      13 * k,
      Paint()..color = _white.withValues(alpha: soft ? .16 : .2),
    );
    c.restore();
  }

  void _phone() {
    rect(12, 2, 36, 46, _light(tint, .25), radius: 4.5, plain: true);
    rect(13, 3, 35, 45, tint, radius: 4, plain: true);
    rect(15, 6, 33, 42, const Color(0xFF7CC0F4), radius: 1.5);
    if (!fine) return;
    rect(20, 38, 28, 39.5, _white.withValues(alpha: .85), plain: true);
    for (final (x, y) in const [(18.0, 10.0), (25.5, 10.0), (18.0, 17.5)]) {
      rect(
        x,
        y,
        x + 4.5,
        y + 4.5,
        _white.withValues(alpha: .7),
        radius: 1,
        plain: true,
      );
    }
  }

  void _computer() {
    rect(20, 34, 28, 41, _deep(tint, .15), plain: true);
    rect(13, 39.5, 35, 42.5, tint, radius: 1.5, plain: true);
    rect(3, 6, 45, 36, tint, radius: 3, plain: true);
    rect(6, 9, 42, 33, const Color(0xFF7CC0F4), radius: 1);
    if (!fine) return;
    rect(17, 29, 31, 31, _white.withValues(alpha: .8), radius: 1, plain: true);
  }

  void _home() {
    shape(
      const [
        10, 43, 10, 21, 24, 8, 38, 21, 38, 43, //
      ],
      _light(tint, .4),
      radius: 1.5,
    );
    rect(20, 30, 28, 43, _deep(tint, .25), radius: 1.5, bottom: false);
    line(const [5, 24.5, 24, 7, 43, 24.5], 5, _deep(tint, .1), radius: 2);
  }

  void _downloads() {
    shape(
      const [
        19.5, 4, 28.5, 4, 28.5, 18, 37, 18, 24, 32, 11, 18, 19.5, 18, //
      ],
      tint,
      radius: 1.5,
    );
    const tray = Color(0xFF7D8A97);
    shape(
      const [
        5, 29, 10, 29, 10, 38, 38, 38, 38, 29, 43, 29, 43, 43, 5, 43, //
      ],
      tray,
      radius: 2,
    );
  }
}
