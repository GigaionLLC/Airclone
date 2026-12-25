import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../commands/split_commands.dart';
import '../layout_kit/sides.dart';
import '../layout_kit/text_size.dart';
import '../theme/tokens.dart';
import 'mac_button.dart';
import 'mac_compact_browse.dart' show MacCompactPage, macBrowse;
import 'mac_icons.dart';
import 'mac_item.dart';
import 'mac_place_drop.dart' show MacDropLabel;
import 'mac_style.dart';
import 'mac_toolbar.dart' show macHomeName, macTitle;

/// The name of the folder on one side of a split, in the middle as those of the
/// tabs are and with the x where they have theirs. The side in use has a bold
/// name and a line in the accent color.
class MacSideHead extends ConsumerWidget {
  const MacSideHead({super.key, required this.pane, this.onShow});
  final int pane;

  /// Shows this side, where there is only room for one. The other then has no x:
  /// one closes what one sees.
  final VoidCallback? onShow;

  static double heightOf(BuildContext context) {
    final size = MacStyle.of(context).size;
    return size.input == MacInput.touch ? size.capsule : size.tabTrack;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final active = ref.watch(activePaneProvider) == pane;
    final home = macHomeName(ref);
    final title = ref.watch(
      paneProvider(pane).select(
        // As the bar above it calls the start page.
        (p) =>
            MacScope.of(context).compact &&
                p.remote == null &&
                !p.activeIsConsole
            ? macBrowse
            : macTitle(p, home: home),
      ),
    );
    final touch = s.size.input == MacInput.touch;
    final height = heightOf(context);
    final close = touch ? MacSizes.finger : s.size.tabPill - 4;
    final name = Padding(
      // It stays in the middle, whatever is beside it.
      padding: EdgeInsets.symmetric(horizontal: close + 6),
      child: Center(
        child: MacName(
          title,
          style: s.text(
            touch ? 13 : 12,
            color: active ? s.name : s.detail,
            weight: active ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: s.toolbar,
        border: Border(
          bottom: BorderSide(width: 2, color: active ? s.accent : s.barLine),
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (onShow case final show?)
            MacPressable(
              label: '$title, side ${pane + 1} of 2',
              selected: active,
              onPressed: show,
              child: name,
            )
          else
            Semantics(
              container: true,
              header: true,
              selected: active,
              label: '$title, side ${pane + 1} of 2',
              excludeSemantics: true,
              child: name,
            ),
          if (onShow == null || active)
            PositionedDirectional(
              start: touch ? 0 : Space.x1,
              top: 0,
              bottom: 0,
              child: Center(
                child: MacToolbarButton(
                  key: ValueKey('close side $pane'),
                  glyph: Glyph.close,
                  label: 'Close this side, $title',
                  tooltip: 'Close this side',
                  size: close,
                  iconSize: touch ? 16 : null,
                  onPressed: () => closeSplitSide(context, ref, pane),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// How two sides look here.
KitSidesLook macSidesLook(BuildContext context) {
  final s = MacStyle.of(context);
  final compact = MacScope.of(context).compact;
  return KitSidesLook(
    heights: (
      head: MacSideHead.heightOf(context),
      // One narrow column has none.
      titles: compact ? 0 : s.size.listHeader,
      row: compact
          ? scaledHeight(context, MacSizes.compactRow)
          : s.size.listRow,
    ),
    touch: s.size.input == MacInput.touch,
    grip: s.size.grip,
    line: s.line,
    accent: s.accent,
    // In line with the names of the groups below it.
    notePadding: EdgeInsets.symmetric(
      horizontal: compact ? MacSizes.compactInset : 24,
    ),
    note: s.text(13),
    noteFill: compact ? MacCompactPage.behind(context) : s.content,
    link: s.text(13, color: s.accent),
    dropLabel: MacDropLabel.new,
  );
}
