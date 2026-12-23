import 'package:flutter/services.dart';

import 'drag_keys_held.dart';

({bool ctrl, bool shift}) dragModifiers() =>
    heldForDrag(HardwareKeyboard.instance);
