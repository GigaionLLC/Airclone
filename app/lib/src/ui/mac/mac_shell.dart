import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/explorer_view.dart' show ExplorerFileAsk, askExplorerFiles;
import '../../state/pane_layout.dart';
import '../../state/shell_layout.dart';
import '../../state/title_bar.dart';
import '../commands/app_commands.dart';
import '../commands/side_panes.dart';
import '../inspector_panel.dart';
import '../layout_kit/back.dart';
import '../layouts/plain_shell.dart';
import '../touch.dart' show isTouchPrimary;
import 'mac_content.dart';
import 'mac_drawer.dart';
import 'mac_enter_hint.dart';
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
  static const double narrowest = 600;

  /// From here on the side bar stands beside the files, and below it comes over
  /// them. A window that got narrower has to grow [_margin] past it again, so
  /// that an edge dragged around it does not flicker.
  static const double docksFrom = 960;
  static const double _margin = 24;

  @override
  ConsumerState<MacShell> createState() => _MacShellState();
}

class _MacShellState extends ConsumerState<MacShell> {
  late final FocusScopeNode _window = ref.read(macWindowFocusProvider);
  late final AppLifecycleListener _life;
  bool _active = true;
  bool? _docks;

  /// Whether a window [width] wide has the side bar beside the files.
  bool _fit(double width) {
    final docks =
        width >= MacShell.docksFrom + (_docks ?? true ? 0 : MacShell._margin);
    if (docks == _docks) return docks;
    // Providers cannot change during a build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _docks != docks) return;
      ref
          .read(sidePanesProvider.notifier)
          .arrange(floating: {if (!docks) SidePane.navigation});
    });
    return _docks = docks;
  }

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

  /// The window went somewhere: to another folder, tab or step. The files get
  /// the keyboard, which selects nothing.
  void _arrived() {
    if (ref.read(macKeepsKeyboardProvider)) return;
    // Not from a dialog, which gives it back itself.
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    macFocusFiles(ref);
  }

  /// Keys nothing inside has used.
  KeyEventResult _key(KeyEvent e) {
    // With the keyboard on a place, a tab or a part of the path, these would
    // take the files that are selected elsewhere.
    final at = FocusManager.instance.primaryFocus?.context;
    final onPlace =
        at?.findAncestorWidgetOfExactType<MacSidebar>() != null ||
        at?.findAncestorWidgetOfExactType<MacTabs>() != null ||
        at?.findAncestorWidgetOfExactType<MacPathBar>() != null;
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
    final width = MediaQuery.sizeOf(context).width;
    // Airclone's arrangement has a side bar of its own.
    final docks = _fit(width < MacShell.narrowest ? double.infinity : width);
    if (width < MacShell.narrowest) return const PlainShell();
    final pane = ref.watch(activePaneProvider);
    final ctrl = ref.read(paneProvider(pane).notifier);
    ref.listen(
      paneProvider(pane).select((_) => (ctrl.currentTab, ctrl.place.visit)),
      (_, _) => _arrived(),
    );
    // Asked for by a command that knows of no path bar.
    ref.listen(pathEditRequestProvider(pane), (_, _) {
      macGoToFolder(CommandScope(context, ref));
    });
    return MacScope(
      windowActive:
          _active && ref.watch(titleBarProvider.select((b) => b.active)),
      child: KitBack(
        child: FocusScope(
          node: _window,
          autofocus: true,
          onKeyEvent: (_, e) => _key(e),
          child: Listener(
            onPointerDown: _pointerDown,
            child: MacPanels(child: MacWideShell(docks: docks)),
          ),
        ),
      ),
    );
  }
}

/// The full window: the side bar over its whole height, and beside it the
/// toolbar, the tabs, the files and the two bars.
class MacWideShell extends ConsumerWidget {
  const MacWideShell({super.key, this.docks = true});

  /// The side bar stands beside the files, unless it is hidden. Otherwise it is
  /// a drawer.
  final bool docks;

  /// What the side bar leaves for everything else.
  static const double _rest = 480;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final window = MediaQuery.sizeOf(context).width;
    // In a split each side has its own, below its files.
    final path =
        ref.watch(singlePaneProvider) &&
        (ref.watch(pathBarVisibleProvider) ||
            ref.watch(macPathEditingProvider) != null);
    final sidebar = docks && ref.watch(sidebarVisibleProvider);
    final shell = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sidebar) ...[
          MacRegion(child: MacSidebar(most: window - _rest)),
          VerticalDivider(width: 1, color: s.line),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MacToolbar(besidesSidebar: sidebar),
              const MacTabs(),
              const MacEnterHint(),
              const Expanded(child: _Middle()),
              if (path) const MacRegion(child: MacPathBar()),
              if (ref.watch(statusBarVisibleProvider)) const MacStatusBar(),
            ],
          ),
        ),
      ],
    );
    return Material(
      color: s.content,
      child: Stack(
        fit: StackFit.expand,
        children: [
          KeyedSubtree(key: const ValueKey('window'), child: shell),
          if (!docks) const MacDrawer(),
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
