import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/explorer_view.dart' show ExplorerFileAsk, askExplorerFiles;
import '../../state/shell_layout.dart';
import '../commands/app_commands.dart';
import '../inspector_panel.dart';
import '../layout_kit/back.dart';
import '../layouts/plain_shell.dart';
import '../touch.dart' show isTouchPrimary;
import 'mac_content.dart';
import 'mac_keys.dart';
import 'mac_panels.dart';
import 'mac_path_bar.dart';
import 'mac_preview.dart';
import 'mac_region.dart';
import 'mac_sidebar.dart';
import 'mac_status_bar.dart';
import 'mac_style.dart';
import 'mac_tabs.dart';
import 'mac_toolbar.dart';

/// The macOS Style layout. Its place in the app is in `mac_spec.dart`.
///
/// It holds what every form shares: the keyboard, the extra mouse buttons, the
/// system's Back, and whether the window has the focus.
class MacShell extends ConsumerStatefulWidget {
  const MacShell({super.key});

  /// A narrower window has no form yet and is arranged as Airclone.
  static const double narrowest = 700;

  @override
  ConsumerState<MacShell> createState() => _MacShellState();
}

class _MacShellState extends ConsumerState<MacShell> {
  late final FocusScopeNode _window = ref.read(macWindowFocusProvider);
  late final AppLifecycleListener _life;
  bool _active = true;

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
            ?.findAncestorWidgetOfExactType<MacSidebar>() !=
        null;
    return runCommandKey(
      e,
      () => CommandScope(context, ref),
      except: {
        if (onPlace) ...[
          AppCommands.delete,
          AppCommands.cut,
          AppCommands.rename,
          AppCommands.duplicate,
          AppCommands.selectAll,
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

  @override
  Widget build(BuildContext context) {
    watchMacKeys(ref);
    if (MediaQuery.sizeOf(context).width < MacShell.narrowest) {
      return const PlainShell();
    }
    return MacScope(
      windowActive: _active,
      child: KitBack(
        child: FocusScope(
          node: _window,
          autofocus: true,
          onKeyEvent: (_, e) => _key(e),
          child: Listener(
            onPointerDown: _pointerDown,
            child: const MacPanels(child: MacWideShell()),
          ),
        ),
      ),
    );
  }
}

/// The full window: the side bar over its whole height, and beside it the
/// toolbar, the tabs, the files and the two bars.
class MacWideShell extends ConsumerWidget {
  const MacWideShell({super.key});

  /// What the side bar leaves for everything else.
  static const double _rest = 480;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final window = MediaQuery.sizeOf(context).width;
    return Material(
      color: s.content,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ref.watch(sidebarVisibleProvider)) ...[
            MacRegion(child: MacSidebar(most: window - _rest)),
            VerticalDivider(width: 1, color: s.line),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const MacToolbar(),
                const MacTabs(),
                const Expanded(child: _Middle()),
                if (ref.watch(pathBarVisibleProvider))
                  const MacRegion(child: MacPathBar()),
                if (ref.watch(statusBarVisibleProvider)) const MacStatusBar(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The files, with the details or the preview beside them.
class _Middle extends ConsumerWidget {
  const _Middle();

  /// A narrow window takes from the pane beside the files first.
  static const double _leastFiles = 340;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pane = ref.watch(activePaneProvider);
    final columns = ref.watch(
      paneProvider(pane).select((s) => s.viewMode == ViewMode.columns),
    );
    final ready = ref.watch(engineControllerProvider.select((e) => e.isReady));
    final details = ready && ref.watch(inspectorVisibleProvider);
    // The columns have it as their last one.
    final preview =
        ready && !details && !columns && ref.watch(previewPaneVisibleProvider);
    return LayoutBuilder(
      builder: (context, box) => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Expanded(child: MacContent()),
          if (details || preview) ...[
            VerticalDivider(width: 1, color: MacStyle.of(context).line),
            SizedBox(
              width: min(
                details ? ref.watch(detailsWidthProvider) : MacSizes.preview,
                max(box.maxWidth - _leastFiles, 150),
              ),
              child: MacRegion(
                child: details
                    ? const InspectorPanel()
                    : MacPreview(pane: pane),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
