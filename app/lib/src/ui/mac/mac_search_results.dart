import 'package:flutter/material.dart';

import '../../state/display_name.dart';
import '../../state/browser_controller.dart';
import '../../state/diagnostics.dart' show redactSensitive;
import '../layout_kit/facts.dart' show countOf;
import 'mac_icons.dart';
import 'mac_message.dart';
import 'mac_style.dart';

/// What a search through the subfolders says instead of rows, or null when it
/// has some. The rows themselves are those of the list, with "Where" for the
/// date.
Widget? macSearchMessage(BrowserState s, BrowserController pane) {
  final search = s.search;
  final here = s.path.isEmpty ? s.remote!.name : s.path.split('/').last;
  switch (search.status) {
    case SearchScanStatus.idle:
      return const SizedBox.expand();
    case SearchScanStatus.scanning:
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(height: 40, child: MacMessage.loading(name: here)),
          Flexible(
            child: MacMessage(
              title: 'Searching $here',
              text: 'Every folder in it is looked at.',
              actions: [('Stop', pane.cancelSearch)],
            ),
          ),
        ],
      );
    case SearchScanStatus.cancelled:
      return MacMessage(
        glyph: Glyph.search,
        title: 'The search was stopped',
        actions: [('Search again', pane.retrySearch)],
      );
    case SearchScanStatus.error:
      return MacMessage(
        glyph: Glyph.search,
        title: 'The search failed',
        text: redactSensitive(search.error ?? ''),
        actions: [('Try again', pane.retrySearch)],
      );
    case SearchScanStatus.done:
      if (s.filter.trim().isEmpty) {
        return MacMessage(
          glyph: Glyph.search,
          title: 'Type what to look for',
          text:
              '${countOf(search.scanned, 'item')} in $here and the folders '
              'in it.',
        );
      }
      return search.hits.isEmpty
          ? MacMessage(
              glyph: Glyph.search,
              title: 'Nothing found',
              // With names missing or a search cut short this is not certain.
              text: [
                ?macSearchGaps(search),
                if (search.leftOut > 0) '${hiddenNotShown(search.leftOut)}.',
              ].join(' '),
            )
          : null;
  }
}

/// Why something may be missing from what was found, or null.
String? macSearchGaps(PaneSearch search) {
  final gaps = [
    if (search.hiddenNames > 0)
      '${countOf(search.hiddenNames, 'name')} could not be decrypted.',
    if (search.truncated)
      'Only the first ${countOf(kSearchScanCap, 'item')} were searched.',
  ];
  return gaps.isEmpty ? null : gaps.join(' ');
}

String hiddenNotShown(int n) =>
    '${countOf(n, 'hidden item')} ${n == 1 ? 'is' : 'are'} not shown';

/// How many are not shown, below the files of a phone.
class MacHiddenLine extends StatelessWidget {
  const MacHiddenLine(this.count, {super.key});
  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: MacSizes.compactInset,
      vertical: 6,
    ),
    child: Text(
      hiddenNotShown(count),
      textAlign: TextAlign.center,
      style: MacStyle.of(context).smallText,
    ),
  );
}

/// [macSearchGaps] above the results.
class MacSearchGaps extends StatelessWidget {
  const MacSearchGaps(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    return Container(
      color: s.app.warningBg,
      padding: const EdgeInsets.symmetric(
        horizontal: MacSizes.listInset,
        vertical: 4,
      ),
      child: Row(
        children: [
          MacIcon(Glyph.warning, size: MacSizes.listIcon, color: s.app.warning),
          const SizedBox(width: MacSizes.listCellPadding),
          Expanded(child: Text(displayText(text), style: s.text(12))),
        ],
      ),
    );
  }
}

/// Where something in [folder] is, from the folder that was searched.
String macWhere(BrowserState s, String folder) {
  if (folder == s.path) {
    return folder.isEmpty ? s.remote!.name : folder.split('/').last;
  }
  final below = s.path.isEmpty ? folder : folder.substring(s.path.length + 1);
  return below.replaceAll('/', ' \u203a ');
}
