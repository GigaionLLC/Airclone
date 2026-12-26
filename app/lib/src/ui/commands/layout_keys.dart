/// Which keys run which command, one table per layout: Airclone's here, that of
/// any other beside its shell (`explorer_keys.dart`, `mac_keys.dart`,
/// `linux_keys.dart`). The menus, the tooltips, the list of shortcuts and the
/// keyboard itself all read these.
///
/// A layout keeps the keys of the file manager it is modelled on, on every
/// system: only the main modifier differs (`primary_key.dart`).
library;

import 'package:flutter/services.dart';

import '../../state/host_platform.dart';
import 'primary_key.dart';

/// The keys of one layout, by command id. The first key of a command that this
/// keyboard has is the one menus show.
class LayoutKeys {
  const LayoutKeys(
    this.table, {
    this.ctrlToo = false,
    this.hidesBrowserKeys = false,
  });

  final Map<String, List<CommandKey>> table;

  /// On an Apple keyboard, Ctrl works beside Command.
  final bool ctrlToo;

  /// Do not name a key that the browser keeps for itself.
  final bool hidesBrowserKeys;

  /// The keys of command [id] on this keyboard.
  List<CommandKey> of(String id) => [
    for (final k in table[id] ?? const <CommandKey>[])
      if (k.isHere) k,
  ];

  /// [of], as far as they are worth telling.
  List<String> wordsOf(String id, {bool inBrowser = HostPlatform.isWeb}) => [
    for (final k in of(id))
      if (!(hidesBrowserKeys && inBrowser && k.browsersKeep)) k.words,
  ];
}

typedef _K = LogicalKeyboardKey;

/// Airclone's own, which `HomeScreen` runs. Ctrl on every system, as ever.
final aircloneKeys = LayoutKeys({
  'newFolder': [const CommandKey(_K.keyN, control: true, shift: true)],
  'cut': [const CommandKey(_K.keyX, control: true)],
  'copy': [const CommandKey(_K.keyC, control: true)],
  'undo': [const CommandKey(_K.keyZ, primary: true)],
  'paste': [const CommandKey(_K.keyV, control: true)],
  'rename': [const CommandKey(_K.f2)],
  'delete': [const CommandKey(_K.delete)],
  'deleteForGood': [const CommandKey(_K.delete, shift: true)],
  'selectAll': [const CommandKey(_K.keyA, control: true)],
  'copyPath': [const CommandKey(_K.keyC, control: true, shift: true)],
  'properties': [const CommandKey(_K.enter, alt: true)],
  'back': [
    const CommandKey(_K.arrowLeft, alt: true),
    const CommandKey(_K.backspace),
  ],
  'forward': [const CommandKey(_K.arrowRight, alt: true)],
  'up': [const CommandKey(_K.arrowUp, alt: true)],
  'refresh': [const CommandKey(_K.f5)],
  'editAddress': [
    const CommandKey(_K.keyL, control: true),
    const CommandKey(_K.keyD, alt: true),
    const CommandKey(_K.f4),
  ],
  'search': [const CommandKey(_K.keyF, control: true), const CommandKey(_K.f3)],
  'searchSubfolders': [const CommandKey(_K.keyF, control: true, shift: true)],
  'details': [
    const CommandKey(_K.keyP, alt: true, shift: true),
    const CommandKey(_K.keyI, control: true),
  ],
  'palette': [const CommandKey(_K.keyK, control: true)],
  'console': [const CommandKey(_K.keyJ, control: true)],
  'keyboardHelp': [const CommandKey(_K.f1)],
  'newTab': [const CommandKey(_K.keyT, control: true)],
  'closeTab': [const CommandKey(_K.keyW, control: true)],
  'reopenTab': [const CommandKey(_K.keyT, control: true, shift: true)],
  'splitView': [const CommandKey(_K.keyS, control: true, shift: true)],
});

/// What Explorer and the Linux file manager have in common. Neither changes it
/// here: a layout replaces a line in its own table, below `...commonKeys`.
final commonKeys = <String, List<CommandKey>>{
  'newFolder': [const CommandKey(_K.keyN, primary: true, shift: true)],
  'cut': [const CommandKey(_K.keyX, primary: true)],
  'copy': [const CommandKey(_K.keyC, primary: true)],
  'undo': [const CommandKey(_K.keyZ, primary: true)],
  'paste': [const CommandKey(_K.keyV, primary: true)],
  'rename': [const CommandKey(_K.f2)],
  'delete': [
    const CommandKey(_K.backspace, primary: true, on: KeyboardKind.apple),
    const CommandKey(_K.delete),
    // Command+D means something else to anyone with an Apple keyboard.
    const CommandKey(_K.keyD, primary: true, on: KeyboardKind.other),
  ],
  'deleteForGood': [
    const CommandKey(
      _K.backspace,
      primary: true,
      alt: true,
      on: KeyboardKind.apple,
    ),
    const CommandKey(_K.delete, shift: true),
  ],
  'selectAll': [const CommandKey(_K.keyA, primary: true)],
  'copyPath': [const CommandKey(_K.keyC, primary: true, shift: true)],
  'properties': [const CommandKey(_K.enter, alt: true)],
  'back': [
    const CommandKey(_K.arrowLeft, alt: true),
    const CommandKey(_K.backspace),
  ],
  'forward': [const CommandKey(_K.arrowRight, alt: true)],
  'up': [const CommandKey(_K.arrowUp, alt: true)],
  'refresh': [
    const CommandKey(_K.f5),
    const CommandKey(_K.keyR, primary: true),
  ],
  'editAddress': [
    const CommandKey(_K.keyL, primary: true),
    const CommandKey(_K.keyD, alt: true),
    const CommandKey(_K.f4),
  ],
  'search': [
    const CommandKey(_K.keyF, primary: true),
    const CommandKey(_K.f3),
    const CommandKey(_K.keyE, primary: true),
  ],
  'searchSubfolders': [const CommandKey(_K.keyF, primary: true, shift: true)],
  'details': [
    const CommandKey(_K.keyP, alt: true, shift: true),
    const CommandKey(_K.keyI, primary: true),
  ],
  'previewPane': [const CommandKey(_K.keyP, alt: true)],
  'palette': [const CommandKey(_K.keyK, primary: true)],
  'console': [const CommandKey(_K.keyJ, primary: true)],
  'keyboardHelp': [const CommandKey(_K.f1)],
  'newTab': [const CommandKey(_K.keyT, primary: true)],
  'closeTab': [const CommandKey(_K.keyW, primary: true)],
  'reopenTab': [const CommandKey(_K.keyT, primary: true, shift: true)],
  'splitView': [const CommandKey(_K.keyS, primary: true, shift: true)],
};
