import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../layout_kit/facts.dart' show countOf, groupDigits;
import 'mac_message.dart';
import 'mac_style.dart';

/// What the open folder of [s] holds, in words.
String macStatus(BrowserState s) {
  if (s.remote == null || s.activeIsConsole) return '';
  final n = s.openEntries.length;
  final picked = s.selectionCount;
  final from = s.selectionFolder;
  return switch (macFolderState(s, s.openFolder)) {
    // In columns the selection is usually beside the folder that is open.
    _ when picked > 0 && from != s.openFolder =>
      '${groupDigits(picked)} selected in '
          '${from.isEmpty ? s.remote!.name : from.split('/').last}',
    MacFolderState.notAsked || MacFolderState.loading => 'Loading\u2026',
    MacFolderState.failed => 'Not loaded',
    _ when picked > 0 => '${groupDigits(picked)} of ${groupDigits(n)} selected',
    _ => countOf(n, 'item'),
  };
}

/// Stand-in: without the free space.
class MacStatusBar extends ConsumerWidget {
  const MacStatusBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final pane = ref.watch(activePaneProvider);
    return Container(
      height: s.size.bar,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: s.bar,
        border: Border(top: BorderSide(color: s.barLine)),
      ),
      child: Text(
        ref.watch(paneProvider(pane).select(macStatus)),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: s.smallText,
      ),
    );
  }
}
