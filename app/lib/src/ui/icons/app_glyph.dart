import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'glyph_geometry.dart';
import 'glyphs.dart';

export 'glyph_geometry.dart' show GlyphStyle;
export 'glyphs.dart';

/// Says how the layout below it wants its icons drawn, so that each icon does
/// not have to.
class GlyphStyleScope extends InheritedWidget {
  const GlyphStyleScope({super.key, required this.style, required super.child});

  final GlyphStyle style;

  static GlyphStyle of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GlyphStyleScope>()?.style ??
      GlyphStyle.sharp;

  @override
  bool updateShouldNotify(GlyphStyleScope old) => old.style != style;
}

/// One of our own icons. Size and color come from the [IconTheme] unless given,
/// and the [style] from the nearest [GlyphStyleScope].
///
/// Its lines are fitted to the pixels of its own square, and [PixelSnap] puts
/// that square on whole pixels.
class AppGlyph extends StatelessWidget {
  const AppGlyph(
    this.glyph, {
    super.key,
    this.size,
    this.color,
    this.accent,
    this.style,
    this.semanticLabel,
  });

  final Glyph glyph;
  final double? size;
  final Color? color;

  /// A second color for the part of the icon that says what it does. The whole
  /// icon is [color] without it, and always in a high-contrast theme.
  final Color? accent;
  final GlyphStyle? style;

  /// What a screen reader says. Leave it out where the text beside the icon
  /// already says it.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final extent = size ?? theme.size ?? 24;
    final contrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    var main = color ?? theme.color ?? const Color(0xFF000000);
    final fade = theme.opacity ?? 1;
    if (fade != 1) main = main.withValues(alpha: main.a * fade);
    final ratio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    Widget icon = CustomPaint(
      size: Size.square(extent),
      painter: GlyphPainter(
        glyph,
        color: main,
        accent: contrast ? null : accent,
        style: style ?? GlyphStyleScope.of(context),
        pixelRatio: ratio,
        flip:
            glyph.mirrors &&
            Directionality.maybeOf(context) == TextDirection.rtl,
        bold: contrast,
      ),
    );
    icon = PixelSnap(pixelRatio: ratio, child: icon);
    final label = semanticLabel;
    return label == null
        ? ExcludeSemantics(child: icon)
        : Semantics(label: label, image: true, child: icon);
  }
}

/// Paints [child] moved by less than a pixel, so that it starts on a whole one.
/// At 125% or 150% most places on screen do not, and every fitted line would
/// be spread over two pixels again.
///
/// The place is the one at the time of painting: while something scrolls or
/// slides by parts of a pixel it is softer until it is painted again.
class PixelSnap extends SingleChildRenderObjectWidget {
  const PixelSnap({super.key, required this.pixelRatio, super.child});

  final double pixelRatio;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPixelSnap(pixelRatio);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderPixelSnap).pixelRatio = pixelRatio;
}

class _RenderPixelSnap extends RenderProxyBox {
  _RenderPixelSnap(this._pixelRatio);

  double _pixelRatio;
  set pixelRatio(double value) {
    if (value == _pixelRatio) return;
    _pixelRatio = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final place = MatrixUtils.getAsTranslation(getTransformTo(null));
    // Turned or scaled, there are no pixels to line up with.
    if (place == null) return super.paint(context, offset);
    double off(double v) {
      final at = v * _pixelRatio;
      return ((at + 1e-3).roundToDouble() - at) / _pixelRatio;
    }

    super.paint(context, offset + Offset(off(place.dx), off(place.dy)));
  }
}

/// Draws a [Glyph] in the square it is given. For places that paint their own
/// canvas; everything else uses [AppGlyph].
class GlyphPainter extends CustomPainter {
  const GlyphPainter(
    this.glyph, {
    required this.color,
    this.accent,
    this.style = GlyphStyle.sharp,
    this.pixelRatio = 1,
    this.flip = false,
    this.bold = false,
  });

  final Glyph glyph;
  final Color color;
  final Color? accent;
  final GlyphStyle style;
  final double pixelRatio;
  final bool flip;

  /// Heavier lines, for a high-contrast theme.
  final bool bold;

  static const _keep = 600;
  static final _ready = <(Glyph, GlyphStyle, int, bool, bool), GlyphPaths>{};

  /// The shapes for one size: made once, then shared by every row that shows
  /// the same icon.
  static GlyphPaths pathsFor(
    Glyph glyph,
    GlyphStyle style,
    int px, {
    bool flip = false,
    bool bold = false,
  }) {
    final key = (glyph, style, px, flip, bold);
    final known = _ready.remove(key);
    if (known != null) return _ready[key] = known;
    if (_ready.length >= _keep) _ready.remove(_ready.keys.first);
    return _ready[key] = GlyphPaths.fit(
      marks: glyph.marks,
      accent: glyph.accent,
      cut: glyph.cleared,
      holes: glyph.holes,
      px: px,
      style: style,
      flip: flip,
      bold: bold,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final px = (size.shortestSide * pixelRatio).round();
    if (px < 1) return;
    final paths = pathsFor(glyph, style, px, flip: flip, bold: bold);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = style.join;
    final fill = Paint();
    canvas.save();
    canvas.scale(1 / pixelRatio);
    line.color = color;
    for (final (p, width) in paths.lines) {
      canvas.drawPath(p, line..strokeWidth = width);
    }
    if (paths.fills case final p?) canvas.drawPath(p, fill..color = color);
    final second = accent ?? color;
    line.color = second;
    for (final (p, width) in paths.accentLines) {
      canvas.drawPath(p, line..strokeWidth = width);
    }
    if (paths.accentFills case final p?) {
      canvas.drawPath(p, fill..color = second);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(GlyphPainter old) =>
      old.glyph != glyph ||
      old.color != color ||
      old.accent != accent ||
      old.style != style ||
      old.pixelRatio != pixelRatio ||
      old.flip != flip ||
      old.bold != bold;
}
