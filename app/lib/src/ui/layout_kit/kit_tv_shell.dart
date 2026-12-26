import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/advanced_mode.dart';
import '../../state/browser_controller.dart';
import '../../state/shell_layout.dart';
import '../commands/side_panes.dart';
import '../engine_gate.dart';
import '../layouts/layout_session.dart';
import 'back.dart';
import 'places.dart';
import 'transfers.dart';
import 'transfers_open.dart';
import '../settings_screen.dart';
import '../theme/tokens.dart';
import '../touch.dart' show textEditingHasFocus;
import '../tv.dart' show tvOverscan;
import 'kit_tv_look.dart';
import 'kit_tv_files.dart';
import 'kit_tv_home.dart';
import 'kit_tv_menus.dart';
import 'kit_tv_parts.dart';
import 'kit_tv_rail.dart';
import 'kit_tv_transfers.dart';

/// The television form: the rail, and beside it one page. All of it works with
/// the arrows, OK and Back of a remote control.
///
/// Each has a focus scope of its own. Within one, the arrows go to what is next
/// on the screen; only Left at the left edge of the page and Right on the rail
/// go across, so Down at the end of a folder cannot end up on the rail.
class KitTvShell extends ConsumerStatefulWidget {
  const KitTvShell({
    super.key,
    required this.style,
    required this.ready,
    required this.content,
  });

  final KitTvStyle style;

  /// The window is arranged for this layout. What is open belongs to the one
  /// before it until then.
  final bool ready;

  /// What waits for the engine, and the console.
  final Widget content;

  @override
  ConsumerState<KitTvShell> createState() => _KitTvShellState();
}

class _KitTvShellState extends ConsumerState<KitTvShell> {
  final _rail = GlobalKey<KitTvRailState>();
  final _railScope = FocusScopeNode(debugLabel: 'tv rail');
  final _page = FocusScopeNode(debugLabel: 'tv page');
  final _details = FocusScopeNode(debugLabel: 'tv details');
  bool _settings = false;
  bool _fresh = true;
  bool _floats = false;

  @override
  void dispose() {
    if (_floats) KitFloats.instance.remove(_toFiles);
    _railScope.dispose();
    _page.dispose();
    _details.dispose();
    super.dispose();
  }

  /// Settings and Transfers are over the files as far as Back is concerned.
  void _float(bool on) {
    if (!mounted || on == _floats) return;
    _floats = on;
    final floats = KitFloats.instance;
    on ? floats.add(_toFiles) : floats.remove(_toFiles);
  }

  void _toFiles() => _show(KitTvPage.files);

  void _show(KitTvPage page) {
    if (page == KitTvPage.transfers) closeTransfersList(ref);
    ref.read(sidePanesProvider.notifier).close();
    ref.read(jobsDockExpandedProvider.notifier).state =
        page == KitTvPage.transfers;
    setState(() => _settings = page == KitTvPage.settings);
    _page.requestFocus();
  }

  void _open(KitPlace? place) {
    _show(KitTvPage.files);
    openPlace(ref, place);
  }

  void _menu(BuildContext context) =>
      showKitTvFolderMenu(context, ref, title: widget.style.words.thisFolder);

  KeyEventResult _pageKey(
    BuildContext context,
    KeyEvent e, {
    required bool files,
  }) {
    if (e is KeyUpEvent || textEditingHasFocus()) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
      if (!_hasBeside(_page, slack: files ? 0 : 48)) {
        // Not while it is held: that closed a menu, or came along a row.
        if (e is KeyDownEvent) _rail.currentState?.focusCurrent();
        return KeyEventResult.handled;
      }
    }
    if (!files && kitTvLine(_page, e.logicalKey)) {
      return KeyEventResult.handled;
    }
    if (e is KeyDownEvent &&
        files &&
        e.logicalKey == LogicalKeyboardKey.contextMenu) {
      _menu(context);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Whether something in [scope] is left of what has the focus, at the same
  /// height give or take [slack]. Without the last part Left would wander diagonally through a page
  /// such as Settings instead of leading out of it.
  static bool _hasBeside(FocusScopeNode scope, {double slack = 0}) {
    final at = FocusManager.instance.primaryFocus;
    if (at == null || at is FocusScopeNode) return false;
    final here = at.rect;
    return scope.traversalDescendants.any(
      (n) =>
          n != at &&
          n.rect.center.dx < here.left &&
          n.rect.top < here.bottom + slack &&
          n.rect.bottom > here.top - slack,
    );
  }

  KeyEventResult _railKey(KeyEvent e) {
    if (e is KeyUpEvent || e.logicalKey != LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.ignored;
    }
    _page.requestFocus();
    return KeyEventResult.handled;
  }

  KeyEventResult _detailsKey(KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowLeft when !_hasBeside(_details):
        ref.read(sidePanesProvider.notifier).close();
      case LogicalKeyboardKey.arrowDown || LogicalKeyboardKey.arrowUp:
        final down = e.logicalKey == LogicalKeyboardKey.arrowDown;
        final moved =
            FocusManager.instance.primaryFocus?.focusInDirection(
              down ? TraversalDirection.down : TraversalDirection.up,
            ) ??
            false;
        // The facts under the buttons take no focus.
        if (!moved) kitTvScroll(down: down);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    // It is read from disk when first asked for, too late for the menu that asks.
    ref.watch(advancedModeProvider);
    ref.listen(jobsDockExpandedProvider, (_, shown) {
      // A command opened it.
      if (shown && _settings) setState(() => _settings = false);
    });
    ref.listen(transfersListProvider, (_, shown) {
      if (shown == TransfersShown.asked) _show(KitTvPage.transfers);
    });
    ref.listen(sidePanesProvider.select((p) => p.open), (was, now) {
      if (now == SidePane.navigation) {
        // It is there all the time, so asking for it goes to it.
        scheduleMicrotask(() {
          if (!mounted) return;
          ref.read(sidePanesProvider.notifier).close();
          _rail.currentState?.focusCurrent();
        });
      } else if (now == SidePane.details) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _details.requestFocus();
        });
      } else if (was == SidePane.details && _details.hasFocus) {
        _page.requestFocus();
      }
    });
    final page = _settings
        ? KitTvPage.settings
        : ref.watch(jobsDockExpandedProvider)
        ? KitTvPage.transfers
        : KitTvPage.files;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _float(page != KitTvPage.files),
    );
    final details =
        ref.watch(sidePanesProvider.select((p) => p.open)) == SidePane.details;

    return KitTvTheme(
      style: widget.style,
      child: KitTvFresh(
        fresh: () => _fresh,
        child: Builder(
          builder: (context) => _form(context, page, details: details),
        ),
      ),
    );
  }

  double? _height;

  /// The word about a transfer takes room from the page. What has the focus is
  /// not to end up under it, where OK would act on something nobody sees.
  bool _lower(ScrollMetrics m) {
    if (m.axis != Axis.vertical) return false;
    final less = _height != null && m.viewportDimension < _height!;
    _height = m.viewportDimension;
    if (less) {
      WidgetsBinding.instance
        ..addPostFrameCallback((_) {
          final context = _page.focusedChild?.context;
          if (mounted && context != null && context.mounted) {
            kitTvReveal(context);
          }
        })
        ..scheduleFrame();
    }
    return false;
  }

  Widget _form(BuildContext context, KitTvPage page, {required bool details}) {
    final s = KitTvLook.of(context);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: s.rail,
                // Room for the ring on the right.
                width: tvOverscan.left + s.railWidth + Space.x3,
                padding: EdgeInsets.fromLTRB(
                  tvOverscan.left,
                  tvOverscan.top,
                  Space.x3,
                  tvOverscan.bottom,
                ),
                child: FocusScope(
                  node: _railScope,
                  onKeyEvent: (_, e) {
                    _fresh = false;
                    return _railKey(e);
                  },
                  child: KitTvRail(
                    key: _rail,
                    page: page,
                    onPlace: _open,
                    onPage: _show,
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    Space.x4,
                    tvOverscan.top,
                    tvOverscan.right,
                    tvOverscan.bottom,
                  ),
                  child: FocusScope(
                    node: _page,
                    onKeyEvent: (_, e) {
                      _fresh = false;
                      return _pageKey(
                        context,
                        e,
                        files: page == KitTvPage.files,
                      );
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child:
                              NotificationListener<ScrollMetricsNotification>(
                                onNotification: (n) => _lower(n.metrics),
                                child: switch (page) {
                                  KitTvPage.files => _files(),
                                  KitTvPage.transfers => const KitTvTransfers(),
                                  KitTvPage.settings => const _Settings(),
                                },
                              ),
                        ),
                        if (page != KitTvPage.transfers)
                          const KitTvTransferLine(),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (details) ...[
            const ColoredBox(color: Colors.black45),
            Align(
              alignment: Alignment.centerRight,
              child: FocusScope(
                node: _details,
                onKeyEvent: (_, e) => _detailsKey(e),
                child: const _Details(),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _files() {
    final pane = ref.watch(activePaneProvider);
    final (home, console) = ref.watch(
      paneProvider(pane).select((s) => (s.remote == null, s.activeIsConsole)),
    );
    if ((!widget.ready && ref.watch(waitForLayoutContentProvider)) || console) {
      return widget.content;
    }
    return EngineGateBeside(
      frame: (context, card) =>
          KitTvLarger(by: KitTvLook.of(context).otherText, child: card),
      files: home
          ? KitTvHome(key: ValueKey(('home', pane)), pane: pane)
          : KitTvFiles(key: ValueKey(('files', pane)), pane: pane),
    );
  }
}

/// The app's settings, a little larger.
class _Settings extends StatelessWidget {
  const _Settings();

  @override
  Widget build(BuildContext context) => KitTvKeeper(
    child: KitTvLarger(
      by: KitTvLook.of(context).otherText,
      child: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Space.x3, 0, Space.x3, Space.x5),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: const SettingsContent(embedded: true),
          ),
        ),
      ),
    ),
  );
}

/// The details of what was asked about, over the files.
class _Details extends StatelessWidget {
  const _Details();

  @override
  Widget build(BuildContext context) => KitTvKeeper(
    onCheck: (_) {
      final scope = FocusScope.of(context, createDependency: false);
      if (scope.hasPrimaryFocus) scope.nextFocus();
    },
    child: Material(
      color: KitTvLook.of(context).page,
      child: Padding(
        padding: EdgeInsets.only(
          top: tvOverscan.top,
          right: tvOverscan.right,
          bottom: tvOverscan.bottom,
        ),
        child: KitTvTheme.of(context).details(context),
      ),
    ),
  );
}
