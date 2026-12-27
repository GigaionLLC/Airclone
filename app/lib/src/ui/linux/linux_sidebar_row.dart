import 'dart:math' show min;

import 'package:flutter/material.dart';

import '../../state/display_name.dart';
import '../overflow_name.dart';
import 'linux_button.dart' show linuxFrame;
import 'linux_icons.dart';
import 'linux_style.dart';

/// A place of the side bar, whose name is always whole. The keys that go from one to the next are those of
/// `LinuxSidebar`.
class LinuxSidebarRow extends StatefulWidget {
  const LinuxSidebarRow({
    super.key,
    required this.glyph,
    required this.label,
    this.open = false,
    this.pale = false,
    this.tooltip,
    this.state,
    this.note,
    this.icon,
    this.trailing = const [],
    this.focusNode,
    this.depth = 0,
    this.expanded,
    required this.onTap,
    this.onNewTab,
    this.onMenu,
  });

  final Glyph glyph;
  final String label;

  /// It is the open folder, or the nearest place above it.
  final bool open;

  /// In how many folders of remotes it is.
  final int depth;

  /// Whether a folder of remotes is unfolded; null for all else, and an empty one.
  final bool? expanded;

  /// It cannot take the files that are being dragged.
  final bool pale;

  /// Where it is, in full.
  final String? tooltip;

  /// What a screen reader says after the name, such as "Needs a new sign-in".
  final String? state;

  /// Behind the name, in a paler color, where there is room for both.
  final String? note;

  /// In the place of [glyph], as large as that.
  final Widget? icon;

  /// At the end of the row; see [LinuxRowButton].
  final List<Widget> trailing;
  final FocusNode? focusNode;
  final VoidCallback onTap;

  /// A middle click.
  final VoidCallback? onNewTab;

  /// Right-click or a long press, at a point of the screen.
  final ValueChanged<Offset>? onMenu;

  @override
  State<LinuxSidebarRow> createState() => _LinuxSidebarRowState();
}

class _LinuxSidebarRowState extends State<LinuxSidebarRow> {
  bool _keys = false;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final radius = BorderRadius.circular(LinuxSizes.radius);
    final menu = widget.onMenu;
    final style = s.text(color: s.color.sidebarText);
    final name = Align(
      // As wide as it needs: in a wider box it would stand at the left.
      alignment: AlignmentDirectional.centerStart,
      heightFactor: 1,
      child: OverflowName(
        widget.label,
        style: style,
        // Two lines fit in a row, and only a very long name makes it higher.
        rowHeight: s.size.sidebarRow,
      ),
    );
    Widget row = Semantics(
      container: true,
      button: true,
      selected: widget.open,
      value: widget.state,
      expanded: widget.expanded,
      child: GestureDetector(
        // It would be a second button around the row, with no name.
        excludeFromSemantics: true,
        onTertiaryTapUp: widget.onNewTab == null
            ? null
            : (_) => widget.onNewTab!(),
        onSecondaryTapUp: menu == null ? null : (d) => menu(d.globalPosition),
        onLongPressStart: menu == null ? null : (d) => menu(d.globalPosition),
        child: InkWell(
          focusNode: widget.focusNode,
          onTap: widget.onTap,
          onFocusChange: (has) => setState(
            () => _keys =
                has &&
                FocusManager.instance.highlightMode ==
                    FocusHighlightMode.traditional,
          ),
          borderRadius: radius,
          splashFactory: NoSplash.splashFactory,
          // Never a transparent one: a change to that under the pointer keeps the
          // opacity of the last color, and so paints the row black.
          hoverColor: widget.open ? s.color.sidebarOpen : s.color.sidebarHover,
          focusColor: Colors.transparent,
          child: Ink(
            decoration: BoxDecoration(
              color: widget.open ? s.color.sidebarOpen : null,
              borderRadius: radius,
            ),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration:
                  linuxFrame(s, _keys) ??
                  BoxDecoration(
                    borderRadius: radius,
                    border: s.lines && widget.open
                        ? Border.all(color: s.color.text)
                        : null,
                  ),
              child: Row(
                children: [
                  SizedBox(
                    width:
                        LinuxSizes.sidebarIconStart -
                        LinuxSizes.sidebarInset +
                        14 * min(widget.depth, 6),
                  ),
                  SizedBox.square(
                    dimension: LinuxSizes.sidebarIcon,
                    child:
                        widget.icon ??
                        LinuxIcon(
                          widget.glyph,
                          size: LinuxSizes.sidebarIcon,
                          color: s.color.sidebarText,
                        ),
                  ),
                  const SizedBox(
                    width:
                        LinuxSizes.sidebarText -
                        LinuxSizes.sidebarIconStart -
                        LinuxSizes.sidebarIcon,
                  ),
                  Expanded(
                    child: switch (widget.note) {
                      null || '' => name,
                      final note => LayoutBuilder(
                        builder: (context, box) {
                          final behind = widestName(context, [
                            note,
                          ], style: s.second);
                          final own = widestName(context, [
                            widget.label,
                          ], style: style);
                          return Row(
                            children: [
                              Expanded(child: name),
                              if (own + behind + 8 <= box.maxWidth)
                                ExcludeSemantics(
                                  child: Text(
                                    note,
                                    maxLines: 1,
                                    style: s.second,
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    },
                  ),
                  ...widget.trailing,
                  if (widget.expanded case final open?)
                    LinuxIcon(
                      open ? Glyph.chevronDown : Glyph.chevronRight,
                      size: 12,
                      color: s.color.sidebarText,
                    ),
                  SizedBox(
                    width: widget.trailing.isEmpty
                        ? LinuxSizes.sidebarInset
                        : LinuxSizes.sidebarInset / 2,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (widget.pale) row = Opacity(opacity: .45, child: row);
    if (widget.tooltip case final says?) {
      row = Tooltip(
        message: displayName(says),
        excludeFromSemantics: true,
        child: row,
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: LinuxSizes.sidebarInset,
        vertical: LinuxSizes.sidebarRowGap / 2,
      ),
      child: row,
    );
  }
}

/// A round button at the end of a row, such as the one that unmounts. The
/// keyboard does not stop at it: the menu of the row has the same.
class LinuxRowButton extends StatelessWidget {
  const LinuxRowButton({
    super.key,
    required this.glyph,
    required this.label,
    this.waits = false,
    required this.onPressed,
  });

  final Glyph glyph;
  final String label;

  /// Something goes on that a press stops: a ring turns around the icon.
  final bool waits;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final side = s.size.input == LinuxInput.mouse
        ? s.size.sidebarRow - 8
        : s.size.sidebarRow;
    return ExcludeFocus(
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Semantics(
          container: true,
          button: true,
          label: label,
          child: InkWell(
            onTap: onPressed,
            customBorder: const CircleBorder(),
            splashFactory: NoSplash.splashFactory,
            hoverColor: s.color.pressed,
            child: SizedBox.square(
              dimension: side,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (waits)
                    SizedBox.square(
                      dimension: side - 6,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: s.color.second,
                      ),
                    ),
                  LinuxIcon(
                    waits ? Glyph.close : glyph,
                    size: waits ? 10 : LinuxSizes.sidebarIcon - 2,
                    color: s.color.sidebarText,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A ring that fills up to [value], in the place of an icon.
class LinuxRing extends StatelessWidget {
  const LinuxRing({super.key, required this.value, this.color});

  /// 0 to 1; 0 also while it is not known.
  final double value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.all(1),
        child: CircularProgressIndicator(
          value: value,
          strokeWidth: 2.5,
          color: color ?? s.color.accent,
          backgroundColor: s.color.sidebarText.withValues(alpha: .2),
        ),
      ),
    );
  }
}

/// Between two groups.
class LinuxSidebarLine extends StatelessWidget {
  const LinuxSidebarLine({super.key});

  @override
  Widget build(BuildContext context) => Divider(
    height: 2 * LinuxSizes.groupGap + 1,
    thickness: 1,
    indent: LinuxSizes.sidebarInset,
    endIndent: LinuxSizes.sidebarInset,
    color: LinuxStyle.of(context).color.groupLine,
  );
}

/// Says what can be in an empty group, in the place of its first row.
class LinuxSidebarHint extends StatelessWidget {
  const LinuxSidebarHint(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: LinuxSizes.sidebarInset + LinuxSizes.radius,
      ),
      child: OverflowName(text, rowHeight: s.size.sidebarRow, style: s.second),
    );
  }
}
