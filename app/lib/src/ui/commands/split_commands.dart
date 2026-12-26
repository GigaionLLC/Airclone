/// The Split button, its key, the x of a side, and what they say.
library;

import '../../state/display_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/device_form.dart';
import '../../state/explorer_view.dart' show ExplorerFileAsk, askExplorerFiles;
import '../../state/pane_layout.dart';
import '../../state/shell_layout.dart' show jobsDockExpandedProvider;
import '../../state/split_sides.dart';
import '../../state/window_tabs.dart';
import '../touch.dart' show textEditingHasFocus;
import 'app_commands.dart';
import 'file_actions.dart' show openInOtherPane;
import 'side_panes.dart';

/// What the empty side of a split says.
const kChooseForSide = 'Choose what to show on this side';

/// Why the window cannot be split now, or null when it can. One that is split
/// can always be put back together.
String? splitBlocked(CommandScope s) {
  final tabs = s.tabs;
  if (tabs.enabled) {
    final tab = tabs.tabs[s.tabIndex];
    if (tab.split) return null;
    if (tab.kind == PaneKind.console) return 'A console cannot be split';
    // Those layouts show one side at a time there, which always fits.
    if (s.ref.read(deviceFormProvider) == DeviceForm.tv) return null;
  }
  final panes = s.ref.read(sidePanesProvider);
  if (s.split || panes.sides.splits || panes.splitsFolded) return null;
  final device = s.ref.read(deviceFormProvider);
  return switch (device) {
    DeviceForm.desktop ||
    DeviceForm.web ||
    DeviceForm.tv => 'Make the window wider to show two sides',
    DeviceForm.phone || DeviceForm.tablet when !panes.splitsTurned =>
      'This screen is too small for two sides',
    DeviceForm.phone => 'Turn the phone to show two sides',
    DeviceForm.tablet => 'Turn the tablet to show two sides',
  };
}

/// Whether the tab meant is split: the one clicked, or else the one in front.
bool isSplit(CommandScope s) =>
    s.tabs.enabled ? s.tabs.tabs[s.tabIndex].split : s.split;

/// Splits, or closes the split. Without room for it, says why.
void toggleSplit(CommandScope s) {
  if (splitBlocked(s) case final why?) return _say(s.context, '$why.');
  if (s.clickedTab != null && s.tabs.enabled) {
    s.ref.read(windowTabsProvider.notifier).select(s.tabId);
  }
  if (_toggle(s.ref)) _sayRunning(s.context);
  _focusFiles(s.ref);
}

/// Splits for something that opens on the other side, or gives the reason why
/// that is not possible. Does nothing when there are two sides already.
String? splitFor(CommandScope s) {
  if (!s.ref.read(singlePaneProvider)) return null;
  if (splitBlocked(s) case final why?) return why;
  _toggle(s.ref);
  return null;
}

/// The transfers were closed to have room for two sides.
final _closedForSplit = StateProvider<bool>((_) => false);

bool _toggle(WidgetRef ref) {
  if (ref.read(singlePaneProvider) &&
      ref.read(sidePanesProvider).splitsFolded) {
    ref.read(jobsDockExpandedProvider.notifier).state = false;
    ref.read(_closedForSplit.notifier).state = true;
  }
  final running = ref.read(splitSidesProvider).toggle();
  _bringTransfersBack(ref);
  return running;
}

void _bringTransfersBack(WidgetRef ref) {
  if (!ref.read(singlePaneProvider) || !ref.read(_closedForSplit)) return;
  ref.read(_closedForSplit.notifier).state = false;
  ref.read(jobsDockExpandedProvider.notifier).state = true;
}

/// Opens [path] of [remote] on the side beside [pane], splitting for it.
Future<void> openOnOtherSide(
  BuildContext context,
  WidgetRef ref,
  int pane,
  Remote remote,
  String path,
) async {
  if (splitFor(CommandScope(context, ref)) case final why?) {
    return _say(context, '$why.');
  }
  await openInOtherPane(ref, pane, remote, path);
}

/// The x of side [side]: the other one stays.
void closeSplitSide(BuildContext context, WidgetRef ref, int side) {
  final running = ref.read(splitSidesProvider).closeSide(side);
  _bringTransfersBack(ref);
  if (running) _sayRunning(context);
  _focusFiles(ref);
}

/// Shows the side that was closed last again.
void bringSideBack(WidgetRef ref) {
  ref.read(splitSidesProvider).bringBack();
  _focusFiles(ref);
}

/// Has the keyboard in the Airclone layout, where the files leave it with the
/// whole window.
final classicKeysProvider = Provider<FocusNode>((ref) {
  final node = FocusNode(debugLabel: 'classic keys');
  ref.onDispose(node.dispose);
  return node;
});

/// The keyboard goes to the side in use, once that is on the screen.
void _focusFiles(WidgetRef ref) {
  if (!ref.read(windowTabsProvider).enabled) {
    final keys = ref.read(classicKeysProvider);
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (keys.context?.mounted != true) return;
        final now = FocusManager.instance.primaryFocus;
        // It was in a side that is gone, or in a text field of the other one. On
        // a button it stays.
        if (now == null || now is FocusScopeNode || textEditingHasFocus()) {
          keys.requestFocus();
        }
      })
      ..ensureVisualUpdate();
    return;
  }
  final asked = ref.read(activePaneProvider);
  WidgetsBinding.instance
    ..addPostFrameCallback((_) {
      if (!ref.context.mounted) return;
      if (ref.read(activePaneProvider) != asked) return;
      askExplorerFiles(ref, asked, ExplorerFileAsk.focus);
    })
    ..ensureVisualUpdate();
}

void _sayRunning(BuildContext context) =>
    _say(context, 'A command is still running in the console.');

void _say(BuildContext context, String what) =>
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(displayText(what))));

/// What a Split button shows, in every layout.
@immutable
class SplitButtonLook {
  const SplitButtonLook._({required this.on, required this.why, this.keys});

  /// For the build of a button: it is built again when any of it changes.
  factory SplitButtonLook.watch(BuildContext context, WidgetRef ref) {
    ref
      ..watch(singlePaneProvider)
      ..watch(
        sidePanesProvider.select(
          (p) => (p.sides, p.splitsTurned, p.splitsFolded),
        ),
      )
      ..watch(deviceFormProvider)
      ..watch(
        windowTabsProvider.select((w) {
          final tab = w.tabs.elementAtOrNull(w.current);
          return (tab?.id, tab?.kind, tab?.split);
        }),
      );
    final s = CommandScope(context, ref);
    return SplitButtonLook._(
      on: isSplit(s),
      why: splitBlocked(s),
      keys: s.shortcutOf(AppCommands.splitView),
    );
  }

  static const label = 'Split';

  /// The window is split.
  final bool on;

  /// Why it cannot be split now. The button is dim then, but still says this
  /// when it is pressed: a finger sees no tooltip.
  final String? why;
  final String? keys;

  bool get dim => why != null;

  String get tooltip {
    final first = on
        ? 'Close the split'
        : why == null
        ? 'Split: show two folders at once'
        : label;
    return [keys == null ? first : '$first ($keys)', ?why].join('\n');
  }
}
