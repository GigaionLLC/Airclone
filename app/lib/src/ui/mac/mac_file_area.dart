import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../browser_pane.dart';
import '../commands/command.dart';
import 'mac_columns.dart';

/// Whether the name [s] is about can be edited where it is, for `macSpec`. A
/// rename then comes as `ExplorerFileAsk.rename`, and is for the selected entry:
/// say no for one that was only clicked. No asks in a dialog.
bool macRenamesInPlace(CommandScope s) =>
    s.state.viewMode == ViewMode.columns && macColumnsRenameInPlace(s);

/// The files of [pane], which has a remote open, in the view it is set to. It
/// answers `explorerFileAskProvider(pane)`: focus, rename and the menu.
///
/// Stand-in: the views of the Airclone layout, except for the columns.
class MacFileArea extends ConsumerWidget {
  const MacFileArea({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final columns = ref.watch(
      paneProvider(pane).select((s) => s.viewMode == ViewMode.columns),
    );
    return columns
        ? MacColumns(pane: pane)
        : BrowserPane(index: pane, showToolbar: false, showTabs: false);
  }
}
