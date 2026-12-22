import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/advanced_mode.dart';
import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/shell_layout.dart';
import '../commands/side_panes.dart';
import '../settings_screen.dart';
import '../theme/tokens.dart';
import '../touch.dart' show textEditingHasFocus;
import '../tv.dart' show tvOverscan;
import 'explorer_back.dart';
import 'explorer_details_pane.dart';
import 'explorer_nav_pane_place.dart';
import 'explorer_session.dart';
import 'explorer_style.dart';
import 'explorer_tv_commands.dart';
import 'explorer_tv_files.dart';
import 'explorer_tv_home.dart';
import 'explorer_tv_menu.dart';
import 'explorer_tv_parts.dart';
import 'explorer_tv_rail.dart';
import 'explorer_tv_transfers.dart';

/// Televisions, with a remote control: the rail, and beside it one page.
///
/// Each has a focus scope of its own. Within one, the arrows go to what is next
/// on the screen; only Left at the left edge of the page and Right on the rail
/// go across, so Down at the end of a folder cannot end up on the rail.
class ExplorerTvShell extends ConsumerStatefulWidget {
  const ExplorerTvShell({super.key, required this.content});

  /// The main area of the other forms. Here it is what waits for the engine,
  /// and the console. Files and This PC are drawn anew: the ones for a mouse
  /// are a single thing to the focus, with small letters and an arrow Left of
  /// their own.
  final Widget content;

  @override
  ConsumerState<ExplorerTvShell> createState() => _ExplorerTvShellState();
}

class _ExplorerTvShellState extends ConsumerState<ExplorerTvShell> {
  final _rail = GlobalKey<ExplorerTvRailState>();
  final _railScope = FocusScopeNode(debugLabel: 'tv rail');
  final _page = FocusScopeNode(debugLabel: 'tv page');
  final _details = FocusScopeNode(debugLabel: 'tv details');
  bool _settings = false;
  bool _fresh = true;
  bool _floats = false;

  @override
  void dispose() {
    if (_floats) ExplorerFloats.instance.remove(_toFiles);
    _railScope.dispose();
    _page.dispose();
    _details.dispose();
    super.dispose();
  }

  /// Settings and Transfers are over the files as far as Back is concerned.
  void _float(bool on) {
    if (!mounted || on == _floats) return;
    _floats = on;
    final floats = ExplorerFloats.instance;
    on ? floats.add(_toFiles) : floats.remove(_toFiles);
  }

  void _toFiles() => _show(ExplorerTvPage.files);

  void _show(ExplorerTvPage page) {
    ref.read(sidePanesProvider.notifier).close();
    ref.read(jobsDockExpandedProvider.notifier).state =
        page == ExplorerTvPage.transfers;
    setState(() => _settings = page == ExplorerTvPage.settings);
    _page.requestFocus();
  }

  void _open(ExplorerPlace? place) {
    _show(ExplorerTvPage.files);
    explorerOpen(ref, place);
  }

  void _menu() => showExplorerTvMenu(
    context,
    title: 'This folder',
    rows: explorerTvFolderRows(context, ref),
  );

  KeyEventResult _pageKey(KeyEvent e, {required bool files}) {
    if (e is KeyUpEvent || textEditingHasFocus()) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
      if (!_hasBeside(_page, slack: files ? 0 : 48)) {
        // Not while it is held: that closed a menu, or came along a row.
        if (e is KeyDownEvent) _rail.currentState?.focusCurrent();
        return KeyEventResult.handled;
      }
    }
    if (!files && _line(e.logicalKey)) return KeyEventResult.handled;
    if (e is KeyDownEvent &&
        files &&
        e.logicalKey == LogicalKeyboardKey.contextMenu) {
      _menu();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Up and Down on a page of settings: to the nearest line, and on it to what
  /// is nearest. By itself Flutter prefers what is straight below, however far,
  /// and so passes over a short control at the other side of the page.
  bool _line(LogicalKeyboardKey key) {
    final down = key == LogicalKeyboardKey.arrowDown;
    final at = FocusManager.instance.primaryFocus;
    if (!down && key != LogicalKeyboardKey.arrowUp || at == null) return false;
    if (at is FocusScopeNode) return false;
    final here = at.rect;
    double gap(FocusNode n) =>
        down ? n.rect.top - here.bottom : here.top - n.rect.bottom;
    double aside(FocusNode n) => (n.rect.center.dx - here.center.dx).abs();
    final ahead = [
      for (final n in _page.traversalDescendants)
        if (n != at && gap(n) > -4) n,
    ];
    if (ahead.isEmpty) {
      explorerTvScroll(down: down);
      return true;
    }
    final least = ahead.map(gap).reduce(min);
    final next = ahead
        .where((n) => gap(n) < least + 16)
        .reduce((a, b) => aside(b) < aside(a) ? b : a);
    next.requestFocus();
    if (next.context case final context?) explorerTvReveal(context);
    return true;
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
        if (!moved) explorerTvScroll(down: down);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    // It is read from disk when first asked for, too late for the menu that asks.
    ref.watch(advancedModeProvider);
    ref.listen(jobsDockExpandedProvider, (_, shown) {
      // A command opened it.
      if (shown && _settings) setState(() => _settings = false);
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
        ? ExplorerTvPage.settings
        : ref.watch(jobsDockExpandedProvider)
        ? ExplorerTvPage.transfers
        : ExplorerTvPage.files;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _float(page != ExplorerTvPage.files),
    );
    final details =
        ref.watch(sidePanesProvider.select((p) => p.open)) == SidePane.details;

    return ExplorerTvFresh(
      fresh: () => _fresh,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  color: s.strip,
                  // Room for the ring on the right.
                  width: tvOverscan.left + ExplorerTvRail.width + Space.x3,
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
                    child: ExplorerTvRail(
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
                        return _pageKey(e, files: page == ExplorerTvPage.files);
                      },
                      child: switch (page) {
                        ExplorerTvPage.files => _files(),
                        ExplorerTvPage.transfers => const ExplorerTvTransfers(),
                        ExplorerTvPage.settings => const _Settings(),
                      },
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
      ),
    );
  }

  Widget _files() {
    final pane = ref.watch(activePaneProvider);
    final (home, console) = ref.watch(
      paneProvider(pane).select((s) => (s.remote == null, s.activeIsConsole)),
    );
    final ready =
        ref.watch(engineControllerProvider.select((e) => e.isReady)) &&
        ref.watch(explorerSessionProvider);
    if (!ready || console) return widget.content;
    return home
        ? ExplorerTvHome(key: ValueKey(('home', pane)), pane: pane)
        : ExplorerTvFiles(key: ValueKey(('files', pane)), pane: pane);
  }
}

/// The app's settings, a little larger.
class _Settings extends StatelessWidget {
  const _Settings();

  @override
  Widget build(BuildContext context) => ExplorerTvKeeper(
    child: _Larger(
      by: 1.25,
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

  static const _width = 380.0;

  @override
  Widget build(BuildContext context) => ExplorerTvKeeper(
    onCheck: (_) {
      final scope = FocusScope.of(context, createDependency: false);
      if (scope.hasPrimaryFocus) scope.nextFocus();
    },
    child: Material(
      color: ExplorerStyle.of(context).content,
      child: Padding(
        padding: EdgeInsets.only(
          top: tvOverscan.top,
          right: tvOverscan.right,
          bottom: tvOverscan.bottom,
        ),
        child: const _Larger(
          by: 1.2,
          child: ExplorerDetailsPane(width: _width, resizable: false),
        ),
      ),
    ),
  );
}

/// Parts shared with the other forms, whose letters are made for a desk.
/// [by] is what the letters grow to at least, not what a larger text size of the
/// system is multiplied with.
class _Larger extends StatelessWidget {
  const _Larger({required this.by, required this.child});
  final double by;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final now = MediaQuery.textScalerOf(context).scale(ExplorerTvText.small);
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(max(now / ExplorerTvText.small, by)),
      ),
      child: child,
    );
  }
}
