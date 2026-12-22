import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/shell_layout.dart';
import '../browser_pane.dart';
import '../commands/command.dart';
import 'mac_preview.dart';
import 'mac_style.dart';

/// As `macRenamesInPlace`, for the columns.
bool macColumnsRenameInPlace(CommandScope s) => false;

/// The folders of [pane] side by side, and the preview as the last column while
/// that is switched on: `MacShell` leaves it to this view. It answers
/// `explorerFileAskProvider(pane)` as `MacFileArea` does.
///
/// Stand-in: a tree, which has the same selection.
class MacColumns extends ConsumerWidget {
  const MacColumns({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: BrowserPane(index: pane, showToolbar: false, showTabs: false),
      ),
      if (ref.watch(previewPaneVisibleProvider)) ...[
        VerticalDivider(width: 1, color: MacStyle.of(context).line),
        SizedBox(
          width: MacSizes.preview,
          child: MacPreview(pane: pane),
        ),
      ],
    ],
  );
}
