/// Which keys run which command, one table per layout. The menus, the tooltips,
/// the list of shortcuts and the keyboard itself all read these.
///
/// A layout keeps the keys of the file manager it is modelled on, on every
/// system: only the main modifier differs (`primary_key.dart`).
library;

import 'package:flutter/services.dart';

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
  List<String> wordsOf(String id) => [
    for (final k in of(id))
      if (!hidesBrowserKeys || !k.isBrowsers) k.words,
  ];
}

typedef _K = LogicalKeyboardKey;

/// Airclone's own, which `HomeScreen` runs. Ctrl on every system, as ever.
final aircloneKeys = LayoutKeys({
  'newFolder': [const CommandKey(_K.keyN, control: true, shift: true)],
  'cut': [const CommandKey(_K.keyX, control: true)],
  'copy': [const CommandKey(_K.keyC, control: true)],
  'paste': [const CommandKey(_K.keyV, control: true)],
  'rename': [const CommandKey(_K.f2)],
  'delete': [const CommandKey(_K.delete)],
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
  'keyboardHelp': [const CommandKey(_K.f1)],
  'newTab': [const CommandKey(_K.keyT, control: true)],
  'closeTab': [const CommandKey(_K.keyW, control: true)],
  'reopenTab': [const CommandKey(_K.keyT, control: true, shift: true)],
});

/// What Explorer and the Linux file manager have in common.
final _common = <String, List<CommandKey>>{
  'newFolder': [const CommandKey(_K.keyN, primary: true, shift: true)],
  'cut': [const CommandKey(_K.keyX, primary: true)],
  'copy': [const CommandKey(_K.keyC, primary: true)],
  'paste': [const CommandKey(_K.keyV, primary: true)],
  'rename': [const CommandKey(_K.f2)],
  'delete': [
    const CommandKey(_K.backspace, primary: true, on: KeyboardKind.apple),
    const CommandKey(_K.delete),
    const CommandKey(_K.delete, shift: true),
    // Command+D means something else to anyone with an Apple keyboard.
    const CommandKey(_K.keyD, primary: true, on: KeyboardKind.other),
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
  'keyboardHelp': [const CommandKey(_K.f1)],
  'newTab': [const CommandKey(_K.keyT, primary: true)],
  'closeTab': [const CommandKey(_K.keyW, primary: true)],
  'reopenTab': [const CommandKey(_K.keyT, primary: true, shift: true)],
};

/// Enter, the arrows and the keys that change tabs are the file area's and the
/// shell's own there.
final explorerKeys = LayoutKeys({
  ..._common,
  // Ctrl+Shift+8 is for the Content view, once there is one.
  for (final (key, view) in const [
    (_K.digit1, 'icons168'),
    (_K.digit2, 'icons128'),
    (_K.digit3, 'icons96'),
    (_K.digit4, 'icons80'),
    (_K.digit5, 'columns'),
    (_K.digit6, 'list'),
    (_K.digit7, 'tiles'),
  ])
    'view.$view': [CommandKey(key, primary: true, shift: true)],
}, ctrlToo: true);

/// A start: Explorer's keys with those of the Linux file manager on top.
final linuxKeys = LayoutKeys(
  {
    ..._common,
    'openItem': [const CommandKey(_K.enter)],
    'preview': [const CommandKey(_K.space)],
    'view.list': [const CommandKey(_K.digit1, primary: true)],
    'view.grid': [const CommandKey(_K.digit2, primary: true)],
    'navPane': [const CommandKey(_K.f9)],
    'nextTab': [const CommandKey(_K.tab, control: true)],
    'previousTab': [const CommandKey(_K.tab, control: true, shift: true)],
    'settings': [const CommandKey(_K.comma, primary: true)],
  },
  ctrlToo: true,
  hidesBrowserKeys: true,
);

const _other = KeyboardKind.other;
const _apple = KeyboardKind.apple;

/// Enter renames. What Ctrl does by itself on a Mac is left to the system.
final macKeys = LayoutKeys({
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
  'view.list': [const CommandKey(_K.digit2, primary: true)],
  'view.columnView': [const CommandKey(_K.digit3, primary: true)],
  'view.media': [const CommandKey(_K.digit4, primary: true)],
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
  'copy': [const CommandKey(_K.keyC, primary: true)],
  'cut': [const CommandKey(_K.keyX, primary: true, on: _other)],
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
  'previewPane': [const CommandKey(_K.keyP, primary: true, shift: true)],
  'copyPath': [const CommandKey(_K.keyC, primary: true, alt: true)],
  'selectAll': [const CommandKey(_K.keyA, primary: true)],
  'selectNone': [const CommandKey(_K.keyA, primary: true, alt: true)],
  'newTab': [const CommandKey(_K.keyT, primary: true)],
  'closeTab': [const CommandKey(_K.keyW, primary: true)],
  'reopenTab': [const CommandKey(_K.keyT, primary: true, shift: true)],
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
  'keyboardHelp': [const CommandKey(_K.f1)],
  'settings': [const CommandKey(_K.comma, primary: true)],
}, hidesBrowserKeys: true);
