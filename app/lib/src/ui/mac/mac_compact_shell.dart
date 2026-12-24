import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/pane_layout.dart';
import '../../state/recent_locations.dart';
import '../../state/shell_layout.dart';
import '../commands/app_commands.dart';
import '../commands/side_panes.dart';
import '../layout_kit/back.dart';
import '../layout_kit/bottom_bar.dart';
import '../layout_kit/transfers.dart';
import '../layout_kit/transfers_open.dart';
import '../layout_kit/transfers_strip.dart';
import '../overflow_name.dart';
import 'mac_button.dart';
import 'mac_compact_browse.dart';
import 'mac_compact_folder.dart';
import 'mac_compact_menus.dart';
import 'mac_content.dart';
import 'mac_icons.dart';
import 'mac_info.dart';
import 'mac_style.dart';
import 'mac_toolbar.dart';
import 'mac_touch_select.dart';
import 'mac_transfers.dart' show MacRing;
import 'mac_transfers_popover.dart';

/// Whether Recents is on screen instead of the files. The transfers have a state
/// of their own, which every layout shares.
class MacRecentsShown extends Notifier<bool> {
  @override
  bool build() {
    // What the user no longer wants remembered is not shown either.
    ref.listen(recentsEnabledProvider, (_, on) => on ? null : close());
    ref.onDispose(() => KitFloats.instance.remove(close));
    return false;
  }

  void open() {
    if (!state) KitFloats.instance.add(close);
    state = true;
  }

  void close() {
    if (!state) return;
    KitFloats.instance.remove(close);
    state = false;
  }
}

final macRecentsShownProvider = NotifierProvider<MacRecentsShown, bool>(
  MacRecentsShown.new,
);

/// A page stands in the place of the files, so no key may reach them.
bool macFilesCovered(WidgetRef ref) =>
    ref.read(macRecentsShownProvider) ||
    ref.read(transfersListProvider) == TransfersShown.asked;

/// Phones and very narrow windows: one page at a time, and a bar at the bottom
/// with Browse, Recents and Transfers. In Select mode the bar has what can be
/// done with the items instead.
class MacCompactShell extends ConsumerStatefulWidget {
  const MacCompactShell({super.key, required this.low});

  /// Too low for more than a row above the files: a phone on its side.
  final bool low;

  @override
  ConsumerState<MacCompactShell> createState() => _MacCompactShellState();
}

class _MacCompactShellState extends ConsumerState<MacCompactShell> {
  bool _listed = false;

  void _closeTransfers() => closeTransfersList(ref);

  @override
  void initState() {
    super.initState();
    forgetTransfersList(ref);
  }

  @override
  void dispose() {
    KitFloats.instance.remove(_closeTransfers);
    super.dispose();
  }

  /// The system's Back leaves the transfers.
  void _transfersShown(bool on) {
    if (on == _listed) return;
    _listed = on;
    if (!on) return KitFloats.instance.remove(_closeTransfers);
    ref.read(macRecentsShownProvider.notifier).close();
    KitFloats.instance.add(_closeTransfers);
  }

  /// Side panes that a larger window has beside the files, or over them.
  void _paneAsked(SidePane? pane) {
    if (pane == null) return;
    // Not while the provider is telling everyone.
    scheduleMicrotask(() {
      if (!mounted) return;
      ref.read(sidePanesProvider.notifier).close();
      final s = CommandScope(context, ref);
      switch (pane) {
        case SidePane.navigation:
          _leavePages();
          s.controller.goHome();
        case SidePane.details || SidePane.preview:
          showMacInfo(s);
      }
    });
  }

  void _leavePages() {
    ref.read(macRecentsShownProvider.notifier).close();
    if (ref.read(transfersListProvider).isOpen) _closeTransfers();
  }

  void _browse() {
    final covered = macFilesCovered(ref);
    _leavePages();
    // Back to the files as they were, and from there to the first page.
    if (covered) return;
    ref.read(paneProvider(ref.read(activePaneProvider)).notifier).goHome();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      transfersListProvider,
      (_, now) => _transfersShown(now == TransfersShown.asked),
    );
    ref.listen(
      sidePanesProvider.select((s) => s.open),
      (_, p) => _paneAsked(p),
    );
    // The transfers are a page here. A dock that was open under the files in a
    // larger window does not fit.
    if (ref.watch(jobsDockExpandedProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(jobsDockExpandedProvider.notifier).state = false;
      });
    }
    final s = MacStyle.of(context);
    final pane = ref.watch(activePaneProvider);
    final transfers = ref.watch(transfersListProvider) == TransfersShown.asked;
    final recents = ref.watch(macRecentsShownProvider);
    final running = ref.watch(
      engineControllerProvider.select((e) => e.isReady),
    );
    final home = ref.watch(
      paneProvider(pane).select((s) => s.remote == null && !s.activeIsConsole),
    );
    final picks = !transfers && !recents && watchMacPicks(ref, pane);
    final Widget page;
    if (transfers) {
      page = _TransfersPage(onClose: _closeTransfers);
    } else if (recents) {
      page = MacCompactRecents(
        onOpen: (at) {
          ref.read(macRecentsShownProvider.notifier).close();
          unawaited(
            ref
                .read(paneProvider(ref.read(activePaneProvider)).notifier)
                .goTo(at.remote, at.path),
          );
        },
      );
    } else if (home || !running) {
      page = MacContent(only: pane);
    } else {
      page = MacCompactFolder(key: ValueKey(pane), pane: pane, low: widget.low);
    }
    return Material(
      color: home || recents ? MacCompactPage.behind(context) : s.content,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!ref.watch(singlePaneProvider) && !transfers && !recents)
            const _Sides(),
          Expanded(child: page),
          KitBottomBar(
            children: [
              KitTransfersStrip(
                closeIcon: const MacIcon(Glyph.close, size: 16),
                color: s.menu,
                touch: s.size.input == MacInput.touch,
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: s.bar,
                  border: Border(top: BorderSide(color: s.barLine)),
                ),
                child: picks
                    ? MacPickActions(pane: pane, words: true)
                    : _Pages(
                        now: transfers
                            ? 2
                            : recents
                            ? 1
                            : 0,
                        onBrowse: _browse,
                        onRecents: () {
                          if (transfers) _closeTransfers();
                          ref.read(macRecentsShownProvider.notifier).open();
                        },
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The pages, always with their names.
class _Pages extends ConsumerWidget {
  const _Pages({
    required this.now,
    required this.onBrowse,
    required this.onRecents,
  });
  final int now;
  final VoidCallback onBrowse;
  final VoidCallback onRecents;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final sum = ref.watch(transferSummaryProvider);
    final color = switch (sum.mood) {
      TransferMood.failed => s.app.error,
      TransferMood.paused => s.app.warning,
      TransferMood.done => s.app.success,
      _ => null,
    };
    final busy =
        sum.mood == TransferMood.busy || sum.mood == TransferMood.paused;
    return Row(
      children: [
        Expanded(
          child: MacCompactButton(
            glyph: now == 0 ? Glyph.folderFilled : Glyph.folder,
            label: 'Browse',
            selected: now == 0,
            onPressed: (_) => onBrowse(),
          ),
        ),
        if (ref.watch(recentsEnabledProvider))
          Expanded(
            child: MacCompactButton(
              glyph: Glyph.clock,
              label: 'Recents',
              selected: now == 1,
              onPressed: (_) => onRecents(),
            ),
          ),
        Expanded(
          child: Semantics(
            // Not for every percent on the way.
            liveRegion:
                sum.mood == TransferMood.failed ||
                sum.mood == TransferMood.done,
            child: MacCompactButton(
              glyph: sum.mood == TransferMood.failed
                  ? Glyph.warning
                  : Glyph.transfers,
              label: 'Transfers',
              tooltip: sum.text.isEmpty ? null : 'Transfers: ${sum.text}',
              selected: now == 2,
              color: color,
              around: !busy
                  ? null
                  : (icon) => Stack(
                      alignment: Alignment.center,
                      children: [
                        SizedBox.square(
                          dimension: MacSizes.compactIcon,
                          child: Padding(
                            padding: const EdgeInsets.all(5),
                            child: FittedBox(child: icon),
                          ),
                        ),
                        SizedBox.square(
                          dimension: MacSizes.compactIcon,
                          child: CustomPaint(
                            painter: MacRing(
                              progress: sum.progress ?? 0,
                              color: color ?? s.accent,
                              track: s.barLine,
                            ),
                          ),
                        ),
                      ],
                    ),
              onPressed: (_) => ref.read(transfersListProvider.notifier).open(),
            ),
          ),
        ),
      ],
    );
  }
}

class _TransfersPage extends StatelessWidget {
  const _TransfersPage({required this.onClose});
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: s.size.compactBar),
          child: Row(
            children: [
              const SizedBox(width: MacSizes.compactInset),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    'Transfers',
                    style: MediaQuery.sizeOf(context).height < 480
                        ? s.titleText
                        : MacLargeTitle.styleOf(context),
                  ),
                ),
              ),
              const MacCompactMore(title: 'Transfers'),
              const SizedBox(width: 4),
            ],
          ),
        ),
        Expanded(child: MacTransfersPopover(onClose: onClose, page: true)),
      ],
    );
  }
}

/// A tab with two sides shows one at a time, and here one goes to the other.
class _Sides extends ConsumerWidget {
  const _Sides();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final active = ref.watch(activePaneProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: Row(
        children: [
          for (final pane in const [0, 1])
            Expanded(
              child: Consumer(
                builder: (context, ref, _) {
                  final name = ref.watch(
                    paneProvider(
                      pane,
                    ).select((p) => macTitle(p, home: macBrowse)),
                  );
                  return MacPressable(
                    label: '$name, side ${pane + 1} of 2',
                    selected: pane == active,
                    onPressed: () =>
                        ref.read(activePaneProvider.notifier).state = pane,
                    child: Container(
                      constraints: BoxConstraints(minHeight: s.size.capsule),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            width: 2,
                            color: pane == active ? s.accent : s.barLine,
                          ),
                        ),
                      ),
                      child: OverflowName(
                        name,
                        align: TextAlign.center,
                        style: s.text(
                          13,
                          color: pane == active ? s.accent : s.detail,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
