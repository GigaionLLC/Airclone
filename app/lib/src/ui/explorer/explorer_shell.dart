import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart'
    show PaneHistory, activePaneProvider, paneProvider;
import '../../state/device_form.dart';
import '../../state/explorer_view.dart';
import '../../state/layout_options.dart';
import '../../state/window_tabs.dart';
import '../commands/app_commands.dart';
import '../commands/primary_key.dart';
import '../commands/side_panes.dart';
import '../layout_kit/back.dart';
import 'explorer_compact_shell.dart';
import 'explorer_content.dart';
import 'explorer_form.dart';
import 'explorer_medium_shell.dart';
import 'explorer_menu_commands.dart';
import 'explorer_nav_pane.dart';
import 'explorer_regions.dart';
import 'explorer_style.dart';
import 'explorer_tv_shell.dart';
import 'explorer_wide_shell.dart';

/// The Explorer layout. It picks the form for the device, the room and the
/// input, and holds what all forms share: the main area, the keyboard, the
/// extra mouse buttons and the system's Back. Tabs, folders, selections and
/// transfers live in providers, so no form can lose them.
///
/// `ExplorerSession` turns the panes into window tabs just after the first
/// frame.
class ExplorerShell extends ConsumerStatefulWidget {
  const ExplorerShell({super.key});

  @override
  ConsumerState<ExplorerShell> createState() => _ExplorerShellState();
}

class _ExplorerShellState extends ConsumerState<ExplorerShell> {
  final _content = GlobalKey(debugLabel: 'Explorer content');

  /// A scope, so that keys still arrive after whatever had the focus is gone.
  final _window = FocusScopeNode(debugLabel: 'Explorer window');
  final _tracker = RendererBinding.instance.mouseTracker;

  /// The mice there are, by device. The tracker does not tell them from a pen
  /// that is held over the screen, which must not rearrange the window.
  final _mice = <int>{};

  /// Something was there before this and has not moved yet.
  late bool _early = _tracker.mouseIsConnected;
  DeviceForm? _device;
  ExplorerFit? _fit;

  static const _digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
    LogicalKeyboardKey.digit9,
  ];

  @override
  void initState() {
    super.initState();
    _window.addListener(_focusMoved);
    _tracker.addListener(_trackerChanged);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
    // Or the browser puts its own menu over the one of this layout.
    if (kIsWeb) unawaited(BrowserContextMenu.disableContextMenu());
  }

  @override
  void dispose() {
    if (kIsWeb) unawaited(BrowserContextMenu.enableContextMenu());
    _window.dispose();
    _tracker.removeListener(_trackerChanged);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    super.dispose();
  }

  /// Nothing in the window has the focus: it was closed, or was behind a dialog
  /// that is gone. The files take it. A television looks after its own.
  void _focusMoved() {
    if (!_window.hasPrimaryFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_window.hasPrimaryFocus) return;
      if (_fit?.form == ExplorerForm.tv) return;
      askExplorerFiles(
        ref,
        ref.read(activePaneProvider),
        ExplorerFileAsk.focus,
      );
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool get _mouse => _early || _mice.isNotEmpty;

  void _trackerChanged() {
    if (!_tracker.mouseIsConnected) _miceAre(() => _mice.clear());
  }

  void _pointer(PointerEvent e) {
    final lifted = e is PointerUpEvent || e is PointerCancelEvent;
    if (e.kind == PointerDeviceKind.touch && lifted) {
      // Android does not always tell that a mouse was taken away. One that is
      // still there says so as soon as it moves.
      _miceAre(() => _mice.clear());
    } else if (e.kind == PointerDeviceKind.stylus) {
      if (_early) _miceAre(() {});
    } else if (e.kind != PointerDeviceKind.mouse) {
      return;
    } else if (e is PointerRemovedEvent) {
      _miceAre(() => _mice.remove(e.device));
    } else if (!_mice.contains(e.device)) {
      _miceAre(() => _mice.add(e.device));
    }
  }

  /// A mouse was attached or taken away.
  void _miceAre(VoidCallback change) {
    final was = _mouse;
    _early = false;
    change();
    if (mounted && _mouse != was) setState(() {});
  }

  /// A desktop is used with a mouse, also when its screen can be touched: sizes
  /// that changed with every tap would move things away under the finger.
  bool _touch(DeviceForm device) => switch (device) {
    DeviceForm.phone || DeviceForm.tablet => !_mouse,
    DeviceForm.web =>
      (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS) &&
          !_mouse,
    DeviceForm.desktop || DeviceForm.tv => false,
  };

  ExplorerFit _fitTo(DeviceForm device, Size window) {
    final fit = ExplorerFit.of(
      device: device,
      window: window,
      touch: _touch(device),
      last: device == _device ? _fit : null,
    );
    _device = device;
    if (fit == _fit) return _fit!;
    // Providers cannot change during a build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _fit != fit) return;
      ref
          .read(sidePanesProvider.notifier)
          .arrange(
            floating: {
              if (!fit.docksNav) SidePane.navigation,
              if (fit.form != ExplorerForm.wide) SidePane.details,
            },
            splits: fit.splits,
            previews: fit.form == ExplorerForm.wide,
          );
    });
    return _fit = fit;
  }

  /// Keys nothing inside has used.
  KeyEventResult _key(KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (e.logicalKey == LogicalKeyboardKey.f6 &&
        !keys.isControlPressed &&
        !keys.isAltPressed &&
        !keys.isMetaPressed) {
      ExplorerRegion.go(_window, back: keys.isShiftPressed);
      return KeyEventResult.handled;
    }
    // One of them, and on a Mac either.
    final primary = isAppleKeys
        ? keys.isControlPressed != keys.isMetaPressed
        : keys.isControlPressed && !keys.isMetaPressed;
    if (primary && !keys.isAltPressed) {
      final win = ref.read(windowTabsProvider.notifier);
      // The system has Command and Tab.
      if (e.logicalKey == LogicalKeyboardKey.tab && keys.isControlPressed) {
        keys.isShiftPressed ? win.previous() : win.next();
        return KeyEventResult.handled;
      }
      final n = keys.isShiftPressed ? -1 : _digits.indexOf(e.logicalKey);
      if (n >= 0) {
        final tabs = ref.read(windowTabsProvider).tabs;
        // 9 is the last one, however many there are.
        final to = n == 8 ? tabs.lastOrNull : tabs.elementAtOrNull(n);
        if (to != null) win.select(to.id);
        return KeyEventResult.handled;
      }
    }
    // Wherever the keyboard is, as the button in the address row does.
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      final pane = paneProvider(ref.read(activePaneProvider));
      if (!ref.read(pane).isListing) return KeyEventResult.ignored;
      ref.read(pane.notifier).stop();
      return KeyEventResult.handled;
    }
    // With the keyboard on a folder of the navigation pane, these would take the
    // files highlighted elsewhere.
    final onPlace =
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<ExplorerNavPane>() !=
        null;
    return runCommandKey(
      e,
      () => explorerScope(context, ref),
      except: {
        if (onPlace) ...[
          AppCommands.delete,
          AppCommands.cut,
          AppCommands.rename,
          AppCommands.selectAll,
        ],
      },
    );
  }

  /// The extra buttons of a mouse, wherever the pointer is. The pane under it
  /// was made the active one before this hears of it.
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
    final fit = _fitTo(
      ref.watch(deviceFormProvider),
      MediaQuery.sizeOf(context),
    );
    final content = ExplorerContent(key: _content);
    return ExplorerFormScope(
      fit: fit,
      compact: ref.watch(layoutOptionsProvider.select((o) => o.compact)),
      child: KitBack(
        child: FocusScope(
          node: _window,
          autofocus: true,
          onKeyEvent: (_, e) => _key(e),
          child: Listener(
            onPointerDown: _pointerDown,
            child: Material(
              color: ExplorerStyle.of(context).content,
              child: switch (fit.form) {
                ExplorerForm.wide => ExplorerWideShell(content: content),
                ExplorerForm.medium => ExplorerMediumShell(content: content),
                ExplorerForm.compact => ExplorerCompactShell(content: content),
                ExplorerForm.tv => ExplorerTvShell(content: content),
              },
            ),
          ),
        ),
      ),
    );
  }
}
