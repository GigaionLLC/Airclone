import 'package:flutter/material.dart';

import '../tv.dart' show tvOverscan;
import 'explorer_side_overlay.dart';
import 'explorer_simple_bar.dart';

/// Televisions, with a remote control.
///
/// For now a single row over the main area, with everything else in menus.
class ExplorerTvShell extends StatelessWidget {
  const ExplorerTvShell({super.key, required this.content});

  /// The files, or This PC.
  final Widget content;

  @override
  Widget build(BuildContext context) => Padding(
    padding: tvOverscan,
    child: Column(
      children: [
        const ExplorerSimpleBar(),
        Expanded(child: ExplorerSideOverlay(child: content)),
      ],
    ),
  );
}
