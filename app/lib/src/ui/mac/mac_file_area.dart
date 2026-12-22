import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../browser_pane.dart';
import 'mac_columns.dart';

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
