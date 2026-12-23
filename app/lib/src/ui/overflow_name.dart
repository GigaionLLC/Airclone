import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// The name of a remote or a place, always whole: the first line is filled at
/// full size, and what does not fit goes on below in smaller type, on as many
/// lines as it takes. There is no "..." and no limit of lines.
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

  /// The first line stands in the middle of this height, and the others come on
  /// top of it. With an icon in a box of the same height beside it, the icon is
  /// level with the first line however long the name is.
  final double rowHeight;
  final TextAlign align;

  /// The size of the lines below a first line of [size]: never under 11.
  static double smallerSize(double size) => min(size, max(11, size * .85));

  @override
  Widget build(BuildContext context) => _OverflowName(
    look: _Look.of(context, style, overflowStyle, align),
    text: text,
    rowHeight: rowHeight,
    child: Text(
      text,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.visible,
      textAlign: align,
      style: style,
    ),
  );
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

  /// The height that the lines below the first one add in [width]; 0 where the
  /// name fits.
  double extra(
    BuildContext context,
    String text,
    double width, {
    TextStyle? style,
    TextStyle? overflowStyle,
  }) {
    final key = (text, _Look.of(context, style, overflowStyle));
    _asked.add(key);
    return (_names[key] ??= _NameLayout(text, key.$2)).restHeight(width);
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
  TextPainter? head;
  TextPainter? rest;

  /// `TextPainter.width` is rounded up, which would break a name that just fits.
  static double _exact(TextPainter p) =>
      p.computeLineMetrics().fold(0, (w, line) => max(w, line.width));

  /// How wide the first [n] characters are on the line of the whole name. The
  /// sum of the boxes is right for text from right to left, and mixed, too.
  double _upTo(int n) => whole
      .getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: _ends[n - 1]),
      )
      .fold(0, (w, b) => w + b.right - b.left);

  /// Letters that join their neighbour keep that shape where the line breaks.
  static bool _joins(int unit) => unit >= 0x620 && unit <= 0x8ff;

  /// After this [head] and [rest] are set, or null where one line is right.
  void breakFor(double width) {
    if (_width == width) return;
    _width = width;
    _drop();
    if (!width.isFinite || _wholeWidth <= width + .001 || _ends.length < 2) {
      return;
    }
    var low = 0;
    var high = _ends.length - 1;
    while (low < high) {
      final middle = (low + high + 1) ~/ 2;
      _upTo(middle) <= width ? low = middle : high = middle - 1;
    }
    // Not even one character fits, as while a pane folds away.
    for (var n = low; n > 0; n--) {
      final at = _ends[n - 1];
      final joined =
          _joins(text.codeUnitAt(at - 1)) && _joins(text.codeUnitAt(at));
      final line = look.painter(
        joined ? '${text.substring(0, at)}\u200d' : text.substring(0, at),
        look.first,
      )..layout(minWidth: width);
      // Letters can be wider at the end of a line than inside the name.
      if (n > 1 && _exact(line) > width + .001) {
        line.dispose();
        continue;
      }
      head = line;
      rest = look.painter(
        joined ? '\u200d${text.substring(at)}' : text.substring(at),
        look.rest,
      )..layout(minWidth: width, maxWidth: width);
      return;
    }
  }

  double restHeight(double width) {
    breakFor(width);
    return rest?.height ?? 0;
  }

  void _drop() {
    head?.dispose();
    rest?.dispose();
    head = rest = null;
  }

  void dispose() {
    _drop();
    whole.dispose();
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
  List<String> get lines {
    final rest = _name.rest;
    if (rest == null) return [text];
    final tail = rest.plainText;
    return [
      for (final s in [
        _name.head!.plainText,
        for (var at = 0; at < tail.length;)
          tail.substring(
            at,
            at = max(
              at + 1,
              rest.getLineBoundary(TextPosition(offset: at)).end,
            ),
          ),
      ])
        s.replaceAll('\u200d\u200d', '\u200d'),
    ];
  }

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
        : Offset(0, first) & _name.whole.size;
  }

  ({double first, double rest}) _tops() {
    final line = (_name.head ?? _name.whole).height;
    final first = max(0.0, (_rowHeight - line) / 2);
    return (first: first, rest: first + line);
  }

  double _heightFor(double width) =>
      max(_rowHeight, _name.whole.height) + _name.restHeight(width);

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
      return Size(isBroken ? width : _name.whole.width, _heightFor(width));
    }
    final other = _NameLayout(_name.text, _name.look);
    final rest = other.restHeight(width);
    final size = Size(
      other.head == null ? other.whole.width : width,
      max(_rowHeight, other.whole.height) + rest,
    );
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
    size = constraints.constrain(
      Size(isBroken ? width : _name.whole.width, _heightFor(width)),
    );
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      _tops().first +
      (_name.head ?? _name.whole).computeDistanceToActualBaseline(baseline);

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
