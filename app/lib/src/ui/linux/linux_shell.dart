import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/device_form.dart';
import '../../state/explorer_view.dart' show ExplorerFileAsk, askExplorerFiles;
import '../../state/shell_layout.dart';
import '../commands/app_commands.dart';
import '../commands/side_panes.dart';
import '../layout_kit/back.dart';
import '../layouts/plain_shell.dart';
import '../touch.dart' show isTouchPrimary;
import 'linux_content.dart';
import 'linux_fit.dart';
import 'linux_header.dart';
import 'linux_region.dart';
import 'linux_sidebar.dart';
import 'linux_style.dart';
import 'linux_tabs.dart';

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
    return runCommandKey(
      e,
      () => CommandScope(context, ref),
      except: {
        if (onPlace) ...[
          AppCommands.delete,
          AppCommands.cut,
          AppCommands.rename,
          AppCommands.selectAll,
          AppCommands.invertSelection,
        ],
      },
    );
  }

  void _pointerDown(PointerDownEvent e) {
    final command = switch (e.buttons) {
      kBackMouseButton => AppCommands.back,
      kForwardMouseButton => AppCommands.forward,
      _ => null,
    };
    command?.call(CommandScope(context, ref));
  }

  /// Tells the commands whether two panes fit.
  void _arrange(LinuxFit fit) {
    if (ref.read(sidePanesProvider).splits == fit.splits) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _fit != fit) return;
      ref.read(sidePanesProvider.notifier).arrange(splits: fit.splits);
    });
  }

  @override
  Widget build(BuildContext context) {
    final fit = _fit = LinuxFit.of(
      MediaQuery.sizeOf(context),
      ref.watch(deviceFormProvider),
      was: _fit,
    );
    // The narrow and the television form are not there yet. Between 700 and 706,
    // where a window that was narrow still is, this is Airclone's wide one.
    if (fit.form != LinuxForm.wide) return const PlainShell();
    _arrange(fit);
    return LinuxScope(
      windowActive: _active,
      input: fit.input,
      child: KitBack(
        child: FocusScope(
          node: _window,
          autofocus: true,
          onKeyEvent: (_, e) => _key(e),
          child: Listener(
            onPointerDown: _pointerDown,
            child: LinuxWideShell(fit: fit),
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
    return Material(
      color: s.color.content,
      textStyle: DefaultTextStyle.of(context).style.merge(s.body),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ref.watch(sidebarVisibleProvider)) ...[
            LinuxRegion(
              child: LinuxSidebar(
                width: fit.sidebar(ref.watch(sidebarWidthProvider)),
              ),
            ),
            VerticalDivider(width: 1, color: s.color.edge),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const LinuxRegion(child: LinuxHeader()),
                const LinuxTabs(),
                Expanded(child: LinuxContent(splits: fit.splits)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
