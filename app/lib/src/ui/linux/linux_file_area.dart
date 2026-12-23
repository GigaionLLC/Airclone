import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../browser_pane.dart';
import '../commands/command.dart';
import 'linux_message.dart';
import 'linux_pill.dart';
import 'linux_style.dart';

/// Whether the name [s] is about can be edited where it is, for `linuxSpec`. A
/// rename then comes as `ExplorerFileAsk.rename`, and is for the selected entry:
/// say no for one that was only clicked. No asks in a dialog.
bool linuxRenamesInPlace(CommandScope s) => false;

/// The files of [pane], which has a remote open, in the view it is set to. It
/// answers `explorerFileAskProvider(pane)`: focus and rename.
///
/// The rows are `visibleEntries`, or `treeRows` where folders open in place, in
/// that very order: the pane has put them in the order of this layout.
///
/// Stand-in: the views of the Airclone layout.
class LinuxFileArea extends ConsumerWidget {
  const LinuxFileArea({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allHidden = ref.watch(
      paneProvider(pane).select(
        (s) =>
            !s.search.inSubfolders &&
            linuxFolderState(s) == LinuxFolderState.allHidden,
      ),
    );
    return ColoredBox(
      color: LinuxStyle.of(context).color.content,
      child: Stack(
        children: [
          Positioned.fill(
            child: allHidden
                ? LinuxFolderMessage(pane: pane)
                : BrowserPane(index: pane, showToolbar: false, showTabs: false),
          ),
          PositionedDirectional(
            end: LinuxSizes.pillInset,
            bottom: LinuxSizes.pillInset,
            child: LinuxPill(pane: pane),
          ),
        ],
      ),
    );
  }
}
