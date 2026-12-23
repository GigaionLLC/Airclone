/// What floats inside the window of the macOS Style layout: Quick Look and the
/// Get Info panels. They stand over the files and below every question.
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/device_form.dart';
import '../commands/app_commands.dart';
import '../commands/primary_key.dart' show isAppleKeys;
import '../theme/tokens.dart';
import 'mac_button.dart';
import 'mac_icons.dart';
import 'mac_info.dart';
import 'mac_quick_look.dart';
import 'mac_region.dart';
import 'mac_shell.dart';
import 'mac_style.dart';
import 'mac_toolbar.dart' show macMoreKey;

/// Whether the window of [s] has a [MacPanels]. A narrow one is arranged as
/// Airclone and a television has a form of its own, both with their own preview
/// and details.
bool macHasPanels(CommandScope s) =>
    MediaQuery.sizeOf(s.context).width >= MacShell.narrowest &&
    s.ref.read(deviceFormProvider) != DeviceForm.tv;

class MacPanels extends ConsumerStatefulWidget {
  const MacPanels({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<MacPanels> createState() => _MacPanelsState();
}

class _MacPanelsState extends ConsumerState<MacPanels> {
  /// Alt went down and nothing has happened since.
  bool _altAlone = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_key);
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_key);
    super.dispose();
  }

  /// Alt by itself opens the (...) menu, where a Mac would have its menu bar. Not
  /// the right one: on many keyboards that writes letters.
  KeyEventResult _key(KeyEvent e) {
    if (isAppleKeys || e.logicalKey != LogicalKeyboardKey.altLeft) {
      _altAlone = false;
    } else if (e is KeyDownEvent) {
      _altAlone =
          !e.synthesized &&
          HardwareKeyboard.instance.logicalKeysPressed.length == 1;
    } else if (e is KeyUpEvent && _altAlone) {
      _altAlone = false;
      // Made up by the system when the key was let go in another window.
      if (e.synthesized || !ref.read(macWindowFocusProvider).hasFocus) {
        return KeyEventResult.ignored;
      }
      final button = macMoreKey.currentState;
      if (button == null) return KeyEventResult.ignored;
      button.open();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final look = ref.watch(macQuickLookProvider);
    final infos = ref.watch(macInfoProvider);
    return Listener(
      onPointerDown: (_) => _altAlone = false,
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          children: [
            Positioned.fill(child: widget.child),
            if (look != null)
              MacQuickLookPanel(
                key: ValueKey(look.id),
                look: look,
                room: box.biggest,
              ),
            for (final (n, info) in infos.indexed)
              MacInfoPanel(
                key: ValueKey(info.id),
                info: info,
                place: n,
                room: box.biggest,
              ),
          ],
        ),
      ),
    );
  }
}

/// Where a panel of [size] goes that was put at [at]: all of it in the window, or
/// at least the row that moves it.
Offset macKeepIn(Offset at, Size size, Size room) => Offset(
  at.dx.clamp(0, max(0, room.width - size.width)),
  at.dy.clamp(0, max(0, room.height - size.height)),
);

/// The frame of a floating panel. Its top row moves it.
class MacPanelFrame extends StatelessWidget {
  const MacPanelFrame({
    super.key,
    required this.label,
    required this.onClose,
    required this.onMove,
    this.onDoubleTap,
    this.start = const [],
    required this.title,
    this.end = const [],
    this.fills = true,
    required this.child,
  });

  /// For screen readers.
  final String label;
  final VoidCallback onClose;
  final void Function(Offset by) onMove;
  final VoidCallback? onDoubleTap;

  /// Buttons beside the one that closes, and at the other end.
  final List<Widget> start;
  final Widget title;
  final List<Widget> end;

  /// [child] fills a given height; otherwise the panel is as high as it needs.
  final bool fills;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final corner = BorderRadius.circular(MacSizes.windowRadius);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: label,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: corner,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? .5 : .28),
              blurRadius: 30,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Material(
          color: s.content,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: corner,
            side: BorderSide(
              color: dark
                  ? Colors.white.withValues(alpha: .2)
                  : Colors.black.withValues(alpha: .16),
            ),
          ),
          child: Column(
            mainAxisSize: fills ? MainAxisSize.max : MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: s.size.panelBar,
                padding: const EdgeInsets.symmetric(horizontal: Space.x1),
                decoration: BoxDecoration(
                  color: s.toolbar,
                  border: Border(bottom: BorderSide(color: s.line)),
                ),
                child: Row(
                  children: [
                    MacToolbarButton(
                      glyph: Glyph.close,
                      label: 'Close',
                      onPressed: onClose,
                    ),
                    ...start,
                    // Not around the buttons, whose presses would wait to
                    // see whether they are half of a double-click.
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        excludeFromSemantics: true,
                        onPanUpdate: (d) => onMove(d.delta),
                        onDoubleTap: onDoubleTap,
                        child: SizedBox(
                          height: double.infinity,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Space.x2,
                            ),
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: title,
                            ),
                          ),
                        ),
                      ),
                    ),
                    ...end,
                  ],
                ),
              ),
              if (fills) Expanded(child: child) else Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// Something with a keyboard of its own. No key pressed in here reaches the
/// window, or Delete would act on the files behind it.
class MacOwnKeys extends StatefulWidget {
  const MacOwnKeys({
    super.key,
    required this.onClose,
    this.onPress,
    this.takesKeyboard = true,
    required this.child,
  });

  /// Has the keyboard at once, and not only when it is pressed.
  final bool takesKeyboard;

  /// Esc.
  final VoidCallback onClose;

  /// A press anywhere in it.
  final VoidCallback? onPress;
  final Widget child;

  /// Whether the keyboard is in one.
  static bool get hasFocus =>
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<MacOwnKeys>() !=
      null;

  @override
  State<MacOwnKeys> createState() => _MacOwnKeysState();
}

class _MacOwnKeysState extends State<MacOwnKeys> {
  final _scope = FocusScopeNode(debugLabel: 'panel');

  /// Had it before, and gets it back.
  final _before = FocusManager.instance.primaryFocus;

  @override
  void initState() {
    super.initState();
    if (!widget.takesKeyboard) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scope.requestFocus();
    });
  }

  @override
  void dispose() {
    final before = _before;
    if (_scope.hasFocus && (before?.context?.mounted ?? false)) {
      before!.requestFocus();
    }
    _scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: (_, _) => KeyEventResult.skipRemainingHandlers,
    child: Shortcuts(
      shortcuts: WidgetsApp.defaultShortcuts,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
        },
        // A press anywhere in it takes the keyboard back from the files.
        child: Listener(
          onPointerDown: (_) {
            if (!_scope.hasFocus) _scope.requestFocus();
            widget.onPress?.call();
          },
          child: FocusScope(node: _scope, child: widget.child),
        ),
      ),
    ),
  );
}
