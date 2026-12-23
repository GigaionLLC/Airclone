/// The keys of the Linux Style layout, by command id. See `layout_keys.dart`.
library;

import 'package:flutter/services.dart';

import '../commands/layout_keys.dart';
import '../commands/primary_key.dart';

typedef _K = LogicalKeyboardKey;

/// A start: Explorer's keys with those of the Linux file manager on top.
final linuxKeys = LayoutKeys(
  {
    ...commonKeys,
    // Not Ctrl+D, which adds a bookmark in the Linux file manager: with a bin
    // there is no question to stop it.
    'delete': [
      const CommandKey(_K.backspace, primary: true, on: KeyboardKind.apple),
      const CommandKey(_K.delete),
    ],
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
