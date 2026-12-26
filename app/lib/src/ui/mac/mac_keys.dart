/// The keys of the macOS Style layout, by command id. See `layout_keys.dart`.
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../commands/layout_keys.dart';
import '../commands/primary_key.dart';
import 'mac_options.dart';

typedef _K = LogicalKeyboardKey;

const _other = KeyboardKind.other;
const _apple = KeyboardKind.apple;

/// The table, with the two lines that "Enter opens" swaps.
class MacKeys extends LayoutKeys {
  MacKeys(super.table) : super(hidesBrowserKeys: true);

  /// Kept as the switch is by [watchMacKeys]. Everything that reads the table,
  /// such as the menus, does so without a `ref`.
  bool enterOpens = false;

  @override
  List<CommandKey> of(String id) => switch (id) {
    'openItem' when enterOpens => [const CommandKey(_K.enter), ...super.of(id)],
    'rename' when enterOpens => const [CommandKey(_K.f2)],
    _ => super.of(id),
  };
}

/// For the build of the window, before anything in it asks for a key.
void watchMacKeys(WidgetRef ref) =>
    macKeys.enterOpens = ref.watch(macEnterOpensProvider);

/// Enter renames. What Ctrl does by itself on a Mac is left to the system.
final macKeys = MacKeys({
  'rename': [const CommandKey(_K.enter), const CommandKey(_K.f2, on: _other)],
  'openItem': [
    const CommandKey(_K.arrowDown, primary: true),
    const CommandKey(_K.keyO, primary: true),
  ],
  'preview': [
    const CommandKey(_K.space),
    const CommandKey(_K.keyY, primary: true, on: _apple),
  ],
  'view.grid': [const CommandKey(_K.digit1, primary: true)],
  'view.folders': [const CommandKey(_K.digit2, primary: true)],
  'view.columnView': [const CommandKey(_K.digit3, primary: true)],
  'view.gallery': [const CommandKey(_K.digit4, primary: true)],
  'up': [
    const CommandKey(_K.arrowUp, primary: true),
    const CommandKey(_K.arrowUp, alt: true, on: _other),
    // On a Mac this is the key called Delete.
    const CommandKey(_K.backspace, on: _other),
  ],
  'back': [
    const CommandKey(_K.bracketLeft, primary: true),
    const CommandKey(_K.arrowLeft, alt: true, on: _other),
  ],
  'forward': [
    const CommandKey(_K.bracketRight, primary: true),
    const CommandKey(_K.arrowRight, alt: true, on: _other),
  ],
  'delete': [
    const CommandKey(_K.backspace, primary: true, on: _apple),
    const CommandKey(_K.delete, primary: true, on: _other),
    const CommandKey(_K.delete, on: _other),
  ],
  // Ctrl+Alt+Delete is the system's elsewhere.
  'deleteForGood': [
    const CommandKey(_K.backspace, primary: true, alt: true, on: _apple),
    const CommandKey(_K.delete, shift: true, on: _other),
    const CommandKey(_K.backspace, primary: true, alt: true, on: _other),
  ],
  'copy': [const CommandKey(_K.keyC, primary: true)],
  'cut': [const CommandKey(_K.keyX, primary: true, on: _other)],
  'undo': [const CommandKey(_K.keyZ, primary: true)],
  'paste': [const CommandKey(_K.keyV, primary: true)],
  'moveHere': [const CommandKey(_K.keyV, primary: true, alt: true)],
  'duplicate': [const CommandKey(_K.keyD, primary: true)],
  'getInfo': [
    const CommandKey(_K.keyI, primary: true),
    const CommandKey(_K.enter, alt: true, on: _other),
  ],
  'newFolder': [const CommandKey(_K.keyN, primary: true, shift: true)],
  'goToFolder': [
    const CommandKey(_K.keyG, primary: true, shift: true),
    const CommandKey(_K.keyL, primary: true, on: _other),
    const CommandKey(_K.f4, on: _other),
  ],
  'navPane': [
    const CommandKey(_K.keyS, primary: true, control: true, on: _apple),
    const CommandKey(_K.keyS, primary: true, alt: true),
  ],
  'pathBar': [const CommandKey(_K.keyP, primary: true, alt: true)],
  'statusBar': [const CommandKey(_K.slash, primary: true)],
  'hiddenFiles': [const CommandKey(_K.period, primary: true, shift: true)],
  'previewPane': [const CommandKey(_K.keyP, primary: true, shift: true)],
  'copyPath': [const CommandKey(_K.keyC, primary: true, alt: true)],
  'selectAll': [const CommandKey(_K.keyA, primary: true)],
  'selectNone': [const CommandKey(_K.keyA, primary: true, alt: true)],
  'newTab': [const CommandKey(_K.keyT, primary: true)],
  'closeTab': [const CommandKey(_K.keyW, primary: true)],
  'reopenTab': [const CommandKey(_K.keyT, primary: true, shift: true)],
  'splitView': [const CommandKey(_K.keyS, primary: true, shift: true)],
  'nextTab': [const CommandKey(_K.tab, control: true)],
  'previousTab': [const CommandKey(_K.tab, control: true, shift: true)],
  'search': [
    const CommandKey(_K.keyF, primary: true),
    const CommandKey(_K.f3, on: _other),
  ],
  'searchSubfolders': [const CommandKey(_K.keyF, primary: true, shift: true)],
  'refresh': [
    const CommandKey(_K.keyR, primary: true),
    const CommandKey(_K.f5),
  ],
  'palette': [const CommandKey(_K.keyK, primary: true)],
  'console': [const CommandKey(_K.keyJ, primary: true)],
  'nextRegion': [const CommandKey(_K.f6)],
  'previousRegion': [const CommandKey(_K.f6, shift: true)],
  'keyboardHelp': [const CommandKey(_K.f1)],
  'settings': [const CommandKey(_K.comma, primary: true)],
});
