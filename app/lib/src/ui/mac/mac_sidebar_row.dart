import 'dart:math' show min;

import 'package:flutter/material.dart';

import '../../rclone/models/remote.dart';
import '../icons/app_icon.dart';
import '../layout_kit/service_logo.dart';
import '../overflow_name.dart';
import 'mac_icons.dart';
import 'mac_style.dart';

/// A row of the side bar. [selected] is always grey here, never blue. The keys
/// of the side bar itself (`MacSidebar`) go from one to the next.
class MacSidebarRow extends StatefulWidget {
  const MacSidebarRow({
    super.key,
    required this.glyph,
    this.remote,
    required this.label,
    this.selected = false,
    required this.accent,
    this.depth = 0,
    this.expanded,
    required this.onTap,
    this.onMenu,
    this.onNewTab,
    this.focusNode,
    this.trailing,
    this.tooltip,
    this.state,
  });

  final Glyph glyph;

  /// The remote this row is the top of. Its logo is in the place of [glyph].
  final Remote? remote;
  final String label;
  final bool selected;

  /// In how many folders of clouds it is.
  final int depth;

  /// Whether a folder of clouds is unfolded; null for all else, and an empty one.
  final bool? expanded;

  /// Its icon has the accent color; that of a disk is grey.
  final bool accent;
  final VoidCallback onTap;
  final void Function(Offset at)? onMenu;

  /// A middle click.
  final VoidCallback? onNewTab;
  final FocusNode? focusNode;

  /// At the right end: how far a transfer is, a button to take a mount away.
  final Widget? trailing;
  final String? tooltip;

  /// What a screen reader says after the name, such as "transferring".
  final String? state;

  @override
  State<MacSidebarRow> createState() => _MacSidebarRowState();
}

class _MacSidebarRowState extends State<MacSidebarRow> {
  bool _ring = false;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    const iconStart =
        MacSizes.sidebarIconCenter -
        MacSizes.sidebarIcon / 2 -
        MacSizes.sidebarInset;
    const textStart =
        MacSizes.sidebarText -
        MacSizes.sidebarIconCenter -
        MacSizes.sidebarIcon / 2;
    final corner = BorderRadius.circular(MacSizes.sidebarRadius);
    final touch = s.size.input != MacInput.mouse;
    final height = s.size.sidebarRow;
    Widget beside(Widget child) => SizedBox(
      height: height,
      child: Center(widthFactor: 1, child: child),
    );
    final name = OverflowName(
      widget.label,
      rowHeight: height,
      style: s.text(
        13,
        color: widget.selected ? s.sidebarSelectedText : s.sidebarText,
        weight: widget.selected ? FontWeight.w600 : FontWeight.w500,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: MacSizes.sidebarInset),
      child: Semantics(
        container: true,
        button: true,
        selected: widget.selected,
        value: widget.state,
        expanded: widget.expanded,
        child: FocusableActionDetector(
          focusNode: widget.focusNode,
          mouseCursor: SystemMouseCursors.basic,
          onShowFocusHighlight: (on) => setState(() => _ring = on),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) => widget.onTap(),
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            onTertiaryTapUp: widget.onNewTab == null
                ? null
                : (_) => widget.onNewTab!(),
            onSecondaryTapUp: widget.onMenu == null
                ? null
                : (d) => widget.onMenu!(d.globalPosition),
            onLongPressStart: widget.onMenu == null || !touch
                ? null
                : (d) => widget.onMenu!(d.globalPosition),
            child: Container(
              padding: EdgeInsetsDirectional.only(
                start: iconStart + 14 * min(widget.depth, 6),
                end: MacSizes.sidebarInset - 2,
              ),
              foregroundDecoration: BoxDecoration(
                borderRadius: corner,
                border: _ring
                    ? Border.all(color: s.accent, width: MacSizes.ring)
                    : null,
              ),
              decoration: BoxDecoration(
                color: widget.selected ? s.sidebarSelection : null,
                borderRadius: corner,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  beside(
                    ServiceLogo(
                      widget.remote,
                      child: MacIcon(
                        widget.glyph,
                        size: MacSizes.sidebarIcon,
                        color: widget.accent ? s.favoriteIcon : s.locationIcon,
                      ),
                    ),
                  ),
                  const SizedBox(width: textStart),
                  Expanded(
                    child: widget.tooltip == null
                        ? name
                        : Tooltip(
                            message: widget.tooltip,
                            excludeFromSemantics: true,
                            waitDuration: const Duration(milliseconds: 700),
                            child: name,
                          ),
                  ),
                  if (widget.trailing case final trailing?) beside(trailing),
                  if (widget.expanded case final open?)
                    beside(
                      MacIcon(
                        open ? Glyph.chevronDown : Glyph.chevronRight,
                        size: 12,
                        color: s.sectionTitle,
                      ),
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

/// The title of a section, which folds it. The arrow shows under the mouse, on
/// the keyboard, and as long as the section is folded.
class MacSidebarTitle extends StatefulWidget {
  const MacSidebarTitle(
    this.text, {
    super.key,
    this.folded = false,
    this.onFold,
    this.onMenu,
    this.focusNode,
  });
  final String text;
  final bool folded;

  /// Null where it cannot be folded.
  final VoidCallback? onFold;
  final void Function(Offset at)? onMenu;
  final FocusNode? focusNode;

  @override
  State<MacSidebarTitle> createState() => _MacSidebarTitleState();
}

class _MacSidebarTitleState extends State<MacSidebarTitle> {
  bool _hover = false;
  bool _ring = false;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final arrow =
        widget.onFold != null &&
        (_hover || _ring || widget.folded || s.size.input != MacInput.mouse);
    return Semantics(
      container: true,
      header: true,
      expanded: widget.onFold == null ? null : !widget.folded,
      child: FocusableActionDetector(
        enabled: widget.onFold != null,
        focusNode: widget.focusNode,
        onShowFocusHighlight: (on) => setState(() => _ring = on),
        onShowHoverHighlight: (on) => setState(() => _hover = on),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => widget.onFold?.call(),
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onFold,
          onSecondaryTapUp: widget.onMenu == null
              ? null
              : (d) => widget.onMenu!(d.globalPosition),
          child: Container(
            height: s.size.sidebarRow,
            // Nearer to the row below than to the one above.
            padding: const EdgeInsetsDirectional.only(
              start: MacSizes.sectionText,
              end: MacSizes.sidebarInset,
              top: MacSizes.sectionAbove - MacSizes.sectionBelow,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _ring
                        ? s.sectionText.copyWith(color: s.accent)
                        : s.sectionText,
                  ),
                ),
                if (arrow)
                  MacIcon(
                    widget.folded ? Glyph.chevronRight : Glyph.chevronDown,
                    size: 12,
                    color: _ring ? s.accent : s.sectionTitle,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The icon and the name of the app, in line with the icons and the names of the
/// rows below. Smaller where there is no room for the name, never cut.
class MacSidebarBrand extends StatelessWidget {
  const MacSidebarBrand({super.key});

  static const double _icon = 22;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(
      start: MacSizes.sidebarIconCenter - _icon / 2,
      end: MacSizes.sidebarInset,
    ),
    child: Row(
      children: [
        const AircloneIcon(size: _icon),
        const SizedBox(
          width: MacSizes.sidebarText - MacSizes.sidebarIconCenter - _icon / 2,
        ),
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('Airclone', style: MacStyle.of(context).titleText),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Says what can be in an empty section, in the place of its first row.
class MacSidebarHint extends StatelessWidget {
  const MacSidebarHint(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: MacSizes.sectionText,
        end: MacSizes.sidebarInset,
      ),
      child: OverflowName(
        text,
        rowHeight: s.size.sidebarRow,
        style: s.text(12, color: s.sectionTitle),
      ),
    );
  }
}
