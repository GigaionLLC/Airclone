import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../state/display_name.dart';

/// The name of a remote or a place, always whole and as compact as can be. Each
/// step is only taken when the one before is not enough:
///
/// 1. one line;
/// 2. one line in slightly smaller type;
/// 3. two tight lines, the second one smaller, broken after a `-` or `_` where
///    there is one: together they are not higher than a row for one line;
/// 4. more lines, all small, filled to the edge.
///
/// There is no "..." and no limit of lines.
///
/// Remotes often differ only at the end (`...disk-c1`, `...disk-m1`), so a name
/// that is cut turns several of them into the same row. This is a rule for every
/// layout, whatever the file manager it resembles does: see "Names of remotes"
/// in DESIGN.md. `test/support/whole_names.dart` checks it.
///
/// A name that fits is painted by a plain [Text]. A screen reader hears one
/// name. Unlike a `LayoutBuilder` it can go into an `IntrinsicWidth`, so into
/// menus and dialogs. For a list that has to know its heights beforehand there
/// is [OverflowNameSizer].
class OverflowName extends StatelessWidget {
  const OverflowName(
    this.text, {
    super.key,
    this.style,
    this.overflowStyle,
    this.rowHeight = 0,
    this.align = TextAlign.start,
  });

  final String text;

  /// The first line, and the whole name where it fits.
  final TextStyle? style;

  /// What differs from [style] in the lines below. Null is only the size,
  /// [smallerSize].
  final TextStyle? overflowStyle;

  /// The name stands in the middle of this height, and only one that needs more
  /// is higher.
  final double rowHeight;
  final TextAlign align;

  /// The smallest a name of [size] gets, and its second line: never under 11.
  static double smallerSize(double size) => min(size, max(11, size * .85));

  @override
  Widget build(BuildContext context) {
    final shown = displayName(text);
    return _OverflowName(
      look: _Look.of(context, style, overflowStyle, align),
      text: shown,
      rowHeight: rowHeight,
      child: Text(
        shown,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.visible,
        textAlign: align,
        style: style,
      ),
    );
  }
}

/// How much height [OverflowName] needs, for lists that must know it before they
/// build a row. It keeps what it measured, so asking again for another width
/// (the edge of a side bar is dragged) is cheap. Dispose of it.
class OverflowNameSizer {
  OverflowNameSizer({this.onFonts}) {
    PaintingBinding.instance.systemFonts.addListener(_fontsChanged);
  }

  /// Other fonts were loaded: ask again for every height.
  final VoidCallback? onFonts;

  final _names = <(String, _Look), _NameLayout>{};
  final _asked = <(String, _Look)>{};

  void _fontsChanged() {
    _clear();
    onFonts?.call();
  }

  /// How much higher than [rowHeight], or without it than one line, the name is
  /// in [width]. Usually 0.
  double extra(
    BuildContext context,
    String text,
    double width, {
    double rowHeight = 0,
    TextStyle? style,
    TextStyle? overflowStyle,
  }) {
    final shown = displayName(text);
    final key = (shown, _Look.of(context, style, overflowStyle));
    _asked.add(key);
    final name = _names[key] ??= _NameLayout(shown, key.$2);
    return max(
      0,
      name.heightIn(width) - (rowHeight > 0 ? rowHeight : name.whole.height),
    );
  }

  /// Forgets the names nobody asked for since the last call.
  void sweep() {
    _names.removeWhere((key, name) {
      if (_asked.contains(key)) return false;
      name.dispose();
      return true;
    });
    _asked.clear();
  }

  void _clear() {
    for (final n in _names.values) {
      n.dispose();
    }
    _names.clear();
  }

  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_fontsChanged);
    _clear();
  }
}

/// The room the longest of [names] needs on one line in [style], for a side bar
/// that opens as wide as that.
double widestName(
  BuildContext context,
  Iterable<String> names, {
  TextStyle? style,
}) {
  final look = _Look.of(context, style, null);
  var widest = 0.0;
  for (final name in names) {
    final p = look.painter(name, look.first)..layout();
    widest = max(widest, p.width);
    p.dispose();
  }
  return widest;
}

/// Everything but the text that decides how a name is painted.
@immutable
class _Look {
  const _Look(
    this.first,
    this.rest,
    this.scaler,
    this.direction,
    this.locale,
    this.align,
  );

  /// The styles as `Text` paints them: on top of the one of the surroundings,
  /// and bold where the system asks for it.
  factory _Look.of(
    BuildContext context,
    TextStyle? style,
    TextStyle? overflowStyle, [
    TextAlign align = TextAlign.start,
  ]) {
    var first = DefaultTextStyle.of(context).style.merge(style);
    if (MediaQuery.boldTextOf(context)) {
      first = first.copyWith(fontWeight: FontWeight.bold);
    }
    final size = first.fontSize ?? kDefaultFontSize;
    return _Look(
      first,
      first
          .copyWith(fontSize: OverflowName.smallerSize(size))
          .merge(overflowStyle),
      MediaQuery.textScalerOf(context),
      Directionality.of(context),
      Localizations.maybeLocaleOf(context),
      align,
    );
  }

  final TextStyle first;
  final TextStyle rest;
  final TextScaler scaler;
  final TextDirection direction;
  final Locale? locale;
  final TextAlign align;

  TextPainter painter(String text, TextStyle style) => TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: direction,
    textScaler: scaler,
    locale: locale,
    textAlign: align,
  );

  /// Lines that stand close together.
  TextStyle tight(TextStyle style) => style.copyWith(
    height: 1.15,
    leadingDistribution: TextLeadingDistribution.even,
  );

  /// Nothing but colors is different.
  bool sameSizes(_Look o) =>
      first.compareTo(o.first).index < RenderComparison.layout.index &&
      rest.compareTo(o.rest).index < RenderComparison.layout.index &&
      scaler == o.scaler &&
      direction == o.direction &&
      locale == o.locale &&
      align == o.align;

  @override
  bool operator ==(Object other) =>
      other is _Look &&
      other.first == first &&
      other.rest == rest &&
      other.scaler == scaler &&
      other.direction == direction &&
      other.locale == locale &&
      other.align == align;

  @override
  int get hashCode =>
      Object.hash(first, rest, scaler, direction, locale, align);
}

/// One name, broken for one width at a time.
class _NameLayout {
  _NameLayout(this.text, this.look);
  final String text;
  final _Look look;

  /// The whole name on one line, as wide as it likes.
  late final TextPainter whole = look.painter(text, look.first)
    ..maxLines = 1
    ..layout();
  late final double _wholeWidth = _exact(whole);

  /// Where the name can be broken: never inside what is seen as one character.
  late final List<int> _ends = () {
    var at = 0;
    return [for (final c in text.characters) at += c.length];
  }();

  double? _width;

  /// The one line in smaller type, step 2.
  TextPainter? small;

  /// The lines, from step 3 on. [rest] is every one but the first.
  TextPainter? head;
  TextPainter? rest;

  /// What is on each line, as it is in [text].
  List<String> lines = const [];

  /// `TextPainter.width` is rounded up, which would break a name that just fits.
  static double _exact(TextPainter p) =>
      p.computeLineMetrics().fold(0, (w, line) => max(w, line.width));

  /// How wide the characters from [from] to [to] are on the line [on]. The sum of
  /// the boxes is right for text from right to left, and mixed, too.
  double _span(TextPainter on, int from, int to) => from == to
      ? 0
      : on
            .getBoxesForSelection(
              TextSelection(
                baseOffset: from == 0 ? 0 : _ends[from - 1],
                extentOffset: _ends[to - 1],
              ),
            )
            .fold(0, (w, b) => w + b.right - b.left);

  /// The last character of a line that begins after [from] and is [width] wide
  /// at most. One at least.
  int _fill(TextPainter on, int from, double width) {
    var low = from + 1;
    var high = _ends.length;
    while (low < high) {
      final middle = (low + high + 1) ~/ 2;
      _span(on, from, middle) <= width ? low = middle : high = middle - 1;
    }
    return low;
  }

  /// Letters that join their neighbour keep that shape where the line breaks.
  static bool _joins(int unit) => unit >= 0x620 && unit <= 0x8ff;

  String _cut(int from, int to) {
    final (a, b) = (from == 0 ? 0 : _ends[from - 1], _ends[to - 1]);
    bool joined(int at) =>
        at > 0 &&
        at < text.length &&
        _joins(text.codeUnitAt(at - 1)) &&
        _joins(text.codeUnitAt(at));
    return '${joined(a) ? '\u200d' : ''}${text.substring(a, b)}'
        '${joined(b) ? '\u200d' : ''}';
  }

  static const _breaks = {'-', '_', ' ', '.', '/', '@', '+'};

  /// After this [small], or [head] and [rest], are set, or none of them where the
  /// name fits as it is.
  void breakFor(double width) {
    if (_width == width) return;
    _width = width;
    _drop();
    if (!width.isFinite ||
        width <= 0 ||
        _wholeWidth <= width + .001 ||
        _ends.length < 2) {
      return;
    }
    final least = look.rest.fontSize!;
    final size = look.first.fontSize ?? kDefaultFontSize;
    if (_tiny.$2 <= width) {
      for (final to in [size * width / _wholeWidth - .05, least]) {
        if (to < least) continue;
        final line = look.painter(text, look.first.copyWith(fontSize: to))
          ..maxLines = 1
          ..layout();
        if (_exact(line) <= width + .001) {
          small = line;
          return;
        }
        line.dispose();
      }
    }
    final all = _ends.length;
    var style = look.tight(look.first);
    var first = _fill(whole, 0, width);
    if (_span(_tiny.$1, first, all) > width) {
      // Two lines are not enough: then small ones, filled to the edge.
      style = look.tight(look.rest);
      first = _fill(_tiny.$1, 0, width);
    } else {
      for (var n = first; n > first ~/ 2; n--) {
        if (_breaks.contains(_cut(n - 1, n)) &&
            _span(_tiny.$1, n, all) <= width) {
          first = n;
          break;
        }
      }
    }
    // Letters can be wider at the end of a line than inside the name.
    TextPainter line;
    while (true) {
      line = look.painter(_cut(0, first), style)..layout(minWidth: width);
      if (first == 1 || _exact(line) <= width + .001) break;
      line.dispose();
      first--;
    }
    // Not even one character fits, as while a pane folds away.
    if (_exact(line) > width + .001) {
      line.dispose();
      return;
    }
    head = line;
    final cuts = [0, first];
    while (cuts.last < all) {
      cuts.add(_fill(_tiny.$1, cuts.last, width - .5));
    }
    final below = [
      for (var i = 1; i < cuts.length - 1; i++) _cut(cuts[i], cuts[i + 1]),
    ];
    rest = look.painter(below.join('\n'), look.tight(look.rest))
      ..layout(minWidth: width);
    lines = [
      for (var i = 0; i < cuts.length - 1; i++)
        text.substring(
          cuts[i] == 0 ? 0 : _ends[cuts[i] - 1],
          _ends[cuts[i + 1] - 1],
        ),
    ];
  }

  /// The whole name in the smallest type, and its width.
  (TextPainter, double) get _tiny => _tinyNow ??= () {
    final p = look.painter(text, look.rest)
      ..maxLines = 1
      ..layout();
    return (p, _exact(p));
  }();
  (TextPainter, double)? _tinyNow;

  double heightIn(double width) {
    breakFor(width);
    return height;
  }

  double get widthNow => head != null ? _width! : (small ?? whole).width;

  /// Of what is painted now.
  double get height => switch ((head, rest)) {
    (final head?, final rest?) => head.height + rest.height,
    _ => whole.height,
  };

  void _drop() {
    small?.dispose();
    head?.dispose();
    rest?.dispose();
    small = head = rest = null;
    lines = [text];
  }

  void dispose() {
    _drop();
    whole.dispose();
    _tinyNow?.$1.dispose();
  }
}

class _OverflowName extends SingleChildRenderObjectWidget {
  const _OverflowName({
    required this.text,
    required this.look,
    required this.rowHeight,
    super.child,
  });
  final String text;
  final _Look look;
  final double rowHeight;

  @override
  RenderOverflowName createRenderObject(BuildContext context) =>
      RenderOverflowName._(text, look, rowHeight);

  @override
  void updateRenderObject(BuildContext context, RenderOverflowName object) =>
      object._update(text, look, rowHeight);
}

/// Paints its child, a [Text] with the whole name, where that fits, and the
/// lines of the broken name otherwise.
class RenderOverflowName extends RenderProxyBox {
  RenderOverflowName._(String text, _Look look, this._rowHeight)
    : _name = _NameLayout(text, look);

  _NameLayout _name;
  double _rowHeight;

  void _update(String text, _Look look, double rowHeight) {
    if (text != _name.text || look != _name.look) {
      final same = text == _name.text && look.sameSizes(_name.look);
      _name.dispose();
      _name = _NameLayout(text, look);
      if (same && hasSize) {
        _name.breakFor(constraints.maxWidth);
        markNeedsPaint();
      } else {
        markNeedsLayout();
        markNeedsSemanticsUpdate();
      }
    }
    if (rowHeight == _rowHeight) return;
    _rowHeight = rowHeight;
    markNeedsLayout();
  }

  String get text => _name.text;

  /// The name goes on below its first line.
  bool get isBroken => _name.head != null;

  /// Every line that is painted, from left to right as the text is read.
  @visibleForTesting
  List<String> get lines => _name.head == null ? [text] : _name.lines;

  /// The size of the letters in the lines below, before the text size of the
  /// system.
  @visibleForTesting
  double get smallSize => _name.look.rest.fontSize!;

  @visibleForTesting
  Color? get color => _name.look.rest.color;

  /// The room the letters take inside this box. Not smaller than the box when a
  /// name is not broken although it does not fit.
  @visibleForTesting
  Rect get inked {
    final (:first, :rest) = _tops();
    return isBroken
        ? Rect.fromLTRB(
            0,
            first,
            max(_name.head!.width, _name.rest!.width),
            rest + _name.rest!.height,
          )
        : Offset(0, first) & (_name.small ?? _name.whole).size;
  }

  ({double first, double rest}) _tops() {
    final all = isBroken ? _name.height : (_name.small ?? _name.whole).height;
    final first = max(0.0, (max(_rowHeight, _lineHeight) - all) / 2);
    return (first: first, rest: first + (_name.head?.height ?? 0));
  }

  /// One line of the full size, which smaller type stands in the middle of.
  double get _lineHeight => isBroken ? 0 : _name.whole.height;

  double _heightFor(double width) => max(_rowHeight, _name.heightIn(width));

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    PaintingBinding.instance.systemFonts.addListener(_fontsChanged);
  }

  @override
  void detach() {
    PaintingBinding.instance.systemFonts.removeListener(_fontsChanged);
    super.detach();
  }

  void _fontsChanged() {
    final old = _name;
    _name = _NameLayout(old.text, old.look);
    old.dispose();
    markNeedsLayout();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  // -- Sizes ------------------------------------------------------------------

  @override
  double computeMinIntrinsicWidth(double height) =>
      min(_name.whole.width, 4 * _name.look.scaler.scale(_sizeOfFirst));
  double get _sizeOfFirst => _name.look.first.fontSize ?? kDefaultFontSize;

  @override
  double computeMaxIntrinsicWidth(double height) => _name.whole.width;

  @override
  double computeMinIntrinsicHeight(double width) => _measured(width).height;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  /// For another width than the one it is laid out in, which stays as it is.
  Size _measured(double width) {
    if (_name._width == width) {
      return Size(_name.widthNow, _heightFor(width));
    }
    final other = _NameLayout(_name.text, _name.look);
    final height = other.heightIn(width);
    final size = Size(other.widthNow, max(_rowHeight, height));
    other.dispose();
    return size;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(_measured(constraints.maxWidth));

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    _name.breakFor(width);
    // Laid out also where it is not painted: tests and the inspector find the
    // name by it.
    child!.layout(BoxConstraints(maxWidth: width));
    size = constraints.constrain(Size(_name.widthNow, _heightFor(width)));
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      _tops().first +
      (_name.head ?? _name.small ?? _name.whole)
          .computeDistanceToActualBaseline(baseline);

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) =>
      max(0.0, (_rowHeight - _name.whole.height) / 2) +
      _name.whole.computeDistanceToActualBaseline(baseline);

  // -- What is seen, pressed and heard ----------------------------------------

  Offset get _childAt => Offset(0, _tops().first);

  @override
  void paint(PaintingContext context, Offset offset) {
    final (:first, :rest) = _tops();
    if (_name.small case final small?) {
      small.paint(context.canvas, offset.translate(0, first));
      return;
    }
    if (!isBroken) {
      context.paintChild(child!, offset + _childAt);
      return;
    }
    _name.head!.paint(context.canvas, offset.translate(0, first));
    _name.rest!.paint(context.canvas, offset.translate(0, rest));
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) =>
      transform.translateByDouble(0, _childAt.dy, 0, 1);

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: _childAt,
        position: position,
        hitTest: (result, at) => child!.hitTest(result, position: at),
      );

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..label = text
      ..textDirection = _name.look.direction;
  }

  /// Only this: the child says the same.
  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {}

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(StringProperty('text', text));
  }
}
