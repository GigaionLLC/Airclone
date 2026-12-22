import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/motion.dart';
import '../theme/tokens.dart';
import 'explorer_form.dart';
import 'explorer_icons.dart';
import 'explorer_nav_pane_label.dart';
import '../layout_kit/places.dart';
import 'explorer_nav_pane_tree.dart';
import '../layout_kit/place_drop.dart';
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
    required this.current,
    required this.ring,
    required this.onOpen,
    required this.onNewTab,
    required this.onToggle,
    required this.onMenu,
    required this.onDrop,
  });

  final ExplorerNavItem item;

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
  final ExplorerPlaceDrop? onDrop;

  @override
  State<ExplorerNavPaneRow> createState() => _ExplorerNavPaneRowState();
}

class _ExplorerNavPaneRowState extends State<ExplorerNavPaneRow> {
  bool _hover = false;

  Widget _icon(ExplorerStyle s) {
    final item = widget.item;
    Widget glyph(IconData data, Color color) =>
        Icon(data, size: 16, color: color);
    return switch (item.kind) {
      ExplorerNavKind.thisPc => glyph(
        FluentIcons.desktop_16_regular,
        s.c.primary,
      ),
      ExplorerNavKind.cloud => glyph(FluentIcons.cloud_16_regular, s.c.primary),
      ExplorerNavKind.addRemote => glyph(
        FluentIcons.add_16_regular,
        widget.onOpen == null ? s.c.textFaint : s.c.textMuted,
      ),
      ExplorerNavKind.place => explorerIconOf(item.place!, 16),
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
            semanticsLabel: 'Loading ${item.label}',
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
          onLongPressStart: item.kind != ExplorerNavKind.place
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

  Widget _content(ExplorerStyle s, ExplorerNavItem item, bool enabled) {
    final problem = item.kind == ExplorerNavKind.problem;
    final arrow = ExplorerSizing.of(context).touch
        ? ExplorerSizing.touching
        : 20.0;
    return LayoutBuilder(
      builder: (context, box) {
        // Deep folders stop indenting before the name runs out of room.
        final indent = (item.depth * Space.x4).clamp(
          0.0,
          (box.maxWidth - 90 - arrow).clamp(0.0, double.infinity),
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
                  child: _chevron(s),
                ),
              ),
              const SizedBox(width: 2),
              _icon(s),
              const SizedBox(width: Space.x2),
              Expanded(
                child: ExplorerPlaceLabel(
                  item.label,
                  style: TextStyle(
                    fontSize: 12,
                    color: !enabled
                        ? s.c.textFaint
                        : problem || item.kind == ExplorerNavKind.addRemote
                        ? s.c.textMuted
                        : s.c.text,
                  ),
                ),
              ),
              // The row itself is the button (Enter works on it too).
              if (problem) ...[
                Text(
                  'Retry',
                  style: TextStyle(fontSize: 12, color: s.c.primary),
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
Widget explorerIconOf(ExplorerPlace place, double size) => place.path.isNotEmpty
    ? ExplorerFileIcon.folder(size: size)
    : ExplorerPlaceIcon(
        remote: place.remote,
        kind: place.localKind,
        size: size,
      );
