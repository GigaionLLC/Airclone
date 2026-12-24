import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_layout.dart';
import '../../state/browser_controller.dart';
import '../../state/device_form.dart';
import '../../state/engine_controller.dart';
import '../../state/explorer_view.dart' show ExplorerFileAsk, askExplorerFiles;
import '../../state/pane_layout.dart';
import '../../state/shell_layout.dart';
import '../../state/title_bar.dart';
import '../commands/app_commands.dart';
import '../commands/side_panes.dart';
import '../inspector_panel.dart';
import '../layout_kit/back.dart';
import '../layout_kit/fit.dart';
import '../layout_kit/sides.dart';
import '../layouts/layout_session.dart';
import '../touch.dart' show isTouchPrimary;
import 'mac_compact_shell.dart';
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
import 'mac_touch_form.dart';
import 'mac_touch_select.dart';
import 'mac_touch_shell.dart';

/// The macOS Style layout. Its place in the app is in `mac_spec.dart`.
///
/// It holds what every form shares: the keyboard, the extra mouse buttons, the
/// system's Back, and whether the window has the focus.
class MacShell extends ConsumerStatefulWidget {
  const MacShell({super.key});

  /// The least that fingers have columns in, or the details beside the files.
  static const double columnsFrom = 700;

  @override
  ConsumerState<MacShell> createState() => _MacShellState();
}

class _MacShellState extends ConsumerState<MacShell> with KitFitWatch {
  late final FocusScopeNode _window = ref.read(macWindowFocusProvider);
  late final AppLifecycleListener _life;
  bool _active = true;
  (bool, bool)? _turned;

  /// Whether the side bar has room beside the files. A tablet held upright has
  /// it over them, however large it is.
  static bool _docks(KitFit fit, Size window) =>
      fit.docksNav && (!fit.touch || window.width > window.height);

  /// Whether there is room for the files only, one folder at a time.
  static bool _isNarrow(KitFit fit, Size window) =>
      fit.form == KitForm.compact ||
      fit.touch && window.width < MacShell.columnsFrom;

  @override
  void fitChanged(KitFit fit) {
    ref.read(macFitProvider.notifier).state = fit;
    final docks = _docks(fit, MediaQuery.sizeOf(context));
    final small = _isNarrow(fit, MediaQuery.sizeOf(context));
    ref
        .read(sidePanesProvider.notifier)
        .arrange(
          floating: {
            if (!docks) SidePane.navigation,
            if (small) SidePane.details,
          },
          previews: !small,
        );
    if (!fit.touch) {
      for (final pane in const [0, 1]) {
        ref.read(macSelectingProvider(pane).notifier).end();
      }
    }
    _fitViews();
  }

  /// Columns need room: a narrow window shows one folder at a time.
  void _fitViews() {
    final fit = this.fit;
    if (fit == null || !ref.read(layoutSessionProvider(AppLayout.mac))) return;
    arrangeViews(ref, narrow: _isNarrow(fit, MediaQuery.sizeOf(context)));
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
    // Another page is in front of the files. Esc is a Back there.
    if (macIsCompact(ref) && macFilesCovered(ref)) {
      if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.escape) {
        return KeyEventResult.ignored;
      }
      KitFloats.instance.closeLast();
      return KeyEventResult.handled;
    }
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
          AppCommands.deleteForGood,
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
    final window = MediaQuery.sizeOf(context);
    final before = fit;
    final now = fitTo(ref.watch(deviceFormProvider), window);
    final docks = _docks(now, window);
    final compact = now.form == KitForm.compact;
    // Turned, or a little wider, with the same form.
    final turned = (docks, _isNarrow(now, window));
    if (now == before && turned != _turned) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) fitChanged(fit!);
      });
    }
    _turned = turned;
    // The views of a layout are those of the one before it until then.
    ref.listen(layoutSessionProvider(AppLayout.mac), (_, ready) {
      if (ready) _fitViews();
    });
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
      input: now.touch ? MacInput.touch : MacInput.mouse,
      compact: compact,
      child: KitBack(
        child: FocusScope(
          node: _window,
          autofocus: true,
          onKeyEvent: (_, e) => _key(e),
          child: Listener(
            onPointerDown: _pointerDown,
            child: compact
                ? MacCompactShell(low: now.short)
                : MacPanels(
                    child: now.touch
                        ? MacTouchShell(docks: docks, low: now.short)
                        : MacWideShell(docks: docks),
                  ),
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
          MacRegion(child: MacSidebar(most: window - macRest(context, ref))),
          VerticalDivider(width: 1, color: s.line),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MacToolbar(besidesSidebar: sidebar),
              const MacTabs(),
              const MacEnterHint(),
              Expanded(
                child: KitSidesRoom(
                  width: sidebar ? window - MacSizes.sidebarMinWidth - 1 : 0,
                  child: const MacMiddle(),
                ),
              ),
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

/// What the side bar leaves for everything else.
double macRest(BuildContext context, WidgetRef ref) {
  const least = 480.0;
  return ref.watch(singlePaneProvider)
      ? least
      : max(least, 1 + leastSplitWidth(context, touch: macIsTouch(ref)));
}

/// The files, with the details or the preview beside them.
class MacMiddle extends ConsumerWidget {
  const MacMiddle({super.key});

  /// A narrow window takes from the pane beside the files first.
  static const double _leastFiles = 340;
  static const double _leastBeside = 150;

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
    final beside = details || preview;
    final least = ref.watch(singlePaneProvider)
        ? _leastFiles
        : max(_leastFiles, leastSplitWidth(context, touch: macIsTouch(ref)));
    final room = KitSidesRoom.maybeOf(context) ?? 0;
    return LayoutBuilder(
      builder: (context, box) => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: KitSidesRoom(
              width: max(room, box.maxWidth) - (beside ? _leastBeside + 1 : 0),
              child: const MacContent(),
            ),
          ),
          if (beside) ...[
            VerticalDivider(width: 1, color: MacStyle.of(context).line),
            SizedBox(
              width: min(
                details ? ref.watch(detailsWidthProvider) : MacSizes.preview,
                max(box.maxWidth - least - 1, _leastBeside),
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
