import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';

import '../commands/command.dart' show CommandMark;
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../explorer/explorer_form.dart';
import '../explorer/explorer_style.dart';

/// One line of a menu.
sealed class ExplorerMenuEntry {
  const ExplorerMenuEntry();
}

class ExplorerMenuSeparator extends ExplorerMenuEntry {
  const ExplorerMenuSeparator();
}

class ExplorerMenuItem extends ExplorerMenuEntry {
  const ExplorerMenuItem({
    required this.label,
    this.icon,
    this.shortcut,
    this.blocked,
    this.tooltip,
    this.mark,
    this.on = false,
    this.children,
    this.onSelected,
  });

  final String label;
  final IconData? icon;
  final String? shortcut;

  /// Why the row cannot be used now; null when it can.
  final String? blocked;
  final String? tooltip;
  final CommandMark? mark;
  final bool on;

  /// The rows of its submenu, asked for when that opens.
  final List<ExplorerMenuEntry> Function()? children;

  /// Runs after the menu has closed and focus is back where it was.
  final VoidCallback? onSelected;

  bool get enabled => blocked == null;
}

/// Which way a menu opens from its anchor.
enum ExplorerMenuSide { point, below, beside }

/// The closest a menu gets to the window's edge.
const double kExplorerMenuEdge = 8;
const double _padding = 3; // above and below the rows
const Duration _fast = Duration(milliseconds: 83);

/// An open menu or submenu, and which of its rows is highlighted.
class ExplorerMenuLevel {
  ExplorerMenuLevel({
    required this.anchor,
    required this.side,
    required List<ExplorerMenuEntry> items,
    List<ExplorerMenuItem> strip = const [],
    this.owner,
  }) : stripCount = strip.length,
       rows = [...strip, ...items];

  final Rect anchor;
  final ExplorerMenuSide side;

  /// The strip buttons first, then the list.
  final List<ExplorerMenuEntry> rows;
  final int stripCount;

  /// The row of the parent menu this submenu belongs to.
  final int? owner;

  final panelKey = GlobalKey();
  late final rowKeys = [for (final _ in rows) GlobalKey()];

  /// The highlighted row.
  int? cursor;

  ExplorerMenuItem? item(int i) => switch (rows[i]) {
    final ExplorerMenuItem item => item,
    ExplorerMenuSeparator() => null,
  };
  bool canUse(int i) => item(i)?.enabled ?? false;
  List<int> get usable => [
    for (var i = 0; i < rows.length; i++)
      if (canUse(i)) i,
  ];
  int? get firstRow =>
      usable.where((i) => i >= stripCount).firstOrNull ?? usable.firstOrNull;
}

/// Draws one [ExplorerMenuLevel] and reports the mouse; whoever holds the
/// levels decides what happens.
class ExplorerMenuPanel extends StatelessWidget {
  const ExplorerMenuPanel({
    super.key,
    required this.level,
    required this.window,
    required this.active,
    required this.openRow,
    required this.onHover,
    required this.onLeave,
    required this.onActivate,
  });

  final ExplorerMenuLevel level;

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
    final s = ExplorerStyle.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scale = max(1.0, MediaQuery.textScalerOf(context).scale(12) / 12);
    final hasStrip = level.stripCount > 0;
    final list = level.rows.skip(level.stripCount);
    final rowHeight = max(ExplorerSizing.of(context).menuRow, 28 * scale);
    final height =
        2 +
        2 * _padding +
        (hasStrip ? 52 * scale + 9 : 0) +
        list.fold(
          0.0,
          (h, e) => h + (e is ExplorerMenuSeparator ? 7 : rowHeight + 4),
        );
    // The strip stays next to the pointer.
    final room = _room(context, window);
    final up = _opensUp(level.side, level.anchor, height, room);
    final line = Divider(height: 9, thickness: 1, color: s.c.border);
    final strip = Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.x1),
      child: Wrap(
        // A second line with large text in a narrow window.
        children: [
          for (var i = 0; i < level.stripCount; i++)
            _stripButton(context, s, i, 52 * scale),
        ],
      ),
    );
    final items = list.whereType<ExplorerMenuItem>();
    final marks = items.any((e) => e.mark != null);
    final icons = items.any((e) => e.icon != null);
    return CustomSingleChildLayout(
      delegate: _MenuPlace(level.anchor, level.side, room),
      child: _FadeIn(
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          child: Container(
            key: level.panelKey,
            constraints: BoxConstraints(
              minWidth: hasStrip ? 276 : 180,
              maxWidth: 380,
            ),
            padding: const EdgeInsets.symmetric(vertical: _padding),
            decoration: BoxDecoration(
              color: s.flyout,
              borderRadius: BorderRadius.circular(Radii.md),
              border: Border.all(
                color: Colors.black.withValues(alpha: dark ? .4 : .09),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? .3 : .16),
                  blurRadius: 16,
                  offset: const Offset(0, 8),
                ),
              ],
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
                        color: s.c.textMuted,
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
                                      height: 7,
                                      thickness: 1,
                                      color: s.c.border,
                                    )
                                  : _row(
                                      context,
                                      s,
                                      i,
                                      rowHeight,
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
  }

  /// What a row and a strip button share: highlight, pointer, semantics, tip.
  Widget _target(
    BuildContext context,
    ExplorerStyle s,
    int i, {
    required EdgeInsets margin,
    required BoxConstraints constraints,
    required EdgeInsets padding,
    required Widget child,
  }) {
    final item = level.item(i)!;
    final lit = level.cursor == i || openRow == i;
    final tip = item.blocked ?? item.tooltip;
    Widget box = Padding(
      padding: margin,
      child: AnimatedContainer(
        duration: motionDuration(context, _fast),
        constraints: constraints,
        padding: padding,
        decoration: BoxDecoration(
          color: lit ? s.hover : s.hover.withValues(alpha: 0),
          borderRadius: BorderRadius.circular(Radii.sm),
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

  Widget _stripButton(
    BuildContext context,
    ExplorerStyle s,
    int i,
    double height,
  ) {
    final item = level.item(i)!;
    final color = item.enabled ? s.c.text : s.c.textFaint;
    return _target(
      context,
      s,
      i,
      margin: EdgeInsets.zero,
      constraints: BoxConstraints(minWidth: 52, minHeight: height),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ExplorerCommandGlyph(item.icon, color: color),
          const SizedBox(height: 3),
          Text(
            item.label,
            maxLines: 1,
            style: TextStyle(fontSize: 11, color: color),
          ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    ExplorerStyle s,
    int i,
    double height, {
    required bool marks,
    required bool icons,
  }) {
    final item = level.item(i)!;
    final color = item.enabled ? s.c.text : s.c.textFaint;
    final quiet = item.enabled ? s.c.textMuted : s.c.textFaint;
    return _target(
      context,
      s,
      i,
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      constraints: BoxConstraints.tightFor(height: height),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          if (marks)
            SizedBox(
              width: 24,
              child: !item.on
                  ? null
                  : item.mark == CommandMark.check
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: Icon(
                        FluentIcons.checkmark_16_regular,
                        size: 16,
                        color: color,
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
          if (icons) ...[
            ExplorerCommandGlyph(item.icon, color: color),
            const SizedBox(width: 11),
          ],
          Expanded(
            child: Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: color),
            ),
          ),
          if (item.shortcut case final shortcut?) ...[
            const SizedBox(width: Space.x5),
            Text(shortcut, style: TextStyle(fontSize: 12, color: quiet)),
          ],
          if (item.children != null) ...[
            const SizedBox(width: Space.x4),
            Icon(FluentIcons.chevron_right_12_regular, size: 12, color: quiet),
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

/// An 18 px command icon, or the room for one.
class ExplorerCommandGlyph extends StatelessWidget {
  const ExplorerCommandGlyph(this.icon, {super.key, required this.color});
  final IconData? icon;
  final Color color;

  @override
  Widget build(BuildContext context) => icon == null
      ? const SizedBox(width: 18)
      : Icon(icon, size: 18, color: color);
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
    bars.left + kExplorerMenuEdge,
    bars.top + kExplorerMenuEdge,
    window.width - bars.right - kExplorerMenuEdge,
    window.height - max(bars.bottom, keys) - kExplorerMenuEdge,
  );
}

bool _opensUp(ExplorerMenuSide side, Rect anchor, double height, Rect room) {
  final gap = side == ExplorerMenuSide.below ? 4 : 0;
  final below = room.bottom - anchor.bottom - gap;
  final above = anchor.top - room.top - gap;
  return side != ExplorerMenuSide.beside && height > below && height <= above;
}

/// Puts a menu by its anchor, turned round or nudged to stay in the window.
class _MenuPlace extends SingleChildLayoutDelegate {
  const _MenuPlace(this.anchor, this.side, this.room);
  final Rect anchor;
  final ExplorerMenuSide side;
  final Rect room;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints box) {
    var height = room.height;
    if (side == ExplorerMenuSide.below) {
      // A long menu scrolls rather than cover the button it belongs to.
      final below = room.bottom - anchor.bottom - 4;
      final above = anchor.top - room.top - 4;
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
    final up = _opensUp(side, anchor, menu.height, room);
    final (x, y) = switch (side) {
      ExplorerMenuSide.point => (
        anchor.left + menu.width > right
            ? anchor.left - menu.width
            : anchor.left,
        up ? anchor.top - menu.height : anchor.top,
      ),
      ExplorerMenuSide.below => (
        anchor.left,
        up ? anchor.top - 4 - menu.height : anchor.bottom + 4,
      ),
      // Overlaps its parent a little; the first row lines up with the owner.
      ExplorerMenuSide.beside => (
        anchor.right - 4 + menu.width > right &&
                anchor.left + 4 - menu.width >= room.left
            ? anchor.left + 4 - menu.width
            : anchor.right - 4,
        anchor.top - _padding - 1,
      ),
    };
    return Offset(
      keep(x, menu.width, room.left, right),
      keep(y, menu.height, room.top, room.bottom),
    );
  }

  @override
  bool shouldRelayout(_MenuPlace old) =>
      old.anchor != anchor || old.side != side || old.room != room;
}
