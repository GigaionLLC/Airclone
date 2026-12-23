import 'package:flutter/widgets.dart';

import '../pane_search_box.dart';

/// The search of [pane]. `AppCommands.search` puts the keyboard in it through
/// `paneFilterFocusProvider(pane)`.
///
/// Stand-in: the search box of the other layouts, always there.
class LinuxSearchField extends StatelessWidget {
  const LinuxSearchField({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context) => PaneSearchBox(index: pane);
}
