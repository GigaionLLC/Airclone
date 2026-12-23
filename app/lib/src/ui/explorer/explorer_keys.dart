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

const _macPictures = [_K.digit3, _K.digit4, _K.digit5, _K.digit6];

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
      'view.$view': [
        // With Command, a Mac takes a picture of the screen.
        if (_macPictures.contains(key))
          CommandKey(key, control: true, shift: true, on: KeyboardKind.apple),
        CommandKey(
          key,
          primary: true,
          shift: true,
          on: _macPictures.contains(key)
              ? KeyboardKind.other
              : KeyboardKind.any,
        ),
      ],
  },
  ctrlToo: true,
  hidesBrowserKeys: true,
);
