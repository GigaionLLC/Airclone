import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/device_form.dart';
import '../../state/pane_layout.dart' show singlePaneProvider;
import '../commands/app_commands.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/service_logo.dart';
import '../layout_kit/text_size.dart';
import '../layout_kit/transfers.dart';
import '../title_bar_row.dart';
import 'mac_button.dart';
import 'mac_icons.dart';
import 'mac_item.dart' show MacName, macTextWidth;
import 'mac_menu.dart';
import 'mac_menus.dart';
import 'mac_region.dart';
import 'mac_search_field.dart';
import 'mac_split_button.dart';
import 'mac_style.dart';
import 'mac_transfers.dart';

/// What the window, a tab and the path bar call the open folder of [s]: the
/// name of the remote at its top, and [home] on the start page.
String macTitle(BrowserState s, {String home = macHome}) => s.activeIsConsole
    ? 'Console'
    : macFolderName(s.remote, s.remote == null ? '' : s.openFolder, home: home);

String macFolderName(Remote? remote, String path, {String home = macHome}) =>
    remote == null
    ? home
    : path.isEmpty
    ? remote.name
    : path.split('/').last;

/// What the start page is called on a computer, as in the Finder of a Mac.
const macHome = 'Computer';

/// The same on [device]: a phone or a television is no computer. Files on it are
/// also said to be stored there.
String macHomeOn(DeviceForm device) =>
    device == DeviceForm.desktop ? macHome : device.thisOneTitle;

String macHomeName(WidgetRef ref) => macHomeOn(ref.watch(deviceFormProvider));

/// The picture for it.
Glyph macHomeGlyph(DeviceForm device) => switch (device) {
  DeviceForm.phone || DeviceForm.tablet => Glyph.phone,
  _ => Glyph.computer,
};

/// Whether it is a remote's name, which is not cut.
bool macTitleIsRemote(BrowserState s) => s.openFolder.isEmpty;

/// The room for the title, given how much [of] one title takes. It has room for
/// that of either side and for that of a side that starts, so no button moves
/// when the window is split or the other side is used.
double macTitleRoom(
  WidgetRef ref,
  int pane,
  String home,
  double Function(String title, bool remote) of,
) {
  final sides = ref.watch(singlePaneProvider) ? [pane] : const [0, 1];
  var room = of(home, true);
  for (final side in sides) {
    final (title, remote) = ref.watch(
      paneProvider(
        side,
      ).select((p) => (macTitle(p, home: home), macTitleIsRemote(p))),
    );
    room = max(room, of(title, remote));
  }
  return room;
}

/// What leaves the toolbar for the (...) menu when there is no room, in this
/// order. The transfers stay longest: people look for them where they were.
/// Back, the title, Split and the search never leave, only the word beside the
/// sign of Split does, before anything else.
enum MacToolbarPart { share, console, views, transfers }

/// What fits in [room], the search included: [round] is the width of its button,
/// which is all of it that shows when it has no room either. [before] is what
/// stands before Back, and [word] what the word of Split takes.
({Set<MacToolbarPart> parts, bool word, double search}) macToolbarFit(
  double room, {
  required double title,
  required double round,
  required bool searching,
  double before = 0,
  double word = 0,
}) {
  const gap = MacSizes.toolbarGap;
  final widths = {
    MacToolbarPart.transfers: round + 2 + gap,
    MacToolbarPart.share: MacSizes.selectedViewWidth,
    MacToolbarPart.console: MacSizes.selectedViewWidth,
    MacToolbarPart.views: MacSizes.viewsWidth + gap,
  };
  const more = MacSizes.selectedViewWidth + 2;
  final fixed =
      before +
      gap +
      MacSizes.backForwardWidth +
      MacSizes.titleGap +
      title +
      gap +
      more + // Split, which is as wide
      gap +
      more +
      gap +
      gap;
  final least = searching ? 180.0 : round;
  final parts = {...MacToolbarPart.values};
  var worded = true;
  double left() =>
      room -
      fixed -
      (worded ? word : 0) -
      parts.fold(0.0, (w, p) => w + widths[p]!);
  if (left() < least) worded = false;
  for (final p in MacToolbarPart.values) {
    if (left() >= least) break;
    parts.remove(p);
  }
  // Beyond a comfortable width it shares with the empty part, which moves the
  // window.
  final spare = left();
  final free = spare <= 200 ? spare : 200 + (spare - 200) / 2;
  return (
    parts: parts,
    word: worded,
    search: searching || free >= 130
        ? free.clamp(min(round, 110), MacSizes.searchWidth).toDouble()
        : round,
  );
}

/// The row on top, which on Windows is the title bar.
class MacToolbar extends ConsumerWidget {
  const MacToolbar({super.key, this.besidesSidebar = true});

  /// The side bar stands beside it. Without that it has a button for it.
  final bool besidesSidebar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final pane = ref.watch(activePaneProvider);
    final home = macHomeName(ref);
    final title = ref.watch(
      paneProvider(pane).select((p) => macTitle(p, home: home)),
    );
    final searches = ref.watch(paneProvider(pane).select(macSearching));
    final focus = ref.watch(paneFilterFocusProvider(pane));
    final besides = besidesSidebar && ref.watch(macSideMovesWindowProvider);
    const gap = SizedBox(width: MacSizes.toolbarGap);
    final round = s.size.capsule;
    // Some of it always stays empty, to move the window by.
    // The name of a remote gets more room than that of a folder.
    final titleWidth = macTitleRoom(
      ref,
      pane,
      home,
      (title, remote) => (macTextWidth(context, title, s.titleText) + 32).clamp(
        72.0,
        (remote ? 400 : 220) * textScaleOf(context),
      ),
    );
    void history(BuildContext context, Rect button) =>
        showMacHistory(context, ref, pane, button);
    return TitleBarRow(
      builder: (context, bar) => Container(
        height: s.size.toolbar,
        decoration: BoxDecoration(
          color: s.toolbar,
          border: Border(bottom: BorderSide(color: s.line)),
        ),
        child: LayoutBuilder(
          builder: (context, box) => ListenableBuilder(
            listenable: focus,
            builder: (context, _) {
              final fit = macToolbarFit(
                box.maxWidth - bar.buttons,
                title: titleWidth,
                round: round,
                searching: focus.hasFocus || searches,
                word: MacSplitButton.wordWidth(context),
                before: besidesSidebar
                    ? 0
                    : MacSizes.toolbarGap + MacSizes.selectedViewWidth,
              );
              final name = Align(
                alignment: AlignmentDirectional.centerStart,
                child: Semantics(
                  header: true,
                  child: MacName(title, style: s.titleText),
                ),
              );
              return Row(
                children: [
                  if (!besidesSidebar) ...[
                    gap,
                    MacCommandButton(
                      AppCommands.navPane,
                      name: (s) => macCommandLabel(AppCommands.navPane, s),
                      marks: false,
                    ),
                  ],
                  gap,
                  MacCapsule(
                    width: MacSizes.backForwardWidth,
                    children: [
                      MacCommandButton(
                        AppCommands.back,
                        glyph: Glyph.chevronLeft,
                        onMenu: history,
                      ),
                      MacCommandButton(
                        AppCommands.forward,
                        glyph: Glyph.chevronRight,
                        onMenu: history,
                      ),
                    ],
                  ),
                  const SizedBox(width: MacSizes.titleGap),
                  Expanded(
                    child: besides
                        ? MouseRegion(
                            onEnter: (_) =>
                                ref
                                        .read(
                                          macSideMovesWindowProvider.notifier,
                                        )
                                        .state =
                                    false,
                            child: SizedBox.expand(child: name),
                          )
                        : bar.drag(child: name),
                  ),
                  MacStopButton(key: ValueKey('stop-$pane'), pane: pane),
                  if (fit.parts.contains(MacToolbarPart.views)) ...[
                    gap,
                    MacCapsule(
                      width: MacSizes.viewsWidth,
                      children: [
                        MacCommandButton(AppCommands.viewIcons),
                        MacCommandButton(AppCommands.viewFolders),
                        MacCommandButton(AppCommands.viewColumns),
                        MacCommandButton(AppCommands.viewOneLarge),
                      ],
                    ),
                  ],
                  gap,
                  MacSplitButton(word: fit.word),
                  gap,
                  MacCapsule(
                    children: [
                      if (fit.parts.contains(MacToolbarPart.console))
                        MacCommandButton(AppCommands.console),
                      if (fit.parts.contains(MacToolbarPart.share))
                        MacCommandButton(AppCommands.share),
                      MacMoreButton(
                        key: macMoreKey,
                        gone: {
                          for (final p in MacToolbarPart.values)
                            if (!fit.parts.contains(p)) p,
                        },
                      ),
                    ],
                  ),
                  if (fit.parts.contains(MacToolbarPart.transfers)) gap,
                  // Also without room: its list then opens from the (...) menu.
                  MacTransfersButton(
                    key: const ValueKey('transfers'),
                    shown: fit.parts.contains(MacToolbarPart.transfers),
                  ),
                  gap,
                  SizedBox(
                    width: fit.search,
                    child: MacSearchField(
                      key: ValueKey(pane),
                      pane: pane,
                      round: fit.search <= round,
                    ),
                  ),
                  gap,
                  SizedBox(width: bar.buttons),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Where the tab in front has been, the newest on top and the one on screen
/// marked. The nearest dozen each way.
void showMacHistory(
  BuildContext context,
  WidgetRef ref,
  int pane,
  Rect button,
) {
  final ctrl = ref.read(paneProvider(pane).notifier);
  final tab = ctrl.currentTab;
  final places = ctrl.places;
  final now = ctrl.placeIndex;
  final device = ref.read(deviceFormProvider);
  showMacMenuRows(context, [
    for (var i = min(places.length - 1, now + 12); i >= max(0, now - 12); i--)
      KitMenuItem(
        label: macFolderName(
          places[i].remote,
          places[i].path,
          home: macHomeOn(device),
        ),
        art: ServiceLogo(
          places[i].remote,
          path: places[i].path,
          child: MacIcon(
            places[i].remote == null
                ? macHomeGlyph(device)
                : macFolderGlyph(places[i].remote!, places[i].path),
          ),
        ),
        mark: CommandMark.radio,
        on: i == now,
        onSelected: () {
          // Keys work while a menu is open, so the step may have moved.
          if (!identical(ctrl.currentTab, tab)) return;
          final visit = places[i].visit;
          unawaited(
            ctrl.goToPlace(ctrl.places.indexWhere((p) => p.visit == visit)),
          );
        },
      ),
  ], below: button);
}

/// Stops the listing or the search, once it has taken a moment. It takes its
/// room from the empty part, so nothing else moves.
class MacStopButton extends ConsumerStatefulWidget {
  const MacStopButton({super.key, required this.pane});
  final int pane;

  @override
  ConsumerState<MacStopButton> createState() => _MacStopButtonState();
}

class _MacStopButtonState extends ConsumerState<MacStopButton> {
  Timer? _wait;
  bool _shown = false;

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = paneProvider(widget.pane);
    final (busy, scanning, title) = ref.watch(
      provider.select(
        (s) => (
          s.isListing || s.search.status == SearchScanStatus.scanning,
          s.search.status == SearchScanStatus.scanning,
          macTitle(s),
        ),
      ),
    );
    if (!busy) {
      _wait?.cancel();
      _wait = null;
      _shown = false;
      return const SizedBox.shrink();
    }
    _wait ??= Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _shown = true);
    });
    if (!_shown) return const SizedBox.shrink();
    return MacToolbarButton(
      glyph: Glyph.close,
      label: 'Stop',
      tooltip: scanning ? 'Stop searching $title' : 'Stop loading $title',
      onPressed: () {
        final ctrl = ref.read(provider.notifier);
        ctrl.cancelSearch();
        ctrl.stop();
      },
    );
  }
}

/// For the key that opens the menu of the (...) button.
final macMoreKey = GlobalKey<MacMoreButtonState>(debugLabel: 'more button');

/// Everything else, below what had to leave the toolbar.
class MacMoreButton extends ConsumerStatefulWidget {
  const MacMoreButton({super.key, required this.gone});
  final Set<MacToolbarPart> gone;

  @override
  ConsumerState<MacMoreButton> createState() => MacMoreButtonState();
}

class MacMoreButtonState extends ConsumerState<MacMoreButton> {
  static final _views = [
    AppCommands.viewIcons,
    AppCommands.viewFolders,
    AppCommands.viewColumns,
    AppCommands.viewOneLarge,
  ];

  /// The list under the button that is not there.
  static final _transfers = AppCommand(
    id: 'mac.transfers',
    label: (s) {
      final now = s.ref.read(transferSummaryProvider).text;
      return now.isEmpty ? 'Transfers' : 'Transfers: $now';
    },
    run: (s) => s.ref.read(transfersListProvider.notifier).open(),
  );

  void open() {
    final box = context.findRenderObject()! as RenderBox;
    final gone = widget.gone;
    showMacMenuRows(
      context,
      macMenuRows(CommandScope(context, ref), [
        if (gone.contains(MacToolbarPart.views)) _views,
        if (gone.isNotEmpty)
          [
            if (gone.contains(MacToolbarPart.share)) AppCommands.share,
            if (gone.contains(MacToolbarPart.console)) AppCommands.console,
            if (gone.contains(MacToolbarPart.transfers)) _transfers,
          ],
        ...macMenuGroups(MacMenu.more),
      ]),
      below: box.localToGlobal(Offset.zero) & box.size,
    );
  }

  @override
  Widget build(BuildContext context) {
    final failed =
        widget.gone.contains(MacToolbarPart.transfers) &&
        ref.watch(
          transferSummaryProvider.select((t) => t.mood == TransferMood.failed),
        );
    return MacToolbarButton(
      glyph: failed ? Glyph.warning : Glyph.more,
      label: 'More',
      tooltip: failed ? 'More. Some transfers failed' : null,
      onPressed: open,
      onMenu: (_, _) => open(),
    );
  }
}
