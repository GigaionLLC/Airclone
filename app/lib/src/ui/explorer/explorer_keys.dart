/// The keys of the Explorer layout, by command id. See `layout_keys.dart`.
library;

import 'package:flutter/services.dart';

import '../commands/layout_keys.dart';
import '../commands/primary_key.dart';

typedef _K = LogicalKeyboardKey;

/// Enter, the arrows and the keys that change tabs are the file area's and the
/// shell's own there.
final explorerKeys = LayoutKeys({
  ...commonKeys,
  // Ctrl+Shift+8 is for the Content view, once there is one.
  for (final (key, view) in const [
    (_K.digit1, 'icons168'),
    (_K.digit2, 'icons128'),
    (_K.digit3, 'icons96'),
    (_K.digit4, 'icons72'),
    (_K.digit5, 'columns'),
    (_K.digit6, 'list'),
    (_K.digit7, 'tiles'),
  ])
    'view.$view': [CommandKey(key, primary: true, shift: true)],
}, ctrlToo: true);
