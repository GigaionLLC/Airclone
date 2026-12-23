/// The parts of the window that F6 goes round: the header, the side bar, the
/// files (both sides of a split) and the details.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../commands/command.dart';
import '../explorer/explorer_regions.dart';

/// Put it around a part of the window. The next and the previous one follow
/// from where they are on the screen.
typedef LinuxRegion = ExplorerRegion;

/// The keyboard focus of the window, which `LinuxShell` puts around everything.
final linuxWindowFocusProvider = Provider<FocusScopeNode>((ref) {
  final node = FocusScopeNode(debugLabel: 'Linux Style window');
  ref.onDispose(node.dispose);
  return node;
});

/// For `linuxSpec`.
void linuxGoToRegion(CommandScope s, {required bool back}) =>
    LinuxRegion.go(s.ref.read(linuxWindowFocusProvider), back: back);
