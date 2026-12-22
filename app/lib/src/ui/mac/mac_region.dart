/// The parts of the window that F6 goes round: the side bar, the files (both
/// sides of a split), the preview and the path bar.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../commands/command.dart';
import '../explorer/explorer_regions.dart';

/// Put it around a part of the window. The next and the previous one follow
/// from where they are on the screen.
typedef MacRegion = ExplorerRegion;

/// The keyboard focus of the window, which `MacShell` puts around everything.
final macWindowFocusProvider = Provider<FocusScopeNode>((ref) {
  final node = FocusScopeNode(debugLabel: 'macOS Style window');
  ref.onDispose(node.dispose);
  return node;
});

/// For `macSpec`.
void macGoToRegion(CommandScope s, {required bool back}) =>
    MacRegion.go(s.ref.read(macWindowFocusProvider), back: back);
