import 'dart:math';

import 'package:flutter/material.dart';

import '../commands/command.dart' show CommandMark;
import '../theme/motion.dart';
import '../theme/tokens.dart';

/// One line of a menu.
sealed class KitMenuEntry {
  const KitMenuEntry();
}

class KitMenuSeparator extends KitMenuEntry {
  const KitMenuSeparator();
}

class KitMenuItem extends KitMenuEntry {
  const KitMenuItem({
    required this.label,
    this.icon,
    this.art,
    this.shortcut,
    this.blocked,
    this.tooltip,
    this.mark,
    this.on = false,
    this.children,
    this.onSelected,
  }) : isBack = false;

  /// The row on top of a submenu that stands in the place of its menu: it leads
  /// back there. See [KitMenuStyle.submenusInPlace].
  const KitMenuItem.back(this.label)
    : isBack = true,
      icon = null,
      art = null,
      shortcut = null,
      blocked = null,
      tooltip = null,
      mark = null,
      on = false,
      children = null,
      onSelected = null;

  final bool isBack;

  final String label;
  final IconData? icon;

  /// Instead of [icon], for a layout with drawings of its own. Size and color
  /// come from the [IconTheme] around it.
  final Widget? art;
  final String? shortcut;

  /// Why the row cannot be used now; null when it can.
  final String? blocked;
  final String? tooltip;
  final CommandMark? mark;
  final bool on;

  /// The rows of its submenu, asked for when that opens.
  final List<KitMenuEntry> Function()? children;

  /// Runs after the menu has closed and focus is back where it was.
  final VoidCallback? onSelected;

  bool get enabled => blocked == null;
}

/// Which way a menu opens from its anchor.
enum KitMenuSide { point, below, beside }

/// The closest a menu gets to the window's edge.
const double kKitMenuEdge = 8;
const Duration _fast = Duration(milliseconds: 83);

/// How a layout's menus look. Colors come from its own palette, and the heights
/// are the final ones: whoever makes this lets them grow with the text.
@immutable
class KitMenuStyle {
  const KitMenuStyle({
    required this.background,
    required this.border,
    required this.line,
    required this.text,
    required this.quietText,
    required this.offText,
    required this.highlight,
    this.highlightedText,
    this.shadow = const [],
    required this.checkIcon,
    required this.submenuIcon,
    this.checkArt,
    this.submenuArt,
    this.iconSpace = true,
    this.checkSize = 16,
    this.submenuIconSize = 12,
    this.radius = Radii.md,
    this.rowRadius = Radii.sm,
    required this.rowHeight,
    this.rowGap = 0,
    this.rowInset = 4,
    this.rowPadding = 10,
    this.padding = 3,
    this.separatorHeight = 7,
    this.separatorInset = 0,
    this.fontSize = 12,
    this.iconSize = 18,
    this.iconGap = 11,
    this.minWidth = 180,
    this.maxWidth = 380,
    this.stripHeight = 52,
    this.stripMinWidth = 276,
    this.submenusInPlace = false,
    this.backArt,
    this.radioRing = false,
    this.belowGap = 4,
    this.arrow,
  });

  final Color background;

  /// Around the menu.
  final Color border;

  /// Between groups of rows.
  final Color line;
  final Color text;

  /// Shortcuts, and the mark of a submenu.
  final Color quietText;

  /// Rows that cannot be used now.
  final Color offText;

  /// Behind the row under the pointer or the keyboard.
  final Color highlight;

  /// Text and icons on [highlight]; null leaves them as they are.
  final Color? highlightedText;
  final List<BoxShadow> shadow;
  final IconData checkIcon;
  final IconData submenuIcon;

  /// Instead of these two, as [KitMenuItem.art].
  final Widget? checkArt;
  final Widget? submenuArt;

  /// A row without an icon leaves its room free, so that all texts line up.
  final bool iconSpace;
  final double checkSize;
  final double submenuIconSize;

  final double radius;
  final double rowRadius;
  final double rowHeight;

  /// Between two rows; half of it is above each, half below.
  final double rowGap;

  /// Blank space beside the highlight.
  final double rowInset;

  /// Between the edge of the highlight and what is in the row.
  final double rowPadding;

  /// Above and below the rows.
  final double padding;
  final double separatorHeight;
  final double separatorInset;
  final double fontSize;
  final double iconSize;
  final double iconGap;
  final double minWidth;
  final double maxWidth;

  /// Of the row of labelled buttons on top.
  final double stripHeight;
  final double stripMinWidth;

  /// A submenu takes the place of its menu, with a row on top that leads back,
  /// and opens by a press only. Otherwise it opens beside it.
  final bool submenusInPlace;

  /// In front of that row, instead of an arrow.
  final Widget? backArt;

  /// A choice of one among several has a circle, empty while it is off, and not
  /// only a dot at the one that is on. It is [checkSize] wide.
  final bool radioRing;

  /// Between a button and the menu below it.
  final double belowGap;

  /// Fills [belowGap] and points at the button, from the bottom of a menu that
  /// opens up. A menu with one stands in the middle under its button.
  final Widget Function(BuildContext context, {required bool up})? arrow;
}

/// An open menu or submenu, and which of its rows is highlighted.
class KitMenuLevel {
  KitMenuLevel({
    required this.anchor,
    required this.side,
    required List<KitMenuEntry> items,
    List<KitMenuItem> strip = const [],
    this.owner,
  }) : stripCount = strip.length,
       rows = [...strip, ...items];

  final Rect anchor;
  final KitMenuSide side;

  /// The strip buttons first, then the list.
  final List<KitMenuEntry> rows;
  final int stripCount;

  /// The row of the parent menu this submenu belongs to.
  final int? owner;

  final panelKey = GlobalKey();
  late final rowKeys = [for (final _ in rows) GlobalKey()];

  /// The highlighted row.
  int? cursor;

  KitMenuItem? item(int i) => switch (rows[i]) {
    final KitMenuItem item => item,
    KitMenuSeparator() => null,
  };
  bool canUse(int i) => item(i)?.enabled ?? false;
  List<int> get usable => [
    for (var i = 0; i < rows.length; i++)
      if (canUse(i)) i,
  ];
  int? get firstRow =>
      usable.where((i) => i >= stripCount).firstOrNull ?? usable.firstOrNull;
}

/// Draws one [KitMenuLevel] and reports the mouse; whoever holds the
/// levels decides what happens.
class KitMenuPanel extends StatelessWidget {
  const KitMenuPanel({
    super.key,
    required this.level,
    required this.style,
    required this.window,
    required this.active,
    required this.openRow,
    required this.onHover,
    required this.onLeave,
    required this.onActivate,
  });

  final KitMenuLevel level;
  final KitMenuStyle style;

  /// The room there is, in this overlay's own pixels.
  final Size window;

  /// Whether the keyboard is in this level.
  final bool active;

  /// The row whose submenu is open.
  final int? openRow;
  final void Function(int row, Offset globalPosition) onHover;
  final ValueChanged<int> onLeave;
  final ValueChanged<int> onActivate;

  @override
  Widget build(BuildContext context) {
    final s = style;
    final hasStrip = level.stripCount > 0;
    final list = level.rows.skip(level.stripCount);
    final height =
        2 +
        2 * s.padding +
        (hasStrip ? s.stripHeight + 9 : 0) +
        list.fold(
          0.0,
          (h, e) =>
              h +
              (e is KitMenuSeparator
                  ? s.separatorHeight
                  : s.rowHeight + s.rowGap),
        );
    // The strip stays next to the pointer.
    final room = _room(context, window);
    final up = _opensUp(level.side, level.anchor, height, room, s.belowGap);
    final line = Divider(height: 9, thickness: 1, color: s.line);
    final strip = Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.x1),
      child: Wrap(
        // A second line with large text in a narrow window.
        children: [
          for (var i = 0; i < level.stripCount; i++) _stripButton(context, i),
        ],
      ),
    );
    final items = list.whereType<KitMenuItem>();
    final marks = items.any((e) => e.mark != null);
    final icons = items.any((e) => e.icon != null || e.art != null);
    final arrow = level.side == KitMenuSide.below ? s.arrow : null;
    final panel = CustomSingleChildLayout(
      delegate: _MenuPlace(
        level.anchor,
        level.side,
        room,
        s.padding,
        s.belowGap,
        centered: arrow != null,
      ),
      child: _FadeIn(
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          child: Container(
            key: level.panelKey,
            constraints: BoxConstraints(
              minWidth: hasStrip ? s.stripMinWidth : s.minWidth,
              maxWidth: s.maxWidth,
            ),
            padding: EdgeInsets.symmetric(vertical: s.padding),
            decoration: BoxDecoration(
              color: s.background,
              borderRadius: BorderRadius.circular(s.radius),
              border: Border.all(color: s.border),
              boxShadow: s.shadow,
            ),
            child: Material(
              type: MaterialType.transparency,
              child: IntrinsicWidth(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (hasStrip && !up) ...[strip, line],
                    Flexible(
                      child: _Rows(
                        color: s.quietText,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (
                              var i = level.stripCount;
                              i < level.rows.length;
                              i++
                            )
                              level.item(i) == null
                                  ? Divider(
                                      height: s.separatorHeight,
                                      thickness: 1,
                                      indent: s.separatorInset,
                                      endIndent: s.separatorInset,
                                      color: s.line,
                                    )
                                  : _row(
                                      context,
                                      i,
                                      marks: marks,
                                      icons: icons,
                                    ),
                          ],
                        ),
                      ),
                    ),
                    if (hasStrip && up) ...[line, strip],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (arrow == null) return panel;
    // Not at a round corner of a menu that the edge of the window holds back.
    final corner = s.radius + s.belowGap;
    final at = level.anchor.center.dx.clamp(
      room.left + corner,
      max(room.left + corner, room.right - corner),
    );
    return Stack(
      children: [
        panel,
        Positioned(
          left: at - s.belowGap,
          // Over the line around the menu.
          top: up ? level.anchor.top - s.belowGap - 1 : level.anchor.bottom + 1,
          width: 2 * s.belowGap,
          height: s.belowGap,
          child: IgnorePointer(
            child: _FadeIn(child: arrow(context, up: up)),
          ),
        ),
      ],
    );
  }

  /// What a row and a strip button share: highlight, pointer, semantics, tip.
  Widget _target(
    BuildContext context,
    int i, {
    required EdgeInsets margin,
    required BoxConstraints constraints,
    required EdgeInsets padding,
    required Widget child,
  }) {
    final item = level.item(i)!;
    final tip = item.blocked ?? item.tooltip;
    Widget box = Padding(
      padding: margin,
      child: AnimatedContainer(
        duration: motionDuration(context, _fast),
        constraints: constraints,
        padding: padding,
        decoration: BoxDecoration(
          color: _lit(i)
              ? style.highlight
              : style.highlight.withValues(alpha: 0),
          borderRadius: BorderRadius.circular(style.rowRadius),
        ),
        child: child,
      ),
    );
    if (tip != null) {
      box = Tooltip(
        message: tip,
        excludeFromSemantics: true,
        waitDuration: const Duration(milliseconds: 300),
        child: box,
      );
    }
    return Semantics(
      key: level.rowKeys[i],
      container: true,
      button: true,
      enabled: item.enabled,
      focused: active && level.cursor == i,
      checked: item.mark == null ? null : item.on,
      inMutuallyExclusiveGroup: item.mark == CommandMark.radio,
      label: item.label,
      hint: tip,
      onTap: item.enabled ? () => onActivate(i) : null,
      child: ExcludeSemantics(
        child: MouseRegion(
          onHover: (e) => onHover(i, e.position),
          onExit: (_) => onLeave(i),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onActivate(i),
            child: box,
          ),
        ),
      ),
    );
  }

  bool _lit(int i) => level.cursor == i || openRow == i;

  Color _colorOf(int i, Color normal) => !level.item(i)!.enabled
      ? style.offText
      : _lit(i)
      ? style.highlightedText ?? normal
      : normal;

  Widget _icon(KitMenuItem item, Color color) =>
      item.icon == null && item.art == null
      ? SizedBox(width: style.iconSize)
      : _drawn(item.icon, item.art, style.iconSize, color);

  Widget _ring(bool on, Color color) => Container(
    width: style.checkSize,
    height: style.checkSize,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: style.quietText, width: 1.5),
    ),
    child: on
        ? Container(
            width: style.checkSize / 2,
            height: style.checkSize / 2,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          )
        : null,
  );

  static Widget _drawn(IconData? icon, Widget? art, double size, Color color) =>
      art == null
      ? Icon(icon, size: size, color: color)
      : IconTheme.merge(
          data: IconThemeData(size: size, color: color),
          child: art,
        );

  Widget _stripButton(BuildContext context, int i) {
    final item = level.item(i)!;
    final color = _colorOf(i, style.text);
    return _target(
      context,
      i,
      margin: EdgeInsets.zero,
      constraints: BoxConstraints(minWidth: 52, minHeight: style.stripHeight),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _icon(item, color),
          const SizedBox(height: 3),
          Text(
            item.label,
            maxLines: 1,
            style: TextStyle(fontSize: style.fontSize - 1, color: color),
          ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    int i, {
    required bool marks,
    required bool icons,
  }) {
    final s = style;
    final item = level.item(i)!;
    final color = _colorOf(i, s.text);
    final quiet = _colorOf(i, s.quietText);
    if (item.isBack) {
      return _target(
        context,
        i,
        margin: EdgeInsets.symmetric(
          horizontal: s.rowInset,
          vertical: s.rowGap / 2,
        ),
        constraints: BoxConstraints.tightFor(height: s.rowHeight),
        padding: EdgeInsets.symmetric(horizontal: s.rowPadding),
        child: Row(
          children: [
            _drawn(Icons.arrow_back, s.backArt, s.submenuIconSize, quiet),
            Expanded(
              child: Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: s.fontSize,
                  color: color,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            SizedBox(width: s.submenuIconSize),
          ],
        ),
      );
    }
    return _target(
      context,
      i,
      margin: EdgeInsets.symmetric(
        horizontal: s.rowInset,
        vertical: s.rowGap / 2,
      ),
      constraints: BoxConstraints.tightFor(height: s.rowHeight),
      padding: EdgeInsets.symmetric(horizontal: s.rowPadding),
      child: Row(
        children: [
          if (marks)
            SizedBox(
              width: s.checkSize + 8,
              child: s.radioRing && item.mark == CommandMark.radio
                  ? Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: _ring(item.on, color),
                    )
                  : !item.on
                  ? null
                  : item.mark == CommandMark.check
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: _drawn(
                        s.checkIcon,
                        s.checkArt,
                        s.checkSize,
                        color,
                      ),
                    )
                  : Align(
                      alignment: const Alignment(-.6, 0),
                      child: Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
            ),
          if (icons &&
              (s.iconSpace || item.icon != null || item.art != null)) ...[
            _icon(item, color),
            SizedBox(width: s.iconGap),
          ],
          Expanded(
            child: Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: s.fontSize, color: color),
            ),
          ),
          if (item.shortcut case final shortcut?) ...[
            const SizedBox(width: Space.x5),
            Text(
              shortcut,
              style: TextStyle(fontSize: s.fontSize, color: quiet),
            ),
          ],
          if (item.children != null) ...[
            const SizedBox(width: Space.x4),
            _drawn(s.submenuIcon, s.submenuArt, s.submenuIconSize, quiet),
          ],
        ],
      ),
    );
  }
}

/// The rows of a menu, with a scrollbar that stays in sight while there is more
/// than fits: without it nobody would look for the rest.
class _Rows extends StatefulWidget {
  const _Rows({required this.color, required this.child});
  final Color color;
  final Widget child;

  @override
  State<_Rows> createState() => _RowsState();
}

class _RowsState extends State<_Rows> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RawScrollbar(
    controller: _scroll,
    thumbVisibility: true,
    thickness: 3,
    radius: const Radius.circular(Radii.full),
    thumbColor: widget.color.withValues(alpha: .7),
    child: ScrollConfiguration(
      // Not the platform's own bar on top of this one.
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: SingleChildScrollView(
        controller: _scroll,
        primary: false,
        child: widget.child,
      ),
    ),
  );
}

class _FadeIn extends StatelessWidget {
  const _FadeIn({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: motionDuration(context, _fast),
    builder: (_, v, child) => Opacity(opacity: v, child: child),
    child: child,
  );
}

/// Where in the [window] a menu can be: clear of the bars of the system, where a
/// finger that means to scroll would go home instead, and of its keyboard.
Rect _room(BuildContext context, Size window) {
  final bars = MediaQuery.viewPaddingOf(context);
  final keys = MediaQuery.viewInsetsOf(context).bottom;
  return Rect.fromLTRB(
    bars.left + kKitMenuEdge,
    bars.top + kKitMenuEdge,
    window.width - bars.right - kKitMenuEdge,
    window.height - max(bars.bottom, keys) - kKitMenuEdge,
  );
}

bool _opensUp(
  KitMenuSide side,
  Rect anchor,
  double height,
  Rect room,
  double belowGap,
) {
  final gap = side == KitMenuSide.below ? belowGap : 0;
  final below = room.bottom - anchor.bottom - gap;
  final above = anchor.top - room.top - gap;
  return side != KitMenuSide.beside && height > below && height <= above;
}

/// Puts a menu by its anchor, turned round or nudged to stay in the window.
class _MenuPlace extends SingleChildLayoutDelegate {
  const _MenuPlace(
    this.anchor,
    this.side,
    this.room,
    this.padding,
    this.gap, {
    required this.centered,
  });
  final Rect anchor;
  final KitMenuSide side;
  final Rect room;

  /// Above the first row.
  final double padding;

  /// Between the anchor and a menu below or above it.
  final double gap;

  /// In the middle of the anchor, for a menu below or above it.
  final bool centered;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints box) {
    var height = room.height;
    if (side == KitMenuSide.below) {
      // A long menu scrolls rather than cover the button it belongs to.
      final below = room.bottom - anchor.bottom - gap;
      final above = anchor.top - room.top - gap;
      height = max(below, above);
    }
    return BoxConstraints(
      maxWidth: max(0, room.width),
      maxHeight: max(0, height),
    );
  }

  @override
  Offset getPositionForChild(Size window, Size menu) {
    double keep(double at, double size, double from, double to) =>
        at.clamp(from, max(from, to - size));
    final right = room.right;
    final up = _opensUp(side, anchor, menu.height, room, gap);
    final (x, y) = switch (side) {
      KitMenuSide.point => (
        anchor.left + menu.width > right
            ? anchor.left - menu.width
            : anchor.left,
        up ? anchor.top - menu.height : anchor.top,
      ),
      KitMenuSide.below => (
        centered ? anchor.center.dx - menu.width / 2 : anchor.left,
        up ? anchor.top - gap - menu.height : anchor.bottom + gap,
      ),
      // Overlaps its parent a little; the first row lines up with the owner.
      KitMenuSide.beside => (
        anchor.right - 4 + menu.width > right &&
                anchor.left + 4 - menu.width >= room.left
            ? anchor.left + 4 - menu.width
            : anchor.right - 4,
        anchor.top - padding - 1,
      ),
    };
    return Offset(
      keep(x, menu.width, room.left, right),
      keep(y, menu.height, room.top, room.bottom),
    );
  }

  @override
  bool shouldRelayout(_MenuPlace old) =>
      old.anchor != anchor ||
      old.side != side ||
      old.room != room ||
      old.padding != padding ||
      old.gap != gap ||
      old.centered != centered;
}
