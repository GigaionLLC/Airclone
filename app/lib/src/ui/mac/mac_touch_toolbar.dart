import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/arranged_layout.dart' show narrowViewsProvider;
import '../../state/browser_controller.dart';
import '../commands/app_commands.dart';
import '../layout_kit/text_size.dart';
import '../layout_kit/transfers.dart';
import '../overflow_name.dart';
import 'mac_button.dart';
import 'mac_icons.dart';
import 'mac_item.dart' show MacName, macTextWidth;
import 'mac_menus.dart';
import 'mac_menu.dart';
import 'mac_search_field.dart';
import 'mac_split_button.dart';
import 'mac_style.dart';
import 'mac_toolbar.dart';
import 'mac_touch_select.dart';
import 'mac_transfers.dart';

/// The row on top of a tablet, with everything as large as a finger. What has no
/// room goes into the (...) menu. In Select mode it has what can be done with the
/// items instead.
class MacTouchToolbar extends ConsumerWidget {
  const MacTouchToolbar({super.key, required this.besidesSidebar});

  /// The side bar stands beside it. Without that it has a button for it.
  final bool besidesSidebar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final pane = ref.watch(activePaneProvider);
    return Container(
      constraints: BoxConstraints(minHeight: s.size.toolbar),
      decoration: BoxDecoration(
        color: s.toolbar,
        border: Border(bottom: BorderSide(color: s.line)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: MacSizes.toolbarGap),
      child: watchMacPicks(ref, pane)
          ? _Picking(pane: pane)
          : _Normal(pane: pane, besidesSidebar: besidesSidebar),
    );
  }
}

class _Picking extends ConsumerWidget {
  const _Picking({required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Row(
    children: [
      MacBarWord(
        'Done',
        strong: true,
        onPressed: () => macStopPicking(ref, pane),
      ),
      MacPickAll(pane: pane),
      Expanded(
        child: Center(child: MacPickedCount(pane: pane)),
      ),
      MacPickActions(pane: pane, words: false),
    ],
  );
}

class _Normal extends ConsumerWidget {
  const _Normal({required this.pane, required this.besidesSidebar});
  final int pane;
  final bool besidesSidebar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final provider = paneProvider(pane);
    final home = macHomeName(ref);
    final (title, whole, searches) = ref.watch(
      provider.select(
        (p) => (macTitle(p, home: home), p.openFolder.isEmpty, macSearching(p)),
      ),
    );
    final focus = ref.watch(paneFilterFocusProvider(pane));
    final button = s.size.capsule;
    final titleWidth = macTitleRoom(
      ref,
      pane,
      home,
      (title, remote) => min(
        macTextWidth(context, title, s.titleText) + 16,
        (remote ? 200 : 140) * min(textScaleOf(context), 1.4),
      ),
    );
    const gap = SizedBox(width: MacSizes.toolbarGap);
    return LayoutBuilder(
      builder: (context, box) => ListenableBuilder(
        listenable: focus,
        builder: (context, _) {
          final searching = focus.hasFocus || searches;
          final scale = textScaleOf(context);
          final select = 78.0 * scale;
          // Of a group of buttons, with its edge and the gap beside it.
          double group(int buttons) =>
              buttons * button + 2 + MacSizes.toolbarGap;
          var left =
              box.maxWidth -
              // Never less than the button that stops a slow listing, which comes
              // and goes in the room of the title.
              max(button + MacSizes.toolbarGap, titleWidth) -
              (besidesSidebar ? 0 : button + MacSizes.toolbarGap) -
              group(2) - // back and forward
              group(1) - // more
              group(1) - // Split
              MacSizes.titleGap -
              (searching ? 200 : button + MacSizes.toolbarGap);
          bool fits(double width) {
            if (left < width) return false;
            left -= width;
            return true;
          }

          // In this order: people look for the transfers where they were.
          final transfers = fits(group(1));
          final selects = fits(select + MacSizes.toolbarGap);
          // Two of the views are better than none; (...) has them all.
          final narrow = ref.watch(narrowViewsProvider);
          final wide = !narrow && fits(group(4));
          final views = wide || fits(group(2));
          final word =
              transfers && selects && fits(MacSplitButton.wordWidth(context));
          final console = fits(group(1));
          final double search = searching
              ? 200 + max(0.0, left)
              : left > 120
              ? min(button + left - 20, 260.0)
              : button;
          return Row(
            children: [
              if (!besidesSidebar) ...[
                MacCommandButton(
                  AppCommands.navPane,
                  name: (s) => macCommandLabel(AppCommands.navPane, s),
                  marks: false,
                ),
                gap,
              ],
              MacCapsule(
                children: [
                  MacCommandButton(
                    AppCommands.back,
                    glyph: Glyph.chevronLeft,
                    onMenu: (context, at) =>
                        showMacHistory(context, ref, pane, at),
                  ),
                  MacCommandButton(
                    AppCommands.forward,
                    glyph: Glyph.chevronRight,
                    onMenu: (context, at) =>
                        showMacHistory(context, ref, pane, at),
                  ),
                ],
              ),
              const SizedBox(width: MacSizes.titleGap),
              Expanded(
                child: Semantics(
                  header: true,
                  child: whole
                      ? OverflowName(title, style: s.titleText)
                      : MacName(title, style: s.titleText),
                ),
              ),
              MacStopButton(key: ValueKey('stop-$pane'), pane: pane),
              if (views) ...[
                gap,
                MacCapsule(
                  children: [
                    MacCommandButton(AppCommands.viewIcons),
                    MacCommandButton(AppCommands.viewFolders),
                    if (wide) ...[
                      MacCommandButton(AppCommands.viewColumns),
                      MacCommandButton(AppCommands.viewOneLarge),
                    ],
                  ],
                ),
              ],
              gap,
              MacSplitButton(word: word),
              if (selects) ...[gap, _Select(pane: pane, width: select)],
              if (console) ...[
                gap,
                MacCapsule(children: [MacCommandButton(AppCommands.console)]),
              ],
              gap,
              MacTransfersButton(
                key: const ValueKey('transfers'),
                shown: transfers,
              ),
              gap,
              SizedBox(
                width: search,
                child: MacSearchField(
                  key: ValueKey(pane),
                  pane: pane,
                  round: search <= button,
                ),
              ),
              gap,
              _More(
                key: const ValueKey('more'),
                selects: selects,
                views: wide || views && narrow,
                transfers: transfers,
                console: console,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Select extends ConsumerWidget {
  const _Select({required this.pane, required this.width});
  final int pane;
  final double width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    watchCommands(ref);
    final why = MacTouchCommands.select.blocked(CommandScope(context, ref));
    return SizedBox(
      width: width,
      child: MacBarWord(
        'Select',
        onPressed: why != null
            ? null
            : () => MacTouchCommands.select.call(CommandScope(context, ref)),
      ),
    );
  }
}

/// Everything else, below what had to leave the row.
class _More extends ConsumerWidget {
  const _More({
    super.key,
    required this.selects,
    required this.views,
    required this.transfers,
    required this.console,
  });
  final bool selects;
  final bool views;
  final bool console;
  final bool transfers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final failed =
        !transfers &&
        ref.watch(
          transferSummaryProvider.select((t) => t.mood == TransferMood.failed),
        );
    return MacCapsule(
      children: [
        Builder(
          builder: (context) => MacToolbarButton(
            glyph: failed ? Glyph.warning : Glyph.more,
            label: 'More',
            tooltip: failed ? 'More. Some transfers failed' : null,
            onPressed: () {
              final box = context.findRenderObject()! as RenderBox;
              final s = CommandScope(context, ref);
              showMacMenuRows(
                context,
                macMenuRows(s, [
                  [
                    MacTouchCommands.select,
                    AppCommands.newFolder,
                    AppCommands.uploadFile,
                    AppCommands.paste,
                    AppCommands.undo,
                  ],
                  if (!views)
                    [
                      AppCommands.viewIcons,
                      AppCommands.viewFolders,
                      AppCommands.viewColumns,
                      AppCommands.viewOneLarge,
                    ],
                  [
                    AppCommands.sort,
                    if (!console) AppCommands.console,
                    if (!transfers) AppCommands.showTransfers,
                  ],
                  ...macMenuGroups(MacMenu.more),
                  [AppCommands.settings],
                ]),
                below: box.localToGlobal(Offset.zero) & box.size,
              );
            },
          ),
        ),
      ],
    );
  }
}
