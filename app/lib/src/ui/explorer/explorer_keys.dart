/// The keys of the Explorer layout, by command id. See `layout_keys.dart`.
library;

import 'package:flutter/services.dart';

import '../commands/layout_keys.dart';
import '../commands/primary_key.dart';

/// [text] with the first key of the command [id] behind it, for a tooltip. No key
/// that a browser keeps for itself.
String explorerTip(String text, String id) =>
    switch (explorerKeys.wordsOf(id).firstOrNull) {
      final keys? => '$text ($keys)',
      null => text,
    };

typedef _K = LogicalKeyboardKey;

/// Enter, the arrows and the keys that change tabs are the file area's and the
/// shell's own there.
final explorerKeys = LayoutKeys(
  {
    ...commonKeys,
    for (final (key, view) in const [
      (_K.digit1, 'icons168'),
      (_K.digit2, 'icons128'),
      (_K.digit3, 'icons96'),
      (_K.digit4, 'icons72'),
      (_K.digit5, 'columns'),
      (_K.digit6, 'list'),
      (_K.digit7, 'tiles'),
      (_K.digit8, 'content'),
    ])
      'view.$view': [CommandKey(key, primary: true, shift: true)],
  },
  ctrlToo: true,
  hidesBrowserKeys: true,
);
