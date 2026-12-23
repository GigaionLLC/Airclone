import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/device_form.dart';
import '../../state/engine_controller.dart';
import '../../state/explorer_view.dart' show ExplorerFileAsk, askExplorerFiles;
import '../../state/shell_layout.dart';
import '../../state/window_tabs.dart';
import '../commands/app_commands.dart';
import '../commands/side_panes.dart';
import '../layout_kit/back.dart';
import '../layouts/plain_shell.dart';
import '../touch.dart' show isTouchPrimary, textEditingHasFocus;
import 'linux_content.dart';
import 'linux_file_area.dart' show linuxLastPressProvider;
import 'linux_fit.dart';
import 'linux_header.dart';
import 'linux_narrow_shell.dart';
import 'linux_properties.dart';
import 'linux_region.dart';
import 'linux_search_field.dart';
import 'linux_sidebar.dart';
import 'linux_style.dart';
import 'linux_tabs.dart';
import 'linux_touch.dart';

/// The Linux Style layout. Its place in the app is in `linux_spec.dart`.
///
/// It holds what every form shares: the keyboard, the extra mouse buttons, the
/// system's Back, and whether the window has the focus.
class LinuxShell extends ConsumerStatefulWidget {
  const LinuxShell({super.key});

  @override
  ConsumerState<LinuxShell> createState() => _LinuxShellState();
}

class _LinuxShellState extends ConsumerState<LinuxShell> {
  late final FocusScopeNode _window = ref.read(linuxWindowFocusProvider);
  late final AppLifecycleListener _life;
  bool _active = true;
  LinuxFit? _fit;

  @override
  void initState() {
    super.initState();
    _window.addListener(_focusMoved);
    _life = AppLifecycleListener(onStateChange: _lifeChanged);
    _active = _hasFocus(WidgetsBinding.instance.lifecycleState);
  }

  @override
  void dispose() {
    _life.dispose();
    _window.removeListener(_focusMoved);
    super.dispose();
  }

  /// A phone or tablet has no window behind another.
  static bool _hasFocus(AppLifecycleState? s) =>
      isTouchPrimary || s == null || s == AppLifecycleState.resumed;

  void _lifeChanged(AppLifecycleState s) {
    if (_hasFocus(s) != _active) setState(() => _active = !_active);
  }

  /// Nothing in the window has the focus: it was closed, or was behind a dialog
  /// that is gone. The files take it.
  void _focusMoved() {
    if (!_window.hasPrimaryFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_window.hasPrimaryFocus) return;
      askExplorerFiles(
        ref,
        ref.read(activePaneProvider),
        ExplorerFileAsk.focus,
      );
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Keys nothing inside has used.
  KeyEventResult _key(KeyEvent e) {
    // With the keyboard on a place, these would take the files that are selected
    // elsewhere.
    final onPlace =
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<LinuxSidebar>() !=
        null;
    final done = runCommandKey(
      e,
      () => CommandScope(context, ref),
      except: {
        if (onPlace) ...[
          AppCommands.delete,
          AppCommands.deleteForGood,
          AppCommands.cut,
          AppCommands.rename,
          AppCommands.selectAll,
          AppCommands.invertSelection,
        ],
      },
    );
    return done == KeyEventResult.handled ? done : _search(e);
  }

  static final _letter = RegExp(r'^[\p{L}\p{N}]', unicode: true);

  /// A letter or a digit on anything but a field begins a search with it.
  /// Escape ends one, and else closes the list of transfers, which leaves the
  /// keyboard with the files when it opens by itself.
  KeyEventResult _search(KeyEvent e) {
    if (e is! KeyDownEvent || textEditingHasFocus()) {
      return KeyEventResult.ignored;
    }
    final pane = ref.read(activePaneProvider);
    final state = ref.read(paneProvider(pane));
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      if (state.remote == null || !linuxIsSearching(state)) {
        if (KitFloats.instance.isEmpty) return KeyEventResult.ignored;
        KitFloats.instance.closeLast();
        return KeyEventResult.handled;
      }
      endLinuxSearch(ref, pane);
      return KeyEventResult.handled;
    }
    if (state.remote == null) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    // Both together are how some keyboards write a letter.
    final command =
        keys.isMetaPressed || keys.isControlPressed != keys.isAltPressed;
    final letters = e.character;
    if (command || letters == null || !_letter.hasMatch(letters)) {
      return KeyEventResult.ignored;
    }
    typeLinuxSearch(ref, pane, letters);
    return KeyEventResult.handled;
  }

  /// Wherever one goes, the keyboard is on the files there.
  void _went() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // With a dialog open it stays in that.
      if (!mounted || !_window.hasFocus) return;
      // There are none yet, and the engine may be asking for its password.
      if (ref.read(engineControllerProvider).phase != EnginePhase.ready) return;
      final pane = ref.read(activePaneProvider);
      if (ref.read(paneProvider(pane)).activeIsConsole) return;
      linuxFocusFiles(ref, pane);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _pointerDown(PointerDownEvent e) {
    final command = switch (e.buttons) {
      kBackMouseButton => AppCommands.back,
      kForwardMouseButton => AppCommands.forward,
      _ => null,
    };
    ref.read(linuxLastPressProvider).note(ref, e);
    command?.call(CommandScope(context, ref));
  }

  /// Tells the commands whether two panes fit, and what comes over the files.
  void _arrange(LinuxFit fit) {
    final floating = {
      if (fit.form != LinuxForm.wide) ...[
        SidePane.navigation,
        SidePane.details,
      ],
    };
    final now = ref.read(sidePanesProvider);
    if (now.splits == fit.splits && setEquals(now.floating, floating)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _fit != fit) return;
      ref
          .read(sidePanesProvider.notifier)
          .arrange(floating: floating, splits: fit.splits);
    });
  }

  /// Over the files there is no room for the details: the properties say the
  /// same.
  void _opened(SidePane? pane) {
    if (pane != SidePane.details || _fit?.form == LinuxForm.wide) return;
    scheduleMicrotask(() {
      if (!mounted) return;
      ref.read(sidePanesProvider.notifier).close();
      showLinuxProperties(CommandScope(context, ref));
    });
  }

  @override
  Widget build(BuildContext context) {
    final fit = _fit = LinuxFit.of(
      MediaQuery.sizeOf(context),
      ref.watch(deviceFormProvider),
      was: _fit,
    );
    ref
      ..listen(
        sidePanesProvider.select((p) => p.open),
        (_, now) => _opened(now),
      )
      ..listen(
        paneProvider(
          ref.watch(activePaneProvider),
        ).select((s) => (s.remote, s.openFolder)),
        (_, _) => _went(),
      )
      ..listen(
        windowTabsProvider.select((w) => w.tabs.elementAtOrNull(w.current)?.id),
        (_, _) => _went(),
      );
    _arrange(fit);
    return LinuxScope(
      windowActive: _active,
      input: fit.input,
      narrow: fit.isNarrow,
      sheets: fit.sheets,
      child: KitBack(
        child: FocusScope(
          node: _window,
          autofocus: true,
          onKeyEvent: (_, e) => _key(e),
          child: Listener(
            onPointerDown: _pointerDown,
            child: switch (fit.form) {
              LinuxForm.wide => LinuxWideShell(fit: fit),
              LinuxForm.narrow => LinuxNarrowShell(fit: fit),
              // Not reached: `LinuxTvOr` has taken its place.
              LinuxForm.tv => const PlainShell(),
            },
          ),
        ),
      ),
    );
  }
}

/// The full window: the side bar over its whole height, and beside it the
/// header, the tabs and the files.
class LinuxWideShell extends ConsumerWidget {
  const LinuxWideShell({super.key, required this.fit});
  final LinuxFit fit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = LinuxStyle.of(context);
    final pane = ref.watch(activePaneProvider);
    final sidebar = ref.watch(sidebarVisibleProvider);
    // With a finger there is no click beside the files to end a selection.
    final picking =
        fit.input == LinuxInput.touch && watchLinuxPicking(ref, pane);
    return Material(
      color: s.color.content,
      textStyle: DefaultTextStyle.of(context).style.merge(s.body),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (sidebar) ...[
            LinuxRegion(
              child: LinuxSidebar(
                width: fit.sidebar(
                  ref.watch(sidebarWidthProvider),
                  names: linuxNamesWidth(context, ref),
                ),
              ),
            ),
            VerticalDivider(width: 1, color: s.color.edge),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LinuxRegion(
                  child: picking
                      ? LinuxPickedHeader(pane: pane, jobs: !sidebar)
                      : const LinuxHeader(),
                ),
                const LinuxTabs(),
                Expanded(child: LinuxContent(splits: fit.splits)),
                // With a finger there is no other way to a menu for several.
                if (picking) LinuxRegion(child: LinuxPickedBar(pane: pane)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
