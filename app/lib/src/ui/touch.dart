import 'package:flutter/widgets.dart';

import '../state/host_platform.dart';

/// Whether the primary pointer is a finger (phone/tablet) rather than a mouse.
/// Touch-first surfaces open files with a single tap and use long-press where
/// desktop uses right-click; selection happens through the long-press menu.
final bool isTouchPrimary = HostPlatform.isAndroid || HostPlatform.isIOS;

/// Whether files are dragged by the app itself, with a mouse on a tablet or a
/// phone. The drags of the system are for computers: there they can leave the
/// app, while here they would take the long press that fingers need.
bool get dragsInApp => debugDragsInApp ?? isTouchPrimary;
@visibleForTesting
bool? debugDragsInApp;

/// Whether a text-editing field currently owns the keyboard. Plain-key
/// shortcuts (Space/Enter/Backspace…) and clipboard chords must not fire while
/// the user is typing — CallbackShortcuts sits closer to the focus leaf than
/// the framework's text-editing shortcuts and would steal the key otherwise.
bool textEditingHasFocus() => textFieldHasFocus() || ownKeysHaveFocus();

/// Whether the keyboard is in a text field, and not only on a button beside it.
bool textFieldHasFocus() {
  final ctx = FocusManager.instance.primaryFocus?.context;
  return ctx != null &&
      (ctx.widget is EditableText ||
          ctx.findAncestorStateOfType<EditableTextState>() != null);
}

/// Whether the keyboard is inside [OwnKeys].
bool ownKeysHaveFocus() =>
    FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<OwnKeys>() !=
    null;

/// Around a part of the window in which every key is its own, on its buttons as
/// much as in its text field, such as the console below the files. Delete
/// pressed there must not reach the files that are selected above it.
class OwnKeys extends StatelessWidget {
  const OwnKeys({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
