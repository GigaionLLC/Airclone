import 'dart:async';

import '../../state/display_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/explorer_view.dart' show ExplorerFileAsk, askExplorerFiles;
import '../../state/local_locations.dart'
    show LocalKind, foldersNeedGrantProvider;
import '../../state/recent_locations.dart';
import '../../state/remotes_provider.dart';
import '../../state/side_bar_order.dart';
import '../commands/app_commands.dart';
import '../commands/primary_key.dart';
import '../commands/unmount_action.dart' show mountsAmong;
import '../layout_kit/address.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/cloud_tree.dart';
import '../layout_kit/places.dart';
import '../layout_kit/service_logo.dart';
import '../layout_kit/side_list.dart';
import '../layout_kit/side_order.dart';
import '../pane_drag.dart';
import 'linux_header.dart' show linuxPlaces;
import 'linux_icons.dart';
import 'linux_menu.dart';
import 'linux_menus.dart';
import 'linux_remote_state.dart';
import 'linux_side.dart';
import 'linux_sidebar_drop.dart';
import 'linux_sidebar_row.dart';
import 'linux_style.dart';

/// The key or the chord that opens the menu of what the keyboard is on.
bool linuxIsMenuKey(KeyEvent e) =>
    e.logicalKey == LogicalKeyboardKey.contextMenu ||
    e.logicalKey == LogicalKeyboardKey.f10 &&
        HardwareKeyboard.instance.isShiftPressed;

/// Whether [p] is the user's own folder, which has a row of its own on top.
bool _isHome(KitPlace p) => p.localKind == LocalKind.home;

/// One line that the arrow keys go to.
typedef _Line = ({
  String id,
  VoidCallback open,
  _Menu? menu,
  KitPlace? place,
  CloudRow? row,
});
typedef _Menu = void Function(Offset at);

/// The groups of places. A group with nothing in it is not there, nor is the
/// line above it.
class LinuxSidebarPlaces extends ConsumerStatefulWidget {
  const LinuxSidebarPlaces({super.key, this.onOpened});
  final VoidCallback? onOpened;

  @override
  ConsumerState<LinuxSidebarPlaces> createState() => _LinuxSidebarPlacesState();
}

class _LinuxSidebarPlacesState extends ConsumerState<LinuxSidebarPlaces> {
  final _scroll = ScrollController();
  final _nodes = <String, FocusNode>{};
  final _lines = <_Line>[];

  /// The line the keyboard was on last.
  String? _cursor;

  /// What is being dragged over the side bar; its files are null when they come
  /// from another app.
  ({PaneDragData? files})? _carried;
  Timer? _gone;

  /// The line it is held over.
  String? _held;

  @override
  void dispose() {
    _gone?.cancel();
    for (final n in _nodes.values) {
      n.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  FocusNode _node(String id) => _nodes.putIfAbsent(id, () {
    final node = FocusNode(debugLabel: 'place $id');
    node.addListener(() {
      if (!node.hasPrimaryFocus || _cursor == id) return;
      _cursor = id;
      // Not while the focus is telling everyone about its change.
      scheduleMicrotask(() {
        if (mounted && _cursor == id) _onlyStop(id);
      });
    });
    return node;
  });

  /// Tab and F6 stop at one line; the arrows go to the others.
  void _onlyStop(String? id) {
    for (final e in _nodes.entries) {
      e.value.skipTraversal = e.key != id;
    }
  }

  // -- What a line does -------------------------------------------------------

  CommandScope _scope(KitPlace p) =>
      CommandScope(context, ref, place: linuxPlace(p));

  void _open(KitPlace? place) {
    if (primaryPressed()) return _openTab(place);
    openPlace(ref, place);
    widget.onOpened?.call();
    askExplorerFiles(ref, ref.read(activePaneProvider), ExplorerFileAsk.focus);
  }

  void _openTab(KitPlace? place) {
    place == null
        ? openPlaceInTab(ref, null)
        : unawaited(
            Future.sync(() => AppCommands.openNewTab.call(_scope(place))),
          );
    widget.onOpened?.call();
  }

  void _menu(KitPlace place, Offset at) =>
      showLinuxPlaceMenu(context, ref, place, at: at);

  void _recent(String id) {
    final box = _nodes[id]!.context!.findRenderObject()! as RenderBox;
    final folders = ref.read(recentLocationsProvider);
    unawaited(
      showLinuxMenuRows(
        context,
        [
          if (folders.isEmpty)
            const KitMenuItem(
              label: 'No folders yet',
              blocked:
                  'Folders you open are listed here until you close the '
                  'app',
            ),
          for (final f in folders)
            KitMenuItem(
              label: f.label,
              tooltip: addressOf(f.remote, f.path),
              onSelected: () => _open(
                KitPlace(
                  kind: KitPlaceKind.folder,
                  remote: f.remote,
                  path: f.path,
                  label: f.label,
                ),
              ),
            ),
        ],
        title: 'Recent folders',
        below: box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }

  static String _idOf(KitPlace p) => '${p.kind.name} ${p.address}';

  // -- The keyboard -----------------------------------------------------------

  void _go(String id) {
    final node = _nodes[id];
    if (node == null) return;
    node.requestFocus();
    final at = node.context;
    if (at == null) return;
    for (final policy in [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      unawaited(Scrollable.ensureVisible(at, alignmentPolicy: policy));
    }
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    final at = _lines.indexWhere((l) => _nodes[l.id]!.hasPrimaryFocus);
    final keys = HardwareKeyboard.instance;
    if (e is KeyUpEvent || at < 0 || keys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final line = _lines[at];
    if (linuxIsMenuKey(e)) {
      final box = _nodes[line.id]!.context!.findRenderObject()! as RenderBox;
      if (e is KeyDownEvent) {
        line.menu?.call(box.localToGlobal(Offset(24, box.size.height)));
      }
      return KeyEventResult.handled;
    }
    if (keys.isShiftPressed) return KeyEventResult.ignored;
    final key = e.logicalKey;
    final enter =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    if (enter || key == LogicalKeyboardKey.space && !primaryPressed()) {
      // Holding it down must not list a folder over and over.
      if (e is KeyDownEvent) line.open();
      return KeyEventResult.handled;
    }
    if (keys.isControlPressed || keys.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    // As in a tree: into a folder of remotes, and out of it.
    final row = line.row;
    final into = key == LogicalKeyboardKey.arrowRight;
    if (row != null && (into || key == LogicalKeyboardKey.arrowLeft)) {
      if (row.isFolder && !row.empty && row.open != into) {
        foldCloudRow(ref, row, open: into);
      } else if (!into && row.parent.isNotEmpty) {
        _go('folder ${row.parent}');
      }
      return KeyEventResult.handled;
    }
    final to = switch (key) {
      LogicalKeyboardKey.arrowDown => at + 1,
      LogicalKeyboardKey.arrowUp => at - 1,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => _lines.length - 1,
      _ => null,
    };
    if (to == null) return KeyEventResult.ignored;
    if (to >= 0 && to < _lines.length) _go(_lines[to].id);
    return KeyEventResult.handled;
  }

  // -- Files over it ----------------------------------------------------------

  void _over(PaneDragData? files, String id, {required bool beside}) {
    _gone?.cancel();
    final held = beside ? null : id;
    if (_carried != null &&
        identical(_carried!.files, files) &&
        _held == held) {
      return;
    }
    setState(() {
      _carried = (files: files);
      _held = held;
    });
  }

  /// From one line to the next it leaves the first before it is over the second.
  void _left() {
    _gone?.cancel();
    _gone = Timer(const Duration(milliseconds: 80), () {
      if (!mounted) return;
      setState(() {
        _carried = null;
        _held = null;
      });
    });
  }

  bool _takes(KitPlace? p) {
    final carried = _carried;
    if (carried == null) return true;
    final files = carried.files;
    return p != null && (files == null || canDropOn(files, p));
  }

  // -- What is shown ----------------------------------------------------------

  Widget _line({
    required String id,
    required Glyph glyph,
    required String label,
    required VoidCallback open,
    _Menu? menu,
    VoidCallback? newTab,
    KitPlace? place,
    bool isOpen = false,
    bool takesDrops = true,
    List<Widget> trailing = const [],
    String? state,
    CloudRow? row,
  }) {
    _lines.add((id: id, open: open, menu: menu, place: place, row: row));
    final folder = row?.isFolder ?? false ? row : null;
    final s = LinuxStyle.of(context);
    final waits = _held == id && !(place?.remote.isLocal ?? true) && !isOpen;
    final shown = LinuxSidebarRow(
      glyph: glyph,
      label: label,
      open: isOpen,
      pale: _carried != null && !_takes(takesDrops ? place : null),
      tooltip: place == null ? null : addressOf(place.remote, place.path),
      state: state,
      icon: !waits
          ? place == null ||
                    place.remote.isLocal && place.remote.service == null ||
                    place.path.isNotEmpty
                ? null
                : ServiceLogo(
                    place.remote,
                    child: LinuxIcon(
                      glyph,
                      size: LinuxSizes.sidebarIcon,
                      color: s.color.sidebarText,
                    ),
                  )
          // How long until it opens.
          : TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: LinuxStyle.hoverOpen(local: false),
              builder: (_, v, _) =>
                  LinuxRing(value: v, color: s.color.sidebarText),
            ),
      trailing: trailing,
      depth: row?.depth ?? 0,
      expanded: folder == null || folder.empty ? null : folder.open,
      focusNode: _node(id),
      onTap: open,
      onNewTab: newTab,
      onMenu: menu,
    );
    if (!takesDrops) return KeyedSubtree(key: ValueKey(id), child: shown);
    return LinuxPlaceDrop(
      key: ValueKey(id),
      place: place,
      // What is open is not listed again.
      onHold: isOpen
          ? null
          : () {
              openPlace(ref, place);
              widget.onOpened?.call();
            },
      onOver: (files, {required beside}) => _over(files, id, beside: beside),
      onLeft: _left,
      child: shown,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    // Nowhere in a console.
    final (atHome, here) = ref.watch(
      paneProvider(ref.watch(activePaneProvider)).select(
        (p) => p.activeIsConsole
            ? (false, null)
            : p.remote == null
            ? (true, null)
            : (false, placeKey(p.remote!, p.openFolder)),
      ),
    );
    final drives = ref.watch(drivePlacesProvider);
    final remotes = ref.watch(remotePlacesProvider);
    final mounts = watchMounts(context, ref);
    final home = [
      ...drives,
      ...ref.watch(locationPlacesProvider),
    ].where(_isHome).firstOrNull;
    // The own folders of this computer, and what was pinned.
    final pins = linuxSide.watchPins(ref);
    // What the file manager of this computer has, which is there only once.
    final own = [
      for (final p in ref.watch(explorerPlacesOnceProvider))
        if (!pins.any((q) => q.address == p.address)) p,
    ];
    final clouds = ref.watch(cloudRowsProvider).valueOrNull ?? const [];
    final cloud = [for (final r in clouds) ?r.place];
    final disks = [
      for (final p in drives)
        if (!_isHome(p)) p,
    ];
    // The deepest place that holds the open folder.
    KitPlace? open;
    for (final p in [?home, ...pins, ...own, ...cloud, ...disks]) {
      if (here == null || !placeIsWithin(here, p.address)) continue;
      if (p.address.length > (open?.address.length ?? 0)) open = p;
    }

    _lines.clear();
    Widget row(
      KitPlace p, {
      String? label,
      SideBarGroup? group,
      CloudRow? row,
    }) {
      final mounted = p.kind == KitPlaceKind.remote
          ? mountsAmong(mounts, p.remote)
          : const <Never>[];
      final signIn =
          p.kind == KitPlaceKind.remote && watchNeedsSignIn(ref, p.remote);
      final line = _line(
        id: _idOf(p),
        glyph: linuxPlaceGlyph(p),
        label: label ?? p.label,
        place: p,
        row: row,
        isOpen: identical(p, open),
        open: () => _open(p),
        newTab: () => _openTab(p),
        menu: (at) => _menu(p, at),
        state: signIn
            ? LinuxSignInMark.text
            : mounted.isNotEmpty
            ? 'Mounted'
            : null,
        trailing: [
          if (signIn) const LinuxSignInMark(),
          if (mounted.isNotEmpty) LinuxUnmountButton(place: p, mounts: mounted),
        ],
      );
      if (group == null) return line;
      return KitSideRow(
        key: ValueKey('side ${_idOf(p)}'),
        place: p,
        group: group,
        above: row?.above,
        below: row?.below,
        onMenu: (at) => _menu(p, at),
        child: line,
      );
    }

    // A folder of remotes has no page: opening it folds or unfolds it.
    Widget folder(CloudRow of) {
      final id = 'folder ${of.folder}';
      void menu(Offset at) => unawaited(
        showLinuxMenuRows(
          context,
          kitCloudFolderRows(ref, linuxSide, of.folder),
          title: displayName(of.name),
          at: at,
        ),
      );
      return KitSideRow(
        key: ValueKey('side $id'),
        folder: of.folder,
        group: SideBarGroup.clouds,
        above: of.above,
        below: of.below,
        onMenu: menu,
        child: _line(
          id: id,
          glyph: of.open && !of.empty ? Glyph.folderOpen : Glyph.folder,
          label: displayName(of.name),
          isOpen: open == null && here != null && of.hides(here),
          takesDrops: false,
          open: () => foldCloudRow(ref, of),
          menu: menu,
          row: of,
        ),
      );
    }

    List<Widget> all(SideBarGroup group, List<CloudRow> of) => [
      for (final r in of)
        switch (r.place) {
          final p? => row(p, group: group, row: r),
          null => folder(r),
        },
    ];

    final first = [
      if (home != null) row(home, label: 'Home'),
      if (ref.watch(recentsEnabledProvider))
        _line(
          id: 'recent',
          glyph: Glyph.history,
          label: 'Recent folders',
          takesDrops: false,
          open: () => _recent('recent'),
        ),
      _line(
        id: 'all',
        glyph: Glyph.network,
        label: linuxPlaces,
        isOpen: atHome,
        open: () => _open(null),
        newTab: () => _openTab(null),
      ),
    ];
    const lastPin = (list: SideBarList.pins, before: null, into: '');
    final order = linuxSide.watchGroups(ref);
    final groups = [
      (null, first),
      for (final g in order)
        (
          g,
          switch (g) {
            SideBarGroup.pins when pins.isEmpty => [
              KitSideRow(
                key: const ValueKey('no bookmarks'),
                group: g,
                whole: lastPin,
                below: lastPin,
                // A folder of this Mac cannot be dropped in the sandbox of the
                // Mac App Store. It has to be added first.
                child: LinuxSidebarHint(
                  ref.watch(foldersNeedGrantProvider)
                      ? 'Folders you add or pin will be here'
                      : 'Drag a folder here to pin it',
                ),
              ),
            ],
            SideBarGroup.pins => all(g, placeRowsOf(SideBarList.pins, pins)),
            SideBarGroup.explorer => [for (final p in own) row(p, group: g)],
            SideBarGroup.clouds => [
              ...all(g, clouds),
              if (ref.watch(cloudsNoteProvider) case final note?)
                KitSideRow(
                  key: const ValueKey('clouds note'),
                  group: g,
                  child: LinuxSidebarHint(note),
                )
              else if (remotes.hasError && clouds.isEmpty)
                _line(
                  id: 'retry',
                  glyph: Glyph.warning,
                  label: 'Remotes not read. Try again',
                  takesDrops: false,
                  open: () => ref.invalidate(remotesProvider),
                ),
            ],
            SideBarGroup.computer => [for (final p in disks) row(p, group: g)],
          },
        ),
    ];
    final rows = <Widget>[];
    SideBarGroup? before;
    for (final (group, all) in groups) {
      if (all.isEmpty) continue;
      // What is not a bookmark is one group as long as it stands together.
      final together =
          before != null &&
          before != SideBarGroup.pins &&
          group != SideBarGroup.pins;
      if (rows.isNotEmpty && !together) {
        rows.add(
          KitSideRow(
            key: ValueKey('line ${group?.name}'),
            whole: group == SideBarGroup.pins
                ? kitGapAt(SideBarList.pins, pins, 0)
                : before == SideBarGroup.pins
                ? lastPin
                : null,
            child: const LinuxSidebarLine(),
          ),
        );
      }
      rows.addAll(all);
      before = group;
    }

    final ids = {for (final l in _lines) l.id};
    if (!ids.contains(_cursor)) _cursor = null;
    _onlyStop(
      _cursor ??
          _lines
              .where((l) => l.place != null && identical(l.place, open))
              .firstOrNull
              ?.id ??
          'all',
    );

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Sidebar',
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _key,
        child: KitSideList(
          side: linuxSide,
          look: linuxSideLook(context),
          scroll: _scroll,
          fingers: !LinuxScope.of(context).sheets,
          child: CustomScrollView(
            controller: _scroll,
            primary: false,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.only(top: LinuxSizes.sidebarTop),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: rows,
                  ),
                ),
              ),
              // Folders dropped below the last row are bookmarked too.
              SliverFillRemaining(
                hasScrollBody: false,
                child: KitSideRow(
                  whole: lastPin,
                  child: SizedBox(
                    width: double.infinity,
                    height: s.size.sidebarRow / 2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
