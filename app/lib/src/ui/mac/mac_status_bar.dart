import 'package:flutter/material.dart';
import '../../state/display_name.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../format.dart';
import '../layout_kit/facts.dart' show countOf, groupDigits;
import '../layout_kit/home_pick.dart';
import '../layout_kit/places.dart';
import '../layout_kit/storage.dart';
import 'mac_entries.dart';
import 'mac_icon_view.dart';
import 'mac_message.dart';
import 'mac_start_page.dart' show macFree;
import 'mac_style.dart';
import 'mac_toolbar.dart' show macFolderName;

/// What the open folder of [s] holds, in words. Never a number that is not
/// known: a folder still being listed, or that failed, says so.
String macStatus(BrowserState s) {
  if (s.remote == null || s.activeIsConsole) return '';
  if (s.search.inSubfolders) return _found(s);
  final picked = s.selectionCount;
  final from = s.selectionFolder;
  // In columns the selection is usually beside the folder that is open.
  if (picked > 0 && from != s.openFolder) {
    return '${groupDigits(picked)} selected in ${macFolderName(s.remote, from)}';
  }
  final filtered = s.filter.trim().isNotEmpty;
  final all = s.shownIn(s.openFolder, s.openEntries).length + _foldedOut(s);
  final partial =
      s.isBigFolderIncomplete && s.openFolder == s.path && s.columns == null;
  // In columns only the one it was typed in is filtered.
  final n = switch (s.columns) {
    final now? => now.rowsIn(s.openFolder)?.length ?? all,
    null when !filtered => all,
    null when s.viewMode == ViewMode.tree =>
      s.treeRows.where((r) => r.isEntry).length,
    null => s.visibleEntries.length,
  };
  return switch (macFolderState(s, s.openFolder)) {
    MacFolderState.notAsked || MacFolderState.loading => 'Loading\u2026',
    MacFolderState.failed => 'Not loaded',
    _ when picked > 0 => '${groupDigits(picked)} of ${groupDigits(n)} selected',
    _ when partial && n != all =>
      '${groupDigits(n)} of ${countOf(all, 'loaded item')}',
    _ when partial => countOf(all, 'loaded item'),
    _ when n != all => '${groupDigits(n)} of ${countOf(all, 'item')}',
    _ => countOf(all, 'item'),
  };
}

/// How many more a list shows below folders that are folded out. They count, as
/// they can be selected with the others.
int _foldedOut(BrowserState s) => [
  for (final folder in _openBelow(s))
    s.shownIn(folder, s.childrenOf(folder) ?? const []).length,
].fold(0, (n, more) => n + more);

/// The folders folded out in a list, as far as they are on screen.
List<String> _openBelow(BrowserState s) {
  if (s.viewMode != ViewMode.tree) return const [];
  final open = s.tree.expanded;
  bool seen(String folder) {
    for (var at = folder; at != s.path; at = parentOf(at)) {
      if (at.isEmpty || !open.contains(at)) return false;
      if (s.hidden.leavesOut(s.remote, parentOf(at), leafOf(at))) return false;
    }
    return true;
  }

  return [
    for (final folder in open)
      if (folder != s.path && seen(folder)) folder,
  ];
}

/// How many hidden items are not shown: of the open folder, of those folded out
/// in it, or of what a search found.
int macHiddenCount(BrowserState s) => s.search.inSubfolders
    ? s.search.status == SearchScanStatus.done
          ? s.search.leftOut
          : 0
    : [
        s.openFolder,
        ..._openBelow(s),
      ].fold(0, (n, folder) => n + s.leftOutIn(folder));

/// [macHiddenCount] in words, or null when nothing is left out.
String? macHidden(BrowserState s) {
  if (s.remote == null || s.activeIsConsole) return null;
  final n = macHiddenCount(s);
  if (n == 0) return null;
  // Of another folder than the one the words before it are about.
  final beside =
      !s.search.inSubfolders &&
      s.selectionCount > 0 &&
      s.selectionFolder != s.openFolder;
  return beside
      ? '${groupDigits(n)} hidden in ${displayName(macFolderName(s.remote, s.openFolder))}'
      : '${groupDigits(n)} hidden';
}

String _found(BrowserState s) {
  final search = s.search;
  final n = search.hits.length;
  final part = search.truncated || search.hiddenNames > 0;
  final matches = '${groupDigits(n)} ${n == 1 ? 'match' : 'matches'}';
  return switch (search.status) {
    SearchScanStatus.idle => '',
    SearchScanStatus.scanning => 'Searching\u2026',
    SearchScanStatus.error => 'The search failed',
    SearchScanStatus.cancelled => 'The search was stopped',
    SearchScanStatus.done when s.filter.trim().isEmpty => '',
    SearchScanStatus.done when search.selectedPath != null =>
      '1 of ${part ? 'at least ' : ''}$matches selected',
    // One that did not look everywhere must not sound final.
    SearchScanStatus.done => part ? '$matches so far' : matches,
  };
}

/// What [macStatus] leaves unsaid, or null.
String? macStatusHint(BrowserState s) {
  if (s.remote == null || s.activeIsConsole) return null;
  final search = s.search;
  if (search.inSubfolders) {
    return search.status != SearchScanStatus.done
        ? null
        : search.truncated
        ? 'There is more that was not searched'
        : search.hiddenNames > 0
        ? '${countOf(search.hiddenNames, 'name')} could not be read'
        : null;
  }
  final hidden = s.columns == null
      ? s.hiddenUndecryptable
      : s.columns!.listings[s.openFolder]?.hiddenNames ?? 0;
  if (hidden > 0) return '${countOf(hidden, 'name')} could not be read';
  return s.openError != null && s.openEntries.isNotEmpty
      ? 'The last refresh failed, so this may be out of date'
      : null;
}

/// What the open folder holds, and what is free where it is.
class MacStatusBar extends ConsumerWidget {
  const MacStatusBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final pane = ref.watch(activePaneProvider);
    final (remote, console, text, hidden, hint) = ref.watch(
      paneProvider(pane).select(
        (p) => (
          p.remote,
          p.activeIsConsole,
          macStatus(p),
          macHidden(p),
          macStatusHint(p),
        ),
      ),
    );
    final icons = ref.watch(
      paneProvider(pane).select((p) => MacView.of(p) == MacView.icons),
    );
    final String said;
    if (console) {
      said = '';
    } else if (remote == null) {
      // Each of them once, as the page shows them.
      final n =
          ref.watch(pinnedPlacesProvider).length +
          ref.watch(drivePlacesProvider).length +
          (ref.watch(remotePlacesProvider).valueOrNull?.length ?? 0);
      final picked = ref.watch(homePickedProvider(pane)) != null;
      said = picked ? '1 of $n selected' : countOf(n, 'item');
    } else {
      final free = macFree(ref.watch(placeStorageProvider(remote)).valueOrNull);
      said = [
        if (text.isNotEmpty) text,
        ?hidden,
        ?hint,
        if (free != null) '${humanSize(free)} available',
      ].join(', ');
    }
    return Container(
      height: s.size.bar,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: MacSizes.toolbarGap),
      decoration: BoxDecoration(
        color: s.bar,
        border: Border(top: BorderSide(color: s.barLine)),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final slides =
              icons &&
              // Too small for fingers, which have Icon Size in the View menu.
              s.size.input == MacInput.mouse &&
              remote != null &&
              !console &&
              box.maxWidth >= 3 * MacSizes.iconSlider;
          return Stack(
            alignment: Alignment.center,
            children: [
              Padding(
                // The words stay in the middle of the bar.
                padding: EdgeInsets.symmetric(
                  horizontal: slides ? MacSizes.iconSlider + 8 : 0,
                ),
                child: Text(
                  said,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: s.smallText,
                ),
              ),
              if (slides)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  // The keyboard has Icon Size in the View menu, and stays in
                  // the files.
                  child: ExcludeFocus(child: MacIconSizeSlider(pane: pane)),
                ),
            ],
          );
        },
      ),
    );
  }
}
