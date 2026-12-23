import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/android_native.dart';
import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/host_platform.dart';
import '../../state/pane_layout.dart';
import '../../state/shell_layout.dart';
import '../commands/side_panes.dart';
import '../engine_gate.dart';
import '../layout_kit/transfers.dart';
import '../layout_kit/transfers_open.dart';
import '../layout_kit/transfers_strip.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import 'explorer_compact_bars.dart';
import 'explorer_compact_home.dart';
import 'explorer_compact_sheet.dart';
import 'explorer_compact_transfers.dart';
import 'explorer_details_pane.dart';
import 'explorer_form.dart';
import 'explorer_messages.dart';
import 'explorer_nav_pane.dart';
import 'explorer_pane_caption.dart';
import 'explorer_session.dart';
import 'explorer_style.dart';

/// Phones and very narrow windows: a row with the folder on top, the commands
/// at the bottom, and every menu a sheet. A window that is low as well has one
/// row for both, when it is wide enough.
class ExplorerCompactShell extends ConsumerStatefulWidget {
  const ExplorerCompactShell({super.key, required this.content});

  /// The files, or This PC.
  final Widget content;

  @override
  ConsumerState<ExplorerCompactShell> createState() =>
      _ExplorerCompactShellState();
}

class _ExplorerCompactShellState extends ConsumerState<ExplorerCompactShell>
    with WidgetsBindingObserver {
  final _bar = GlobalKey(debugLabel: 'Explorer bottom bar');
  late final _covered = ref.read(explorerBottomBarProvider.notifier);

  /// The on-screen keyboard is up. Asked of the window: what is above this has
  /// taken it out of [MediaQuery]. And listened for, because the last few
  /// pixels of a keyboard going away are those of the gesture bar, so they
  /// change nothing that would build this again.
  bool _typing = false;
  bool get _keyboard => View.of(context).viewInsets.bottom > 0;

  @override
  void initState() {
    super.initState();
    forgetTransfersList(ref);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _typing = _keyboard;
  }

  @override
  void didChangeMetrics() {
    if (_keyboard != _typing) setState(() => _typing = _keyboard);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Not while widgets are being taken down.
    final covered = _covered;
    scheduleMicrotask(() {
      if (covered.mounted) covered.state = 0;
    });
    super.dispose();
  }

  /// Messages keep clear of the bar.
  void _measure() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final height = _bar.currentContext?.size?.height ?? 0;
    if (_covered.state != height) _covered.state = height;
  });

  /// The whole list is a sheet. It counts as open for as long as that is.
  Future<void> _transfers() async {
    final list = ref.read(transfersListProvider.notifier);
    await showExplorerCompactTransfers(context);
    list.close();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(transfersListProvider, (was, now) {
      if (now == TransfersShown.asked && was != now) unawaited(_transfers());
    });
    final fit = ExplorerFormScope.of(context);
    final oneRow = ExplorerCompactTopBar.takesAll(context);
    final pane = ref.watch(activePaneProvider);
    final running =
        ref.watch(engineControllerProvider.select((e) => e.isReady)) &&
        ref.watch(explorerSessionProvider);
    final home = ref.watch(
      paneProvider(pane).select((s) => s.remote == null && !s.activeIsConsole),
    );
    // The transfers are a sheet here. A dock that was open under the files in a
    // larger window is put away before they are shown: it does not fit.
    final dock = ref.watch(jobsDockExpandedProvider);
    if (dock) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          ref.read(jobsDockExpandedProvider.notifier).state = false;
        }
      });
    }
    final Widget main = running && dock
        ? const SizedBox.expand()
        : running && home && fit.touch
        ? Column(
            children: [
              if (!ref.watch(singlePaneProvider))
                Row(
                  children: [
                    for (final side in const [0, 1])
                      Expanded(
                        child: ExplorerPaneCaption(
                          pane: side,
                          onTap: () =>
                              ref.read(activePaneProvider.notifier).state =
                                  side,
                        ),
                      ),
                  ],
                ),
              Expanded(
                child: ExplorerCompactText(
                  child: ExplorerCompactHome(pane: pane),
                ),
              ),
            ],
          )
        : widget.content;
    final needsAccess =
        home &&
        HostPlatform.isAndroid &&
        ref.watch(allFilesAccessProvider).valueOrNull == false;
    _measure();
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        _measure();
        return false;
      },
      child: Column(
        children: [
          ExplorerCompactTopBar(
            key: ValueKey(pane),
            pane: pane,
            commands: oneRow,
          ),
          Expanded(
            child: _SidePanes(
              child: Column(
                children: [
                  if (needsAccess)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: Space.x3),
                      child: StorageAccessBanner(),
                    ),
                  Expanded(child: main),
                ],
              ),
            ),
          ),
          SizeChangedLayoutNotifier(
            child: Column(
              key: _bar,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!_typing)
                  KitTransfersStrip(
                    closeIcon: const Icon(
                      FluentIcons.dismiss_20_regular,
                      size: 16,
                    ),
                    color: ExplorerStyle.of(context).flyout,
                    touch: fit.touch,
                  ),
                // What the keyboard leaves goes to the files.
                if (!oneRow && !_typing) ExplorerCompactBottomBar(pane: pane),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// [child] with the navigation pane as a drawer over it, or the details as a
/// sheet, when [sidePanesProvider] has one open.
class _SidePanes extends ConsumerWidget {
  const _SidePanes({required this.child});
  final Widget child;

  /// What the drawer leaves in sight of the files, to press on.
  static const double _beside = 56;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(sidePanesProvider.select((s) => s.open));
    final panes = ref.read(sidePanesProvider.notifier);
    final s = ExplorerStyle.of(context);
    final short = ExplorerFormScope.of(context).short;

    /// Slides in from [from], and is gone once it is out again.
    Widget sliding(Offset from, Widget? pane) => AnimatedSwitcher(
      duration: motionDuration(context, const Duration(milliseconds: 200)),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, at) => SlideTransition(
        position: Tween(begin: from, end: Offset.zero).animate(at),
        child: child,
      ),
      layoutBuilder: (now, before) =>
          Stack(fit: StackFit.expand, children: [...before, ?now]),
      child: pane ?? const SizedBox.shrink(),
    );

    return LayoutBuilder(
      builder: (context, box) {
        final nav = (box.maxWidth - _beside).clamp(0.0, 320.0);
        final details = box.maxWidth.clamp(0.0, 640.0);
        return Stack(
          fit: StackFit.expand,
          children: [
            child,
            if (open != null)
              Semantics(
                button: true,
                label: 'Close',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: panes.close,
                  child: const ColoredBox(color: Color(0x52000000)),
                ),
              ),
            ClipRect(
              child: sliding(
                const Offset(-1, 0),
                open != SidePane.navigation
                    ? null
                    : Align(
                        alignment: Alignment.centerLeft,
                        child: _Pane(
                          color: s.nav,
                          onClose: panes.close,
                          child: ExplorerNavPane(
                            fixedWidth: nav,
                            onMenu: (place, _) => showExplorerCompactPlaceMenu(
                              context,
                              ref,
                              place,
                            ),
                            onOpened: panes.close,
                          ),
                        ),
                      ),
              ),
            ),
            ClipRect(
              child: sliding(
                const Offset(0, 1),
                open != SidePane.details
                    ? null
                    : Align(
                        alignment: Alignment.bottomCenter,
                        child: _Pane(
                          color: s.content,
                          onClose: panes.close,
                          child: SizedBox(
                            width: details,
                            height: short ? box.maxHeight : box.maxHeight * .8,
                            child: Column(
                              children: [
                                _Grabber(onClose: panes.close),
                                Expanded(
                                  child: ExplorerDetailsPane(
                                    width: details,
                                    resizable: false,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Holds the keyboard while it is open, and closes on Escape.
class _Pane extends StatelessWidget {
  const _Pane({
    required this.color,
    required this.onClose,
    required this.child,
  });
  final Color color;
  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) => FocusScope(
    autofocus: true,
    onKeyEvent: (_, e) {
      if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.escape) {
        return KeyEventResult.ignored;
      }
      onClose();
      return KeyEventResult.handled;
    },
    child: Material(
      color: color,
      child: ExplorerCompactText(child: child),
    ),
  );
}

/// Pulled down, or pressed, it closes the details.
class _Grabber extends StatelessWidget {
  const _Grabber({required this.onClose});
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    // The pane has a button to close it.
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) > 0) onClose();
      },
      child: SizedBox(
        height: 24,
        width: double.infinity,
        child: Icon(
          FluentIcons.line_horizontal_1_20_regular,
          size: 20,
          color: ExplorerStyle.of(context).c.textFaint,
        ),
      ),
    ),
  );
}
