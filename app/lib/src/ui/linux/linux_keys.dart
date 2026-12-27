/// The keys of the Linux Style layout, by command id. See `layout_keys.dart`.
///
/// Written out in full, with nothing taken from another layout: a key that means
/// one thing there and another here must never come along by itself. Ctrl+D pins
/// the open folder and deletes nothing, and Backspace does nothing at all.
library;

import 'package:flutter/services.dart';

import '../commands/layout_keys.dart';
import '../commands/primary_key.dart';

typedef _K = LogicalKeyboardKey;

const _other = KeyboardKind.other;
const _apple = KeyboardKind.apple;

final linuxKeys = LayoutKeys({
  // Files.
  'openItem': [
    const CommandKey(_K.enter),
    const CommandKey(_K.keyO, primary: true),
    const CommandKey(_K.arrowDown, alt: true),
  ],
  'openNewTab': [const CommandKey(_K.enter, primary: true)],
  'preview': [const CommandKey(_K.space)],
  'rename': [const CommandKey(_K.f2)],
  'delete': [
    const CommandKey(_K.backspace, primary: true, on: _apple),
    const CommandKey(_K.delete),
  ],
  // Past the bin, and always with the question.
  'deleteForGood': [
    const CommandKey(_K.backspace, primary: true, alt: true, on: _apple),
    const CommandKey(_K.delete, shift: true),
  ],
  'newFolder': [const CommandKey(_K.keyN, primary: true, shift: true)],
  'getInfo': [
    const CommandKey(_K.enter, alt: true),
    const CommandKey(_K.keyI, primary: true),
  ],
  'copy': [
    const CommandKey(_K.keyC, primary: true),
    const CommandKey(_K.insert, primary: true),
  ],
  'cut': [const CommandKey(_K.keyX, primary: true)],
  'undo': [const CommandKey(_K.keyZ, primary: true)],
  'paste': [
    const CommandKey(_K.keyV, primary: true),
    const CommandKey(_K.insert, shift: true),
  ],
  'selectAll': [const CommandKey(_K.keyA, primary: true)],
  'invertSelection': [const CommandKey(_K.keyI, primary: true, shift: true)],
  'selectPattern': [const CommandKey(_K.keyS, primary: true)],
  'pin': [const CommandKey(_K.keyD, primary: true)],
  // Getting around.
  'back': [const CommandKey(_K.arrowLeft, alt: true)],
  'forward': [const CommandKey(_K.arrowRight, alt: true)],
  'up': [const CommandKey(_K.arrowUp, alt: true)],
  'goHome': [const CommandKey(_K.home, alt: true)],
  'editAddress': [
    const CommandKey(_K.keyL, primary: true),
    const CommandKey(_K.slash),
    // Where it needs Shift, as on a German keyboard.
    const CommandKey(_K.slash, shift: true),
    const CommandKey(_K.tilde, shift: true),
  ],
  'search': [const CommandKey(_K.keyF, primary: true)],
  'searchSubfolders': [const CommandKey(_K.keyF, primary: true, shift: true)],
  'palette': [const CommandKey(_K.keyK, primary: true)],
  'console': [const CommandKey(_K.keyJ, primary: true)],
  'folderMenu': [const CommandKey(_K.f10)],
  'refresh': [
    const CommandKey(_K.f5),
    const CommandKey(_K.keyR, primary: true),
  ],
  // The view.
  'view.folders': [const CommandKey(_K.digit1, primary: true)],
  'view.grid': [const CommandKey(_K.digit2, primary: true)],
  // Where + needs Shift, and where it does not.
  'iconsLarger': [
    const CommandKey(_K.add, primary: true),
    const CommandKey(_K.equal, primary: true),
    const CommandKey(_K.add, primary: true, shift: true),
    const CommandKey(_K.equal, primary: true, shift: true),
    const CommandKey(_K.numpadAdd, primary: true),
  ],
  'iconsSmaller': [
    const CommandKey(_K.minus, primary: true),
    const CommandKey(_K.numpadSubtract, primary: true),
  ],
  'iconsNormal': [
    const CommandKey(_K.digit0, primary: true),
    const CommandKey(_K.numpad0, primary: true),
  ],
  // On a Mac the system hides the app with it.
  'hiddenFiles': [const CommandKey(_K.keyH, primary: true, on: _other)],
  'navPane': [const CommandKey(_K.f9)],
  // Tabs.
  'newTab': [const CommandKey(_K.keyT, primary: true)],
  'closeTab': [const CommandKey(_K.keyW, primary: true)],
  'reopenTab': [const CommandKey(_K.keyT, primary: true, shift: true)],
  'splitView': [const CommandKey(_K.keyS, primary: true, shift: true)],
  'nextTab': [
    const CommandKey(_K.pageDown, primary: true),
    const CommandKey(_K.tab, control: true),
  ],
  'previousTab': [
    const CommandKey(_K.pageUp, primary: true),
    const CommandKey(_K.tab, control: true, shift: true),
  ],
  for (final (n, digit) in const [
    _K.digit1,
    _K.digit2,
    _K.digit3,
    _K.digit4,
    _K.digit5,
    _K.digit6,
    _K.digit7,
    _K.digit8,
    _K.digit9,
  ].indexed)
    'tab.${n + 1}': [CommandKey(digit, alt: true)],
  'moveTabLeft': [const CommandKey(_K.pageUp, primary: true, shift: true)],
  'moveTabRight': [const CommandKey(_K.pageDown, primary: true, shift: true)],
  'tabOverview': [const CommandKey(_K.keyO, primary: true, shift: true)],
  // The app.
  'settings': [const CommandKey(_K.comma, primary: true)],
  'keyboardHelp': [
    const CommandKey(_K.f1),
    const CommandKey(_K.question, primary: true, shift: true),
    const CommandKey(_K.slash, primary: true, shift: true),
  ],
  'nextRegion': [const CommandKey(_K.f6)],
  'previousRegion': [const CommandKey(_K.f6, shift: true)],
}, hidesBrowserKeys: true);
