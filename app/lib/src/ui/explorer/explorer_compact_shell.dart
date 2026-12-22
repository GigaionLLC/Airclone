import 'package:flutter/material.dart';

import 'explorer_side_overlay.dart';
import 'explorer_simple_bar.dart';

/// Phones and very narrow windows.
///
/// For now a single row over the main area, with everything else in menus.
class ExplorerCompactShell extends StatelessWidget {
  const ExplorerCompactShell({super.key, required this.content});

  /// The files, or This PC.
  final Widget content;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const ExplorerSimpleBar(),
      Expanded(child: ExplorerSideOverlay(child: content)),
    ],
  );
}
