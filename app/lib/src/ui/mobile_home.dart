import 'dart:math' show min;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/display_name.dart';
import '../rclone/models/remote.dart';
import '../state/advanced_mode.dart';
import '../state/android_native.dart';
import '../state/browser_controller.dart';
import '../state/engine_controller.dart';
import '../state/host_platform.dart';
import '../state/local_locations.dart';
import '../state/pane_layout.dart';
import '../state/remotes_provider.dart';
import '../state/side_bar_order.dart';
import '../state/transfers_list.dart';
import 'layout_kit/service_logo.dart';
import 'browser_pane.dart';
import 'commands/split_commands.dart';
import 'engine_gate.dart';
import 'jobs_dock.dart';
import 'layout_kit/kit_tv_parts.dart' show kitTvLine;
import 'layout_kit/cloud_tree.dart';
import 'layout_kit/places.dart';
import 'layout_kit/service_name.dart';
import 'layout_kit/text_size.dart' show textScaleOf, textWidth;
import 'layout_kit/transfers_open.dart';
import 'layout_kit/transfers_strip.dart';
import 'linux/linux_item.dart' show LinuxName;
import 'mobile_action_sheets.dart';
import 'overflow_name.dart';
import 'pane_search_box.dart';
import 'recent_activity_panel.dart';
import 'selection_actions.dart';
import 'settings_screen.dart';
import 'shell/pane_sides.dart';
import 'shell/sidebar_side.dart';
import 'tab_strip.dart';
import 'theme/tokens.dart';
import 'tv.dart';
import 'touch.dart';
import 'startup_content_trace.dart';

/// The phone shell: bottom navigation over Files · Transfers · Settings.
/// Everything runs off the same providers as the desktop shell — the Files tab
/// drives the side in use, so rotating a tablet between the two shells keeps state.
class MobileHomeScreen extends ConsumerStatefulWidget {
  const MobileHomeScreen({super.key});

  @override
  ConsumerState<MobileHomeScreen> createState() => _MobileHomeScreenState();
}

class _MobileHomeScreenState extends ConsumerState<MobileHomeScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final split = !ref.watch(singlePaneProvider);
    final active = ref.watch(activePaneProvider);
    final browsing = ref.watch(
      paneProvider(active).select((s) => s.remote != null || s.activeIsConsole),
    );
    final enginePending = ref.watch(
      engineControllerProvider.select((e) => e.phase != EnginePhase.ready),
    );
    // The + FAB — shown on the Files tab when a real folder is open in the side
    // in use (not a console), as the primary "add something here" affordance,
    // the way other mobile file apps do. Opens the create bottom sheet.
    final fabVisible =
        _tab == 0 &&
        !enginePending &&
        ref.watch(
          paneProvider(
            active,
          ).select((s) => s.remote != null && !s.activeIsConsole),
        );
    // A live multi-selection (touch): system-back clears it first, before it
    // would otherwise navigate up or leave the folder. Checked on BOTH sides of
    // a split — a selection can live on the side that is not in use, and its bar
    // is there all the same.
    final touching = _tab == 0 && isTouchPrimary;
    final marked = [
      for (final pane in const [0, 1])
        if (touching &&
            (split || pane == active) &&
            ref.watch(paneProvider(pane).select((s) => s.selected.isNotEmpty)))
          pane,
    ];
    final hasSelection = marked.isNotEmpty;
    // An engaged search box (results, text, or just the open box) is the
    // first thing Back undoes, on the pane Back acts on.
    final searching =
        _tab == 0 &&
        ref.watch(
          paneProvider(active).select(
            (s) =>
                s.search.inSubfolders || s.filter.isNotEmpty || s.search.open,
          ),
        );
    // System back: leave a folder, then leave the remote, then leave a non-Files
    // tab — only exit the app from the Files tab's locations list (never while a
    // split is up: back closes the empty side first).
    final canPop =
        _tab == 0 &&
        !hasSelection &&
        !searching &&
        ((HostPlatform.isWeb && enginePending) || (!browsing && !split));
    // False on every phone and every other platform, so everything it gates
    // below is unreachable off a television.
    final tv = androidIsTelevision;
    // Its list of transfers is a page of its own.
    ref.listen(transfersListProvider, (_, shown) {
      if (shown != TransfersShown.asked) return;
      ref.read(transfersListProvider.notifier).close();
      setState(() => _tab = 1);
    });
    final Widget tabBody = switch (_tab) {
      0 when tv => const EngineGateBeside(files: _MobileFiles()),
      0 => const _MobileFiles(),
      1 => const _MobileTransfers(),
      _ => const _MobileSettings(),
    };
    return PopScope(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (hasSelection) {
          for (final pane in marked) {
            ref.read(paneProvider(pane).notifier).clearSelection();
          }
          return;
        }
        if (searching &&
            ref.read(paneProvider(active).notifier).stepOutOfSearch()) {
          return;
        }
        if (_tab != 0) {
          setState(() => _tab = 0);
          return;
        }
        final pane = ref.read(paneProvider(active));
        final ctrl = ref.read(paneProvider(active).notifier);
        if (pane.activeIsConsole) {
          // Back on a console tab closes it (there's always a browser tab
          // beneath — the console is opened on top of one).
          ctrl.closeTab(pane.activeTab);
        } else if (pane.path.isNotEmpty) {
          ctrl.up();
        } else if (pane.remote != null) {
          ctrl.clear();
        } else if (split) {
          closeSplitSide(context, ref, active);
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: tv
              // A television runs this same shell, with different chrome: the
              // tabs move to a side rail a remote can reach in one LEFT press,
              // and the frame is inset out of the overscan region. See tv.dart.
              //
              // The focus theme, the focus ring and the dialog focus seed are
              // NOT here any more — they wrap the whole app from
              // `MaterialApp.builder` (TvShell), because a dialog is a sibling
              // route of this screen, not a descendant of it. What stays is the
              // initial seed for THIS shell, which has to survive the engine
              // gate coming down and so re-checks on every build.
              ? TvInitialFocus(
                  child: Padding(
                    padding: tvOverscan,
                    child: Row(
                      children: [
                        TvNavRail(
                          selected: _tab,
                          onSelect: (i) => setState(() => _tab = i),
                        ),
                        Expanded(child: tabBody),
                      ],
                    ),
                  ),
                )
              : tabBody,
        ),
        floatingActionButton: fabVisible
            ? FloatingActionButton(
                onPressed: () => showMobileCreateSheet(context, ref, active),
                tooltip: 'Add',
                child: const Icon(Icons.add),
              )
            : null,
        // Replaced by the side rail on a TV (see above).
        bottomNavigationBar: tv
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Below the Add button, which would stand on it.
                  if (_tab != 1)
                    KitTransfersStrip(
                      closeIcon: const Icon(Icons.close, size: 16),
                      touch: isTouchPrimary,
                    ),
                  NavigationBar(
                    selectedIndex: _tab,
                    onDestinationSelected: (i) {
                      // Tapping Files while already on it goes Home, the list of
                      // locations, from however deep you are (#47).
                      if (i == 0 && _tab == 0) {
                        final pane = ref.read(paneProvider(active));
                        if (pane.remote != null && !pane.activeIsConsole) {
                          ref.read(paneProvider(active).notifier).clear();
                        }
                      }
                      if (i == 1) closeTransfersList(ref);
                      setState(() => _tab = i);
                    },
                    destinations: const [
                      NavigationDestination(
                        icon: Icon(Icons.folder_outlined),
                        selectedIcon: Icon(Icons.folder),
                        label: 'Files',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.swap_vert),
                        label: 'Transfers',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.settings_outlined),
                        selectedIcon: Icon(Icons.settings),
                        label: 'Settings',
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

/// Files tab: the engine gate until ready, then the locations list, then the
/// browser once a location/remote is open.
class _MobileFiles extends ConsumerWidget {
  const _MobileFiles();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(engineControllerProvider);
    if (HostPlatform.isWeb && engine.phase != EnginePhase.ready) {
      return EngineGate(engine: engine);
    }
    traceStartupContent(ref);
    return PaneSides(
      bars: _barHeight,
      orientation: ref.watch(paneSplitOrientationProvider),
      side: (index) => _MobileSide(index: index),
    );
  }
}

/// How high the header of a pane is.
const double _barHeight = 52;

/// The whole of the Files tab, or one side of it.
class _MobileSide extends ConsumerWidget {
  const _MobileSide({required this.index});
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locations =
        ref.watch(singlePaneProvider) &&
        ref.watch(
          paneProvider(
            index,
          ).select((s) => s.remote == null && !s.activeIsConsole),
        );
    return locations
        ? _MobileLocations(index: index)
        : _MobilePaneColumn(index: index);
  }
}

// ── Locations ────────────────────────────────────────────────────────────────

class _MobileLocations extends ConsumerWidget {
  const _MobileLocations({required this.index});
  final int index;

  void _open(WidgetRef ref, KitPlace p) =>
      ref.read(paneProvider(index).notifier).open(p.remote, path: p.path);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final remotes = ref.watch(remotesProvider);
    // In the order of the side bar, which this stands for.
    final side = aircloneCompactSide(ref);
    final needsAccess = ref.watch(needsFileAccessProvider);
    final advanced = ref.watch(advancedModeProvider);
    final title = TextStyle(
      color: c.text,
      fontSize: 18,
      fontWeight: FontWeight.w600,
    );

    return ListView(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x4,
        vertical: Space.x2,
      ),
      children: [
        LayoutBuilder(
          builder: (context, box) => Row(
            children: [
              Icon(Icons.cloud_sync_outlined, size: 22, color: c.primary),
              const SizedBox(width: Space.x2),
              Text('Airclone', style: title),
              const Spacer(),
              // Advanced: open the rclone command console (parity with desktop).
              // Reachable here so it doesn't require opening a location first to
              // reveal the tab strip's console button. Opening it makes the pane's
              // active tab a console, which flips the Files tab to the browser.
              if (advanced)
                IconButton(
                  onPressed: () =>
                      ref.read(paneProvider(index).notifier).newConsoleTab(),
                  icon: Icon(Icons.terminal, size: 20, color: c.textMuted),
                  tooltip: 'Console',
                  visualDensity: VisualDensity.compact,
                ),
              PaneSplitButton(
                touch: true,
                // On a small phone with large text the sign is what fits.
                word:
                    box.maxWidth -
                        22 -
                        Space.x2 -
                        textWidth(context, 'Airclone', title) -
                        (advanced ? kMinInteractiveDimension : 0) >=
                    PaneSplitButton.widthOf(context, touch: true),
              ),
            ],
          ),
        ),
        if (needsAccess) const StorageAccessBanner(),
        for (final g in side.watchGroups(ref))
          ...switch ((g, side.groups[g]!)) {
            (SideBarGroup.computer, final title) => _places(
              context,
              ref,
              title,
              ref.watch(drivePlacesProvider),
            ),
            (SideBarGroup.explorer, _) => const <Widget>[],
            (SideBarGroup.pins, final title) => _places(
              context,
              ref,
              title,
              side.watchPins(ref),
            ),
            (SideBarGroup.clouds, final title) => _cloud(
              context,
              ref,
              c,
              title,
              remotes,
            ),
          },
      ],
    );
  }

  List<Widget> _places(
    BuildContext context,
    WidgetRef ref,
    String title,
    List<KitPlace> places,
  ) => [
    if (places.isNotEmpty) _header(AircloneTheme.of(context), title),
    for (final p in places) _tile(context, ref, p),
  ];

  List<Widget> _cloud(
    BuildContext context,
    WidgetRef ref,
    AircloneColors c,
    String title,
    AsyncValue<List<Remote>> remotes,
  ) => [
    _header(
      c,
      title,
      trailing: IconButton(
        icon: Icon(Icons.add, size: 22, color: c.textMuted),
        tooltip: 'Add, encrypt, or import a remote',
        onPressed: ref.watch(engineControllerProvider).isReady
            ? () => showMobileAddRemoteSheet(context)
            : null,
      ),
    ),
    ...remotes.when(
      data: (list) => [
        if (ref.watch(cloudsNoteProvider) ??
                (list.isEmpty && ref.watch(engineControllerProvider).isReady
                    ? 'No cloud remotes yet — tap + to connect one.'
                    : null)
            case final note?)
          Padding(
            padding: const EdgeInsets.all(Space.x3),
            child: Text(
              note,
              style: TextStyle(color: c.textFaint, fontSize: 13),
            ),
          ),
        for (final row
            in ref.watch(cloudRowsProvider).valueOrNull ?? const <CloudRow>[])
          Padding(
            key: ValueKey(row.key),
            padding: EdgeInsets.only(left: Space.x4 * min(row.depth, 6)),
            child: switch (row.place) {
              final place? => _tile(context, ref, place),
              null => _folder(context, ref, row),
            },
          ),
      ],
      loading: () => const [
        Padding(
          padding: EdgeInsets.all(Space.x4),
          child: Center(
            child: SizedBox(
              height: 18,
              width: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
      ],
      error: (e, _) => [
        Padding(
          padding: const EdgeInsets.all(Space.x4),
          child: Text('$e', style: TextStyle(color: c.error, fontSize: 12)),
        ),
      ],
    ),
  ];

  Widget _header(AircloneColors c, String label, {Widget? trailing}) => Padding(
    padding: const EdgeInsets.only(top: Space.x4, bottom: Space.x1),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: c.textMuted,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );

  Widget _folder(BuildContext context, WidgetRef ref, CloudRow row) {
    final c = AircloneTheme.of(context);
    return Semantics(
      expanded: row.empty ? null : row.open,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: Space.x2),
        visualDensity: VisualDensity.compact,
        leading: Icon(
          row.open && !row.empty
              ? Icons.folder_open_outlined
              : Icons.folder_outlined,
          color: c.textMuted,
        ),
        title: OverflowName(
          row.name,
          style: TextStyle(color: c.text, fontWeight: FontWeight.w500),
        ),
        subtitle: Text(
          row.says,
          style: TextStyle(color: c.textFaint, fontSize: 12),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!row.empty)
              Icon(
                row.open ? Icons.expand_less : Icons.expand_more,
                size: 20,
                color: c.textFaint,
              ),
            IconButton(
              icon: Icon(Icons.more_vert, size: 20, color: c.textFaint),
              tooltip: 'Folder actions',
              onPressed: () => showMobileFolderSheet(context, ref, row.folder),
            ),
          ],
        ),
        onTap: () => foldCloudRow(ref, row),
      ),
    );
  }

  Widget _tile(BuildContext context, WidgetRef ref, KitPlace p) {
    final c = AircloneTheme.of(context);
    final cloud = p.kind == KitPlaceKind.remote;
    final from = cloud ? serviceName(p.remote.type) : p.remote.name;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.x2),
      visualDensity: VisualDensity.compact,
      leading: ServiceLogo(
        p.remote,
        path: p.path,
        child: Icon(switch (p.localKind) {
          final kind? => _kindIcon(kind),
          null when cloud => Icons.cloud_outlined,
          null => Icons.push_pin_outlined,
        }, color: c.primary),
      ),
      title: OverflowName(
        p.label,
        style: TextStyle(color: c.text, fontWeight: FontWeight.w500),
      ),
      subtitle: p.remote.isLocal
          ? null
          : OverflowName(
              from,
              style: TextStyle(color: c.textFaint, fontSize: 12),
            ),
      trailing: IconButton(
        icon: Icon(Icons.more_vert, size: 20, color: c.textFaint),
        tooltip: cloud ? 'Remote actions' : 'Actions',
        onPressed: () => cloud
            ? showMobileRemoteSheet(context, ref, p.remote)
            : showMobilePlaceSheet(context, ref, p),
      ),
      onTap: () => _open(ref, p),
    );
  }

  IconData _kindIcon(LocalKind kind) => switch (kind) {
    LocalKind.home => Icons.home_outlined,
    LocalKind.desktop => Icons.desktop_windows_outlined,
    LocalKind.documents => Icons.description_outlined,
    LocalKind.downloads => Icons.download_outlined,
    LocalKind.pictures => Icons.image_outlined,
    LocalKind.videos => Icons.movie_outlined,
    LocalKind.music => Icons.library_music_outlined,
    LocalKind.drive => Icons.smartphone_outlined,
    LocalKind.root => Icons.smartphone_outlined,
    LocalKind.folder => Icons.folder_outlined,
    LocalKind.device => Icons.smartphone_outlined,
  };
}

// ── Browser ──────────────────────────────────────────────────────────────────

/// One pane of the phone browser: its slim [_MobilePaneHeader], the
/// [PaneTabStrip], then the shared [BrowserPane] body with its desktop toolbar
/// and internal tab strip suppressed — the header + strip above own those. A
/// side of a split has the strip only when there is something in it.
class _MobilePaneColumn extends ConsumerWidget {
  const _MobilePaneColumn({required this.index});
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabs =
        ref.watch(singlePaneProvider) ||
        ref.watch(paneProvider(index).select((s) => s.tabs.length > 1));
    return Column(
      children: [
        _MobilePaneHeader(index: index),
        if (tabs) PaneTabStrip(index: index, touch: true),
        Expanded(
          key: const ValueKey('pane'),
          child: BrowserPane(index: index, showToolbar: false, showTabs: false),
        ),
      ],
    );
  }
}

/// The slim per-pane phone header: back/up · the folder title · search · Split ·
/// an overflow menu (refresh · paste · view mode). A side of a split has the name
/// of its folder only, the x that closes it, and what else leaves that name
/// [_leastName]. What goes is in the overflow as well.
class _MobilePaneHeader extends ConsumerWidget {
  const _MobilePaneHeader({required this.index});
  final int index;

  static const double _leastName = 110;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final state = ref.watch(paneProvider(index));
    final ctrl = ref.read(paneProvider(index).notifier);
    final remote = state.remote;
    final hasRemote = remote != null;
    // A console tab has an empty browser state (remote == null) but IS content —
    // give it its own header treatment instead of the inert "pick a location".
    final isConsole = state.activeIsConsole;

    // Multi-select active on touch → the header becomes the selection action bar.
    if (isTouchPrimary && state.selected.isNotEmpty) {
      return _selectionBar(context, ref, c, state);
    }

    // The search box takes the title's place while it is open; Back/✕ (or
    // the system Back button) steps out of it before anything else.
    final searchOpen = hasRemote && !isConsole && state.search.open;

    final folder = !hasRemote
        ? 'Home'
        : (state.path.isEmpty ? remote.name : state.path.split('/').last);
    final inUse = paneInUse(context, ref, index);
    final beside = inUse != null;
    final canGoHome = hasRemote && !isConsole && state.path.isNotEmpty;
    final title = TextStyle(
      color: inUse == false ? c.textMuted : c.text,
      fontSize: 15,
      fontWeight: inUse == false ? FontWeight.w400 : FontWeight.w600,
    );

    return Container(
      height: _barHeight,
      padding: const EdgeInsets.symmetric(horizontal: Space.x1),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: paneHeadLine(context, ref, index)),
      ),
      child: LayoutBuilder(
        builder: (context, cons) {
          // Beside the name: Back, Split, the overflow and the x.
          const button = kMinInteractiveDimension;
          // Sides made to stand beside each other on a phone have it only in
          // the overflow.
          final hasSplit =
              !searchOpen &&
              paneHasSplitButton(context, ref, index) &&
              (!beside || cons.maxWidth >= 5 * button);
          final spare =
              cons.maxWidth -
              (2 + (hasSplit ? 1 : 0) + (beside ? 1 : 0)) * button -
              _leastName * textScaleOf(context);
          final hasSearch = beside ? spare >= button : cons.maxWidth >= 300;
          final hasHome = beside ? spare >= 2 * button : cons.maxWidth >= 300;
          final hasView = !beside && cons.maxWidth >= 300;
          // The names of the folders come before the word.
          final hasWord =
              !beside &&
              hasRemote &&
              cons.maxWidth -
                      (canGoHome ? 5 : 4) * button -
                      _Breadcrumb.widthOf(
                        context,
                        remote.name,
                        state.segments,
                      ) >=
                  PaneSplitButton.widthOf(context, touch: true);
          return Row(
            children: [
              IconButton(
                onPressed: isConsole
                    ? () => ctrl.closeTab(state.activeTab)
                    : !hasRemote
                    ? null
                    : searchOpen
                    ? ctrl.closeSearch
                    : () => state.path.isEmpty ? ctrl.clear() : ctrl.up(),
                icon: Icon(
                  isConsole ? Icons.close : Icons.arrow_back,
                  size: 22,
                ),
                color: c.text,
                tooltip: isConsole
                    ? 'Close console'
                    : searchOpen
                    ? 'Close search'
                    : (state.path.isEmpty ? 'All locations' : 'Up'),
              ),
              // Home: straight back to the list of locations, from however deep
              // you are (#47). At a remote's top level Back already does this.
              if (hasHome && canGoHome && !searchOpen)
                IconButton(
                  onPressed: ctrl.clear,
                  icon: const Icon(Icons.home_outlined, size: 22),
                  color: c.text,
                  tooltip: 'All locations',
                ),
              if (searchOpen)
                Expanded(child: PaneSearchBox(index: index, touch: true))
              else
                Expanded(
                  // Console tab → a plain "Console" title. A remote is open → a
                  // clickable, scrollable breadcrumb so you can jump to any ancestor
                  // (or the remote root) in one tap. Otherwise → the Home title.
                  child: isConsole
                      ? Row(
                          children: [
                            Icon(Icons.terminal, size: 18, color: c.textMuted),
                            const SizedBox(width: Space.x2),
                            Expanded(
                              child: Text(
                                'Console',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: title,
                              ),
                            ),
                          ],
                        )
                      : hasRemote && !beside
                      ? _Breadcrumb(
                          rootLabel: remote.name,
                          segments: state.segments,
                          onTap: ctrl.goToSegment,
                        )
                      : LinuxName(
                          folder,
                          style: title,
                          ofRemote: hasRemote && state.path.isEmpty,
                        ),
                ),
              if (hasSearch && hasRemote && !searchOpen)
                IconButton(
                  onPressed: ctrl.openSearchBox,
                  icon: const Icon(Icons.search, size: 20),
                  color: c.textMuted,
                  tooltip: 'Search',
                ),
              // Inline quick view-mode toggle: tap to cycle List → Grid →
              // Gallery. The explicit chooser also lives in the ⋯ sheet.
              if (hasView && hasRemote && !searchOpen)
                IconButton(
                  onPressed: () => ctrl.setViewMode(_nextView(state.viewMode)),
                  icon: Icon(_viewIcon(state.viewMode), size: 20),
                  color: c.textMuted,
                  tooltip: 'View: ${_viewLabel(state.viewMode)}',
                ),
              if (hasSplit) PaneSplitButton(word: hasWord, touch: true),
              // Always present: the ⋯ sheet is never empty, it has Split even
              // with nothing open.
              IconButton(
                onPressed: () => showMobileActionsSheet(
                  context,
                  ref,
                  index,
                  search: !hasSearch,
                  home: canGoHome && !hasHome,
                ),
                icon: Icon(Icons.more_vert, size: 20, color: c.textMuted),
                tooltip: 'More actions',
              ),
              if (paneHasClose(context))
                PaneCloseButton(index: index, touch: true),
            ],
          );
        },
      ),
    );
  }

  /// Touch multi-select: the header morphs into this action bar — close, the live
  /// count, select-all, and the bulk verbs (copy · cut · delete) over the current
  /// selection. Copy/Cut drop the selection and confirm with a snackbar
  /// ("… tap + → Paste"); Delete confirms, deletes, then clears.
  Widget _selectionBar(
    BuildContext context,
    WidgetRef ref,
    AircloneColors c,
    BrowserState state,
  ) {
    final ctrl = ref.read(paneProvider(index).notifier);
    final n = state.selected.length;
    final visible = state.visibleEntries.length;
    final allSelected = visible > 0 && n >= visible;
    final plural = n == 1 ? '' : 's';
    final ready = ref.watch(engineControllerProvider).isReady;

    void snack(String msg) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
    }

    return Container(
      height: _barHeight,
      padding: const EdgeInsets.symmetric(horizontal: Space.x1),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: paneHeadLine(context, ref, index)),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: ctrl.clearSelection,
            icon: const Icon(Icons.close, size: 22),
            color: c.text,
            tooltip: 'Clear selection',
          ),
          Expanded(
            child: Text(
              '$n selected',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: c.text,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            onPressed: () =>
                allSelected ? ctrl.clearSelection() : ctrl.selectAll(),
            visualDensity: VisualDensity.compact,
            icon: Icon(
              allSelected ? Icons.deselect : Icons.select_all,
              size: 22,
            ),
            color: c.textMuted,
            tooltip: allSelected ? 'Deselect all' : 'Select all',
          ),
          IconButton(
            onPressed: ready
                ? () {
                    selectionClip(ref, index, cut: false);
                    ctrl.clearSelection();
                    snack(
                      'Copied $n item$plural — open a folder and tap + → Paste',
                    );
                  }
                : null,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.copy_outlined, size: 22),
            color: c.textMuted,
            tooltip: 'Copy',
          ),
          IconButton(
            onPressed: ready
                ? () {
                    selectionClip(ref, index, cut: true);
                    ctrl.clearSelection();
                    snack(
                      'Cut $n item$plural — open a folder and tap + → Paste to move',
                    );
                  }
                : null,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.content_cut, size: 22),
            color: c.textMuted,
            tooltip: 'Cut',
          ),
          IconButton(
            onPressed: ready
                ? () async {
                    if (!await selectionDelete(context, ref, index)) return;
                    ctrl.clearSelection();
                  }
                : null,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.delete_outline, size: 22),
            color: c.error,
            tooltip: 'Delete',
          ),
        ],
      ),
    );
  }

  // The tree is desktop-only and the controller never enters it on touch, so
  // the phone never sees ViewMode.tree; the arms below only keep the switches
  // exhaustive and pick the list if it ever did.
  IconData _viewIcon(ViewMode m) => switch (m) {
    ViewMode.list ||
    ViewMode.tree ||
    ViewMode.columns => Icons.view_list_outlined,
    ViewMode.grid || ViewMode.gallery => Icons.grid_view_outlined,
    ViewMode.media => Icons.photo_library_outlined,
  };

  ViewMode _nextView(ViewMode m) => switch (m) {
    ViewMode.list || ViewMode.tree || ViewMode.columns => ViewMode.grid,
    ViewMode.grid || ViewMode.gallery => ViewMode.media,
    ViewMode.media => ViewMode.list,
  };

  String _viewLabel(ViewMode m) => switch (m) {
    ViewMode.list || ViewMode.tree || ViewMode.columns => 'List',
    ViewMode.grid || ViewMode.gallery => 'Grid',
    ViewMode.media => 'Gallery',
  };
}

/// A horizontally-scrollable folder breadcrumb for the phone header:
/// `[remote] › sub › sub-sub`. Tapping the root chip or any ancestor navigates
/// there via the pane controller (`goToSegment`, where -1 = the remote root and
/// `i` = the i-th path segment). The last crumb is the current folder (not
/// tappable), and the row auto-scrolls to the end so the deepest folder shows.
class _Breadcrumb extends StatefulWidget {
  const _Breadcrumb({
    required this.rootLabel,
    required this.segments,
    required this.onTap,
  });

  final String rootLabel;
  final List<String> segments;

  /// -1 = the remote root; 0..n-1 = that path segment.
  final void Function(int index) onTap;

  /// What all the names take.
  static double widthOf(
    BuildContext context,
    String root,
    List<String> segments,
  ) {
    const style = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
    var width =
        15 + Space.x1 + 12 + textWidth(context, displayName(root), style);
    for (final name in segments) {
      width += 16 + 12 + textWidth(context, displayName(name), style);
    }
    return width;
  }

  @override
  State<_Breadcrumb> createState() => _BreadcrumbState();
}

class _BreadcrumbState extends State<_Breadcrumb> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _jumpToEnd();
  }

  @override
  void didUpdateWidget(_Breadcrumb old) {
    super.didUpdateWidget(old);
    // Navigating deeper/shallower changes the crumbs — keep the current folder
    // (the tail) in view.
    _jumpToEnd();
  }

  void _jumpToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final segs = widget.segments;
    final crumbs = <Widget>[
      _crumb(
        c,
        widget.rootLabel,
        current: segs.isEmpty,
        onTap: () => widget.onTap(-1),
        root: true,
      ),
    ];
    for (var i = 0; i < segs.length; i++) {
      crumbs.add(Icon(Icons.chevron_right, size: 16, color: c.textFaint));
      crumbs.add(
        _crumb(
          c,
          segs[i],
          current: i == segs.length - 1,
          onTap: () => widget.onTap(i),
        ),
      );
    }
    return SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      child: Row(mainAxisSize: MainAxisSize.min, children: crumbs),
    );
  }

  Widget _crumb(
    AircloneColors c,
    String label, {
    required bool current,
    required VoidCallback onTap,
    bool root = false,
  }) {
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (root) ...[
          Icon(
            Icons.folder_outlined,
            size: 15,
            color: current ? c.text : c.textMuted,
          ),
          const SizedBox(width: Space.x1),
        ],
        Text(
          displayName(label),
          maxLines: 1,
          style: TextStyle(
            color: current ? c.text : c.textMuted,
            fontSize: 15,
            fontWeight: current ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ],
    );
    // The current folder isn't a link (you're already here); ancestors are.
    if (current) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: content,
      );
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: content,
      ),
    );
  }
}

// ── Transfers ────────────────────────────────────────────────────────────────

class _MobileTransfers extends ConsumerStatefulWidget {
  const _MobileTransfers();

  @override
  ConsumerState<_MobileTransfers> createState() => _MobileTransfersState();
}

class _MobileTransfersState extends ConsumerState<_MobileTransfers> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(Space.x3),
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Transfers')),
              ButtonSegment(value: 1, label: Text('Recent')),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => setState(() => _tab = s.first),
            showSelectedIcon: false,
          ),
        ),
        Divider(height: 1, color: c.border),
        Expanded(
          child: _tab == 0
              // Same body as the desktop dock — and the same fix: the live strip
              // grows with the surface instead of sitting in a fixed box on a
              // full-height phone tab.
              ? const TransfersTabBody()
              : const RecentActivityPanel(),
        ),
      ],
    );
  }
}

// ── Settings ─────────────────────────────────────────────────────────────────

class _MobileSettings extends StatelessWidget {
  const _MobileSettings();

  @override
  Widget build(BuildContext context) {
    const page = SingleChildScrollView(
      padding: EdgeInsets.all(Space.x4),
      child: SettingsContent(embedded: true),
    );
    if (!androidIsTelevision) return page;
    // The switches are at the far end, where Down would pass over them.
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, e) =>
          e is! KeyUpEvent &&
              !textEditingHasFocus() &&
              kitTvLine(node, e.logicalKey)
          ? KeyEventResult.handled
          : KeyEventResult.ignored,
      child: page,
    );
  }
}
