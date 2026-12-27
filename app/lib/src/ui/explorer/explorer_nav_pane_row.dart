import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../state/display_name.dart';
import '../layout_kit/places.dart';
import '../overflow_name.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import 'explorer_form.dart';
import 'explorer_home.dart';
import 'explorer_icons.dart';
import 'explorer_nav_pane_label.dart';
import 'explorer_nav_pane_tree.dart';
import 'explorer_place_drop.dart';
import 'explorer_style.dart';

/// How long colors take to change under the pointer.
Duration explorerHoverTime(BuildContext context) =>
    motionDuration(context, const Duration(milliseconds: 83));

/// Whether focus is arriving by Tab, so a focus ring should show at once.
bool explorerTabbing() => HardwareKeyboard.instance.logicalKeysPressed.any(
  {LogicalKeyboardKey.tab, LogicalKeyboardKey.f6}.contains,
);

/// One row of the navigation pane, whatever it stands for.
class ExplorerNavPaneRow extends StatefulWidget {
  const ExplorerNavPaneRow({
    super.key,
    required this.item,
    required this.height,
    required this.current,
    required this.ring,
    required this.onOpen,
    required this.onNewTab,
    required this.onToggle,
    required this.onMenu,
    required this.onDrop,
  });

  final ExplorerNavItem item;

  /// Of a row whose name has one line or two. What stands beside the name is in
  /// the middle of this.
  final double height;

  /// This row is where the active pane is (or its closest visible ancestor).
  final bool current;

  /// The keyboard is on this row.
  final bool ring;

  /// Null for a row that can do nothing now.
  final VoidCallback? onOpen;
  final VoidCallback onNewTab;
  final VoidCallback onToggle;
  final ValueChanged<Offset> onMenu;

  /// Null does what the label under the pointer says.
  final KitPlaceDrop? onDrop;

  /// How far in the arrow of a row in [width] starts. Deep folders stop
  /// indenting before the name runs out of room.
  static double _indent(double width, int depth, double arrow) =>
      (depth * Space.x4).clamp(
        0.0,
        (width - 136 - arrow).clamp(0.0, double.infinity),
      );

  static double _arrow(BuildContext context) =>
      ExplorerSizing.of(context).touch ? ExplorerSizing.touching : 20.0;

  /// The room for the name of [item] in a row that is [width] wide.
  static double nameRoom(
    BuildContext context,
    ExplorerNavItem item,
    double width,
  ) {
    final arrow = _arrow(context);
    return width -
        _indent(width, item.depth, arrow) -
        arrow -
        (2 * Space.x1 + 2 + _iconSize + Space.x2);
  }

  /// The width of a row below Cloud in which a name gets the room [name].
  static double widthFor(BuildContext context, double name) =>
      name +
      Space.x4 +
      _arrow(context) +
      (2 * Space.x1 + 2 + _iconSize + Space.x2);

  static const _iconSize = 16.0;
  static const nameSize = 12.0;

  @override
  State<ExplorerNavPaneRow> createState() => _ExplorerNavPaneRowState();
}

class _ExplorerNavPaneRowState extends State<ExplorerNavPaneRow> {
  bool _hover = false;

  Widget _icon(ExplorerStyle s) {
    final item = widget.item;
    Widget glyph(IconData data, Color color) =>
        Icon(data, size: ExplorerNavPaneRow._iconSize, color: color);
    return switch (item.kind) {
      ExplorerNavKind.thisPc => const ExplorerHomeIcon(
        size: ExplorerNavPaneRow._iconSize,
      ),
      ExplorerNavKind.pins => glyph(FluentIcons.pin_16_regular, s.c.primary),
      ExplorerNavKind.explorer => glyph(
        FluentIcons.folder_16_regular,
        s.c.primary,
      ),
      ExplorerNavKind.cloud => glyph(FluentIcons.cloud_16_regular, s.c.primary),
      ExplorerNavKind.addRemote => glyph(
        FluentIcons.add_16_regular,
        widget.onOpen == null ? s.c.textFaint : s.c.textMuted,
      ),
      ExplorerNavKind.quickConnect => glyph(
        FluentIcons.flash_16_regular,
        widget.onOpen == null ? s.c.textFaint : s.c.primary,
      ),
      ExplorerNavKind.place => explorerIconOf(item.place!, 16),
      ExplorerNavKind.folder => glyph(
        FluentIcons.folder_16_regular,
        s.c.textMuted,
      ),
      _ => glyph(FluentIcons.warning_16_regular, s.c.textMuted),
    };
  }

  Widget _chevron(ExplorerStyle s) {
    final item = widget.item;
    if (item.loading) {
      return Center(
        child: SizedBox.square(
          dimension: 10,
          child: CircularProgressIndicator(
            strokeWidth: 1.5,
            color: s.c.primary,
            semanticsLabel: 'Loading ${displayName(item.label)}',
          ),
        ),
      );
    }
    if (!item.canExpand) return const SizedBox();
    return Tooltip(
      message: item.expanded ? 'Collapse' : 'Expand',
      waitDuration: const Duration(milliseconds: 500),
      child: Center(
        child: Icon(
          item.expanded
              ? FluentIcons.chevron_down_12_regular
              : FluentIcons.chevron_right_12_regular,
          size: 10,
          color: s.c.textMuted,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    final item = widget.item;
    if (item.kind == ExplorerNavKind.hint) return _hint(context, s, item);
    final enabled = widget.onOpen != null;
    final row = Semantics(
      button: true,
      enabled: enabled,
      selected: widget.current,
      expanded: item.canExpand ? item.expanded : null,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onOpen,
          onTertiaryTapUp: (_) => widget.onNewTab(),
          onSecondaryTapUp: (d) => widget.onMenu(d.globalPosition),
          onLongPressStart:
              item.kind != ExplorerNavKind.place &&
                  item.kind != ExplorerNavKind.folder &&
                  !item.isHeading
              ? null
              : (d) => widget.onMenu(d.globalPosition),
          child: AnimatedContainer(
            duration: explorerHoverTime(context),
            margin: const EdgeInsets.symmetric(vertical: 1),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Radii.sm),
              border: widget.ring
                  ? Border.all(color: s.c.text, width: 1.5)
                  : null,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Radii.sm),
              color: widget.current
                  ? s.itemSelected
                  : _hover && enabled
                  ? s.itemHover
                  : s.itemHover.withValues(alpha: 0),
            ),
            child: Stack(
              children: [
                if (widget.current)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      width: 3,
                      height: 16,
                      decoration: BoxDecoration(
                        color: s.c.primary,
                        borderRadius: BorderRadius.circular(Radii.full),
                      ),
                    ),
                  ),
                Positioned.fill(child: _content(s, item, enabled)),
              ],
            ),
          ),
        ),
      ),
    );
    if (item.kind == ExplorerNavKind.place) {
      return ExplorerPlaceDropArea(
        place: item.place,
        onDrop: widget.onDrop,
        borderRadius: BorderRadius.circular(Radii.sm),
        child: row,
      );
    }
    final detail = item.detail;
    return detail == null
        ? row
        : Tooltip(
            message: detail,
            waitDuration: const Duration(milliseconds: 500),
            child: row,
          );
  }

  /// Says what can be here, and does nothing.
  Widget _hint(BuildContext context, ExplorerStyle s, ExplorerNavItem item) =>
      Padding(
        padding: EdgeInsets.only(
          left: Space.x4 + ExplorerNavPaneRow._arrow(context),
          right: Space.x1,
        ),
        child: Align(
          alignment: Alignment.centerLeft,
          child: OverflowName(
            item.label,
            style: TextStyle(
              fontSize: ExplorerNavPaneRow.nameSize,
              color: s.c.textMuted,
            ),
          ),
        ),
      );

  Widget _content(ExplorerStyle s, ExplorerNavItem item, bool enabled) {
    final problem = item.kind == ExplorerNavKind.problem;
    final arrow = ExplorerNavPaneRow._arrow(context);
    // The margin of the colored shape is not part of it.
    final line = widget.height - 2;
    Widget beside(Widget child) => SizedBox(
      height: line,
      child: Center(widthFactor: 1, child: child),
    );
    final style = TextStyle(
      fontSize: ExplorerNavPaneRow.nameSize,
      color: !enabled
          ? s.c.textFaint
          : problem ||
                item.kind == ExplorerNavKind.addRemote ||
                item.kind == ExplorerNavKind.quickConnect
          ? s.c.textMuted
          : s.c.text,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final indent = ExplorerNavPaneRow._indent(
          box.maxWidth,
          item.depth,
          arrow,
        );
        return Padding(
          padding: EdgeInsets.only(left: Space.x1 + indent, right: Space.x1),
          child: Row(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: item.canExpand || item.loading ? widget.onToggle : null,
                child: SizedBox(
                  width: arrow,
                  height: double.infinity,
                  child: Center(
                    child: SizedBox(height: line, child: _chevron(s)),
                  ),
                ),
              ),
              const SizedBox(width: 2),
              beside(_icon(s)),
              const SizedBox(width: Space.x2),
              Expanded(
                child: item.whole
                    ? OverflowName(item.label, style: style, rowHeight: line)
                    : SizedBox(
                        height: line,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: ExplorerPlaceLabel(item.label, style: style),
                        ),
                      ),
              ),
              // The row itself is the button (Enter works on it too).
              if (problem) ...[
                beside(
                  Text(
                    'Retry',
                    style: TextStyle(fontSize: 12, color: s.c.primary),
                  ),
                ),
                const SizedBox(width: Space.x1),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// The icon of [place]: a folder's own, or the one for what it is the top of.
Widget explorerIconOf(KitPlace place, double size) => place.path.isNotEmpty
    ? ExplorerFileIcon.folder(size: size)
    : ExplorerPlaceIcon(
        remote: place.remote,
        kind: place.localKind,
        size: size,
      );
