/// The parts of the window that F6 goes round: the side bar, the files (both
/// sides of a split), the preview and the path bar.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart' show activePaneProvider;
import '../../state/explorer_view.dart' show ExplorerFileAsk, askExplorerFiles;
import '../commands/command.dart';
import '../explorer/explorer_regions.dart';
import 'mac_content.dart';
import 'mac_path_bar.dart';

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

/// Puts the keyboard in the files of [pane], or of the active one; with [first]
/// also on the first of them. It selects nothing by itself.
void macFocusFiles(WidgetRef ref, {int? pane, bool first = false}) {
  final window = ref.read(macWindowFocusProvider);
  final now = FocusManager.instance.primaryFocus;
  // Files that are still being listed may not take it. The field or the place
  // that had it lets go all the same.
  if (now != null &&
      now.ancestors.contains(window) &&
      (now.context?.findAncestorWidgetOfExactType<MacContent>() == null ||
          now.context?.findAncestorWidgetOfExactType<MacPathBar>() != null)) {
    now.unfocus();
  }
  askExplorerFiles(
    ref,
    pane ?? ref.read(activePaneProvider),
    first ? ExplorerFileAsk.focusFirst : ExplorerFileAsk.focus,
  );
}

/// True while a tab comes to the front without the keyboard following it.
final macKeepsKeyboardProvider = StateProvider<bool>((_) => false);

/// Whether the empty room above the side bar moves the window now, instead of
/// that in the toolbar. Windows knows one such place at a time, so it is always
/// the one the mouse was over last.
final macSideMovesWindowProvider = StateProvider<bool>((_) => false);
