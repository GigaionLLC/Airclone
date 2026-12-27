/// What a search says beside its results, and in their place while there are
/// none. The results themselves are drawn by the view in use.
library;

import '../../state/display_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/diagnostics.dart' show redactSensitive;
import 'linux_icons.dart';
import 'linux_message.dart';
import 'linux_style.dart';

/// Whether something is being looked for in [s].
bool linuxSearching(BrowserState s) =>
    s.search.inSubfolders || s.filter.trim().isNotEmpty;

/// In the middle of the files while a search of [pane] has nothing to show.
class LinuxNoResults extends ConsumerWidget {
  const LinuxNoResults({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(paneProvider(pane));
    final ctrl = ref.read(paneProvider(pane).notifier);
    final search = s.search;
    final place = s.path.isEmpty ? s.remote?.name : s.path.split('/').last;
    if (!search.inSubfolders) {
      final hidden = s.leftOutIn(s.path) == 0
          ? 0
          : s.entries.where((f) => matchesName(f.name, s.filter)).length;
      return LinuxMessage(
        glyph: Glyph.search,
        title: 'No results',
        text: 'Nothing in this folder matches.${_hidden(hidden)}',
        actions: [
          (
            'Search in subfolders',
            () => ctrl.setSearchScope(SearchScope.subfolders),
          ),
        ],
      );
    }
    return switch (search.status) {
      SearchScanStatus.scanning => LinuxMessage(
        glyph: Glyph.searchFolder,
        title: 'Searching\u2026',
        text:
            'Looking through ${displayName(place ?? '')} and all folders in it.',
        actions: [('Stop', ctrl.cancelSearch)],
      ),
      SearchScanStatus.error => LinuxMessage(
        glyph: Glyph.searchFolder,
        title: 'The search failed',
        text: 'Not every folder could be searched.',
        details: redactSensitive(search.error ?? ''),
        actions: [('Try again', ctrl.retrySearch)],
      ),
      SearchScanStatus.cancelled => LinuxMessage(
        glyph: Glyph.searchFolder,
        title: 'The search was stopped',
        actions: [('Search again', ctrl.retrySearch)],
      ),
      _ when s.filter.trim().isEmpty => LinuxMessage(
        glyph: Glyph.searchFolder,
        title: 'Search ${displayName(place ?? '')}',
        text: 'Type a part of a name, or of a folder and a name.',
      ),
      _ => LinuxMessage(
        glyph: Glyph.search,
        title: 'No results',
        text:
            'Nothing in ${displayName(place ?? '')} or its folders matches.'
            '${_hidden(search.leftOut)}'
            '${_missing(search)}',
      ),
    };
  }

  static String _hidden(int n) => switch (n) {
    0 => '',
    1 => ' 1 hidden file is not shown.',
    _ => ' $n hidden files are not shown.',
  };
}

/// What the search did not see, or nothing. "No results" without it would be more
/// than we know.
String _missing(PaneSearch s) => [
  if (s.truncated) ' Only the first ${s.scanned} items were searched.',
  if (s.hiddenNames == 1) ' 1 name could not be read.',
  if (s.hiddenNames > 1) ' ${s.hiddenNames} names could not be read.',
].join();

/// Over the results when they may not be all there are.
class LinuxResultsNote extends StatelessWidget {
  const LinuxResultsNote({super.key, required this.search});
  final PaneSearch search;

  @override
  Widget build(BuildContext context) {
    final text = search.inSubfolders ? _missing(search).trim() : '';
    if (text.isEmpty || search.hits.isEmpty) return const SizedBox.shrink();
    final s = LinuxStyle.of(context);
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: LinuxSizes.listInset + LinuxSizes.listIconStart,
          vertical: LinuxSizes.tabGap,
        ),
        child: Row(
          children: [
            LinuxIcon(Glyph.warning, color: s.color.warning),
            const SizedBox(width: LinuxSizes.tabInset),
            Expanded(child: Text(displayText(text), style: s.body)),
          ],
        ),
      ),
    );
  }
}
