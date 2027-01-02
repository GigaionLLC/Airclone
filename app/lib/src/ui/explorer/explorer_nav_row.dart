import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../commands/thumbnail_commands.dart' show refreshPane;
import '../layout_kit/address.dart';
import '../layout_kit/known_folders.dart';
import '../layout_kit/text_size.dart';
import '../theme/tokens.dart';
import 'explorer_form.dart';
import 'explorer_home.dart';
import 'explorer_nav_row_address.dart';
import 'explorer_nav_row_button.dart';
import 'explorer_nav_row_crumbs.dart';
import 'explorer_nav_row_menu.dart';
import 'explorer_nav_row_search.dart';
import 'explorer_style.dart';

/// Back, forward, up, refresh, address and search of the active pane.
///
/// Shortcuts reach it through what the app has already: Ctrl+L bumps
/// [pathEditRequestProvider] and Ctrl+F focuses [paneFilterFocusProvider], both
/// for the active pane.
class ExplorerNavRow extends ConsumerWidget {
  const ExplorerNavRow({super.key, this.leading, this.onFocusFiles});

  /// Before Back; as wide as one button.
  final Widget? leading;

  /// The keyboard should go to the files of the active pane; with `first` to
  /// the first of them, which is how a search is left with Enter.
  final void Function({required bool first})? onFocusFiles;

  /// Below this the search is always folded down to its icon.
  static const double _narrow = 560;

  /// Refresh and then Forward go before the address gets narrower than this.
  /// Up stays: it is the way out of a folder that was opened directly.
  static const double _leastAddress = 110;
  static const double _gap = 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(activePaneProvider);
    final provider = paneProvider(index);
    final ctrl = ref.read(provider.notifier);
    final at = ref.watch(
      provider.select(
        (s) => (
          // Two tabs in one folder differ only in these.
          tab: ctrl.currentTab,
          step: ctrl.placeIndex,
          steps: ctrl.places.length,
          remote: s.remote,
          path: s.path,
          loading: s.isListing,
          scanning: s.search.status == SearchScanStatus.scanning,
          isConsole: s.activeIsConsole,
        ),
      ),
    );
    ref.listen(provider, (was, now) {
      if (was == null || identical(was.entries, now.entries)) return;
      ref.read(knownFoldersProvider).remember(was);
    });

    final remote = at.remote;
    final open = remote != null && !at.isConsole;
    final home = explorerHomeName(ref);
    String nameOf(Remote? remote, String path) =>
        path.isEmpty ? remote?.name ?? home : path.split('/').last;
    final title = at.isConsole ? 'Console' : nameOf(remote, at.path);

    Widget step({required bool back}) {
      final word = back ? 'Back' : 'Forward';
      final places = ctrl.places;
      final steps = back
          ? [for (var i = at.step - 1; i >= 0; i--) i]
          : [for (var i = at.step + 1; i < places.length; i++) i];
      String name(int i) => nameOf(places[i].remote, places[i].path);
      final can = steps.isNotEmpty && !at.isConsole;
      return ExplorerChromeButton(
        icon: back
            ? FluentIcons.arrow_left_20_regular
            : FluentIcons.arrow_right_20_regular,
        tooltip: can ? '$word to ${displayName(name(steps.first))}' : word,
        onPressed: can ? (back ? ctrl.back : ctrl.forward) : null,
        onMenu: !can
            ? null
            : (context) async {
                final s = ExplorerStyle.of(context);
                final to = await showExplorerJumpMenu(
                  context,
                  jumps: [
                    for (final i in steps.take(12))
                      ExplorerJump(
                        places[i],
                        name(i),
                        explorerPlaceIcon(s, places[i].remote, places[i].path),
                      ),
                  ],
                );
                if (to == null || !identical(ctrl.currentTab, at.tab)) return;
                // Shortcuts work while a menu is open, so the step may have
                // moved or be gone.
                unawaited(
                  ctrl.goToPlace(
                    ctrl.places.indexWhere((p) => p.visit == to.visit),
                  ),
                );
              },
      );
    }

    final names = [
      for (final n in at.path.split('/'))
        if (n.isNotEmpty) n,
    ];
    final above = names.isEmpty
        ? home
        : nameOf(remote, pathAtCrumb(names, names.length - 2));
    final focus = ref.watch(paneFilterFocusProvider(index));
    return LayoutBuilder(
      builder: (context, box) => ListenableBuilder(
        listenable: focus,
        builder: (context, _) {
          final sizing = ExplorerSizing.of(context);
          const gap = SizedBox(width: _gap);
          final pitch = sizing.button + _gap;
          final before = leading == null ? 0.0 : pitch;
          // What the row needs besides the steps.
          final rest = 4 * Space.x2 + before + _leastAddress + sizing.button;
          final fit = ((box.maxWidth - rest) / pitch).floor();
          final refresh = fit >= 4;
          final forward = fit >= 3;
          final buttons =
              before +
              (2 + (refresh ? 1 : 0) + (forward ? 1 : 0)) * pitch -
              _gap;
          // Grows with the window: about 260 at 1125, 490 at 1920.
          final searchField = (259 + (box.maxWidth - 1125) * .29).clamp(
            160.0,
            520.0,
          );
          // Folded, too, before the name of the remote in the address is cut.
          final narrow =
              box.maxWidth < _narrow ||
              open &&
                  box.maxWidth - 4 * Space.x2 - buttons - searchField <
                      explorerAddressWish(context, remote, at.path);
          final searching = narrow && focus.hasFocus;
          final searchWidth = searching
              ? box.maxWidth - 2 * Space.x2 - buttons - Space.x2
              : narrow
              ? sizing.button
              : searchField;
          return Container(
            height: scaledHeight(context, sizing.navRow),
            color: ExplorerStyle.of(context).chrome,
            padding: const EdgeInsets.symmetric(horizontal: Space.x2),
            child: Row(
              children: [
                if (leading case final leading?) ...[leading, gap],
                step(back: true),
                gap,
                if (forward) ...[step(back: false), gap],
                ExplorerChromeButton(
                  icon: FluentIcons.arrow_up_20_regular,
                  tooltip: open ? 'Up to ${displayName(above)}' : 'Up',
                  onPressed: open ? ctrl.upOrHome : null,
                ),
                if (refresh) gap,
                if (!refresh)
                  const SizedBox.shrink()
                else
                  at.scanning || at.loading
                      ? ExplorerChromeButton(
                          icon: FluentIcons.dismiss_20_regular,
                          tooltip: at.scanning
                              ? 'Stop searching ${displayName(title)}'
                              : 'Stop loading ${displayName(title)}',
                          onPressed: () => ctrl
                            ..cancelSearch()
                            ..stop(),
                        )
                      : ExplorerChromeButton(
                          icon: FluentIcons.arrow_clockwise_20_regular,
                          tooltip: 'Refresh ${displayName(title)}',
                          onPressed: at.isConsole
                              ? null
                              : () => unawaited(refreshPane(ref, index)),
                        ),
                if (!searching) ...[
                  const SizedBox(width: Space.x2),
                  Expanded(
                    child: ExplorerAddressBar(
                      // Another tab: whatever was being typed was for this one.
                      key: ValueKey((index, at.tab)),
                      pane: index,
                      remote: remote,
                      path: at.path,
                      loading: at.loading,
                      isConsole: at.isConsole,
                      onLeave: onFocusFiles == null
                          ? null
                          : () => onFocusFiles!(first: false),
                    ),
                  ),
                ],
                const SizedBox(width: Space.x2),
                SizedBox(
                  key: ValueKey('search-$index'),
                  width: searchWidth,
                  child: ExplorerSearchBox(
                    pane: index,
                    title: title,
                    enabled: !at.isConsole,
                    collapsed: narrow && !searching,
                    onLeave: onFocusFiles,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
