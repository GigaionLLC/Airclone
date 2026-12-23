import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/bookmarks_controller.dart';
import '../../state/browser_controller.dart';
import '../../state/explorer_view.dart' show ExplorerFileAsk, askExplorerFiles;
import '../../state/local_locations.dart' show LocalKind;
import '../../state/recent_locations.dart';
import '../../state/remotes_provider.dart';
import '../commands/app_commands.dart';
import '../commands/primary_key.dart';
import '../commands/unmount_action.dart' show mountsAmong;
import '../layout_kit/address.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/places.dart';
import '../pane_drag.dart';
import 'linux_header.dart' show linuxPlaces;
import 'linux_icons.dart';
import 'linux_menu.dart';
import 'linux_menus.dart';
import 'linux_remote_state.dart';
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
typedef _Line = ({String id, VoidCallback open, _Menu? menu, KitPlace? place});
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

  /// Before which bookmark one would go now.
  int? _gap;

  /// The bookmark that is being dragged to another place in the list.
  String? _moving;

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

  void _menu(KitPlace place, Offset at) {
    final scope = _scope(place);
    final pins = ref.read(bookmarksProvider);
    final n = place.kind != KitPlaceKind.favorite
        ? -1
        : pins.indexWhere((b) => b.key == _pinKey(place));
    if (n < 0 || pins.length < 2) {
      unawaited(showLinuxMenu(context, LinuxMenu.place, scope, at: at));
      return;
    }
    void move(int to) =>
        ref.read(bookmarksProvider.notifier).move(_pinKey(place), to);
    unawaited(
      showLinuxMenuRows(
        context,
        [
          ...linuxMenuRows(scope, linuxMenuGroups(LinuxMenu.place)),
          const KitMenuSeparator(),
          KitMenuItem(
            label: 'Move up',
            blocked: n == 0 ? 'It is the first one' : null,
            onSelected: () => move(n - 1),
          ),
          KitMenuItem(
            label: 'Move down',
            blocked: n == pins.length - 1 ? 'It is the last one' : null,
            onSelected: () => move(n + 1),
          ),
        ],
        title: place.label,
        at: at,
      ),
    );
  }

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

  static String _pinKey(KitPlace p) => '${p.remote.fs}|${p.path}';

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

  void _over(PaneDragData? files, {String? id, int? gap}) {
    _gone?.cancel();
    final pins = linuxPinsOf(files).isNotEmpty;
    final at = pins ? gap : null;
    if (_carried != null &&
        identical(_carried!.files, files) &&
        _held == id &&
        _gap == at) {
      return;
    }
    setState(() {
      _carried = (files: files);
      _held = id;
      _gap = at;
    });
  }

  /// From one line to the next it leaves the first before it is over the second.
  void _left() {
    _gone?.cancel();
    _gone = Timer(const Duration(milliseconds: 80), () {
      if (!mounted) return;
      setState(() {
        _carried = null;
        _held = _gap = null;
      });
    });
  }

  bool _takes(KitPlace? p) {
    final carried = _carried;
    if (carried == null) return true;
    final files = carried.files;
    return p != null && (files == null || canDropOn(files, p));
  }

  Widget _gapArea(int gap, List<KitPlace> pins, Widget child) => LinuxPinGap(
    onOver: (files) => _over(files, gap: gap),
    onLeft: _left,
    onPins: (all) => _pin(all, pins, gap),
    child: child,
  );

  // -- The order of the bookmarks ---------------------------------------------

  /// Puts [all] before the bookmark [gap] of [pins], in their order. One that is
  /// a bookmark already moves there.
  void _pin(List<Bookmark> all, List<KitPlace> pins, int gap) {
    setState(() => _gap = null);
    final control = ref.read(bookmarksProvider.notifier);
    final next = gap < pins.length ? _pinKey(pins[gap]) : null;
    for (final pin in all) {
      if (pin.key == next) continue;
      control.add(pin);
      final now = [for (final b in ref.read(bookmarksProvider)) b.key];
      final from = now.indexOf(pin.key);
      final to = next == null ? now.length : now.indexOf(next);
      if (to >= 0) control.move(pin.key, from < to ? to - 1 : to);
    }
  }

  /// Before the first one whose middle is below the pointer. They are not all as
  /// high.
  void _movePin(Offset global, List<KitPlace> pins) {
    var gap = 0;
    for (final p in pins) {
      final box = _nodes[_idOf(p)]?.context?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      if (box.localToGlobal(box.size.center(Offset.zero)).dy > global.dy) break;
      gap++;
    }
    setState(() => _gap = gap);
  }

  static String _idOf(KitPlace p) => '${p.kind.name} ${p.address}';

  void _endMove(List<KitPlace> pins, {bool drop = false}) {
    final key = _moving;
    final gap = _gap;
    if (key == null) return;
    setState(() => _moving = _gap = null);
    final pin = ref
        .read(bookmarksProvider)
        .where((b) => b.key == key)
        .firstOrNull;
    if (drop && gap != null && pin != null) _pin([pin], pins, gap);
  }

  /// Where a bookmark would go, across [child] at its top or its bottom.
  Widget _marked(Widget child, {required bool top, required bool bottom}) {
    Widget line() => IgnorePointer(
      child: Container(
        height: 2,
        margin: const EdgeInsets.symmetric(horizontal: LinuxSizes.sidebarInset),
        color: LinuxStyle.of(context).color.accent,
      ),
    );
    return Stack(
      alignment: Alignment.center,
      children: [
        child,
        if (top) Positioned(top: 0, left: 0, right: 0, child: line()),
        if (bottom) Positioned(bottom: 0, left: 0, right: 0, child: line()),
      ],
    );
  }

  /// The row of bookmark [n], with a gap at its top, and the last one's at its
  /// bottom, while folders are being dragged over the side bar.
  Widget _pinRow(List<KitPlace> pins, int n, Widget row) {
    final key = _pinKey(pins[n]);
    final last = n == pins.length - 1;
    final folders = _carried != null && linuxPinsOf(_carried!.files).isNotEmpty;
    const high = 9.0;
    return RawGestureDetector(
      gestures: {
        // Only for a mouse: a finger scrolls.
        if (pins.length > 1)
          VerticalDragGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<
                VerticalDragGestureRecognizer
              >(
                () => VerticalDragGestureRecognizer(
                  supportedDevices: const {PointerDeviceKind.mouse},
                ),
                (r) => r
                  ..onStart = (d) {
                    _moving = key;
                    _movePin(d.globalPosition, pins);
                  }
                  ..onUpdate = ((d) => _movePin(d.globalPosition, pins))
                  ..onEnd = ((_) => _endMove(pins, drop: true))
                  ..onCancel = () => _endMove(pins),
              ),
      },
      child: _marked(
        Stack(
          children: [
            Opacity(opacity: _moving == key ? .5 : 1, child: row),
            if (folders)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: high,
                child: _gapArea(n, pins, const SizedBox.expand()),
              ),
            if (folders && last)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                height: high,
                child: _gapArea(n + 1, pins, const SizedBox.expand()),
              ),
          ],
        ),
        top: _gap == n,
        bottom: last && _gap == pins.length,
      ),
    );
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
  }) {
    _lines.add((id: id, open: open, menu: menu, place: place));
    final s = LinuxStyle.of(context);
    final waits = _held == id && !(place?.remote.isLocal ?? true) && !isOpen;
    final row = LinuxSidebarRow(
      glyph: glyph,
      label: label,
      open: isOpen,
      pale: _carried != null && !_takes(takesDrops ? place : null),
      tooltip: place == null ? null : addressOf(place.remote, place.path),
      state: state,
      icon: !waits
          ? null
          // How long until it opens.
          : TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: LinuxStyle.hoverOpen(local: false),
              builder: (_, v, _) =>
                  LinuxRing(value: v, color: s.color.sidebarText),
            ),
      trailing: trailing,
      focusNode: _node(id),
      onTap: open,
      onNewTab: newTab,
      onMenu: menu,
    );
    if (!takesDrops) return KeyedSubtree(key: ValueKey(id), child: row);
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
      onOver: (files) => _over(files, id: id),
      onLeft: _left,
      child: row,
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
    final pinned = ref.watch(pinnedPlacesProvider);
    final drives = ref.watch(drivePlacesProvider);
    final remotes = ref.watch(remotePlacesProvider);
    final mounts = watchMounts(context, ref);
    final home = [...drives, ...pinned].where(_isHome).firstOrNull;
    final pins = [
      for (final p in pinned)
        if (p.kind == KitPlaceKind.favorite) p,
    ];
    final locations = [
      for (final p in pinned)
        if (p.kind != KitPlaceKind.favorite && !_isHome(p)) p,
    ];
    final cloud = remotes.valueOrNull ?? const <KitPlace>[];
    final disks = [
      for (final p in drives)
        if (!_isHome(p)) p,
    ];
    // The deepest place that holds the open folder.
    KitPlace? open;
    for (final p in [?home, ...locations, ...pins, ...cloud, ...disks]) {
      if (here == null || !placeIsWithin(here, p.address)) continue;
      if (p.address.length > (open?.address.length ?? 0)) open = p;
    }

    _lines.clear();
    Widget row(KitPlace p, {String? label}) {
      final mounted = p.kind == KitPlaceKind.remote
          ? mountsAmong(mounts, p.remote)
          : const <Never>[];
      final signIn =
          p.kind == KitPlaceKind.remote && watchNeedsSignIn(ref, p.remote);
      return _line(
        id: _idOf(p),
        glyph: linuxPlaceGlyph(p),
        label: label ?? p.label,
        place: p,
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
    }

    final groups = [
      [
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
      ],
      [
        for (final (i, p) in locations.indexed)
          if (pins.isEmpty && i == locations.length - 1)
            _marked(row(p), top: false, bottom: _gap == 0)
          else
            row(p),
        for (final (n, p) in pins.indexed) _pinRow(pins, n, row(p)),
      ],
      [
        for (final p in cloud) row(p),
        if (remotes.hasError && cloud.isEmpty)
          _line(
            id: 'retry',
            glyph: Glyph.warning,
            label: 'Remotes not read. Try again',
            takesDrops: false,
            open: () => ref.invalidate(remotesProvider),
          ),
        for (final p in disks) row(p),
      ],
    ];
    final rows = <Widget>[];
    for (final (i, group) in groups.indexed) {
      if (group.isEmpty) continue;
      if (rows.isNotEmpty) {
        // Both lines are beside the bookmarks, or where they would be.
        final gap = i == 1 ? 0 : pins.length;
        rows.add(
          _marked(
            _gapArea(gap, pins, const LinuxSidebarLine()),
            top: false,
            bottom: pins.isEmpty && locations.isEmpty && _gap == 0,
          ),
        );
      }
      rows.addAll(group);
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
            // Below the last one, also while there are no bookmarks yet.
            SliverFillRemaining(
              hasScrollBody: false,
              child: _gapArea(
                pins.length,
                pins,
                SizedBox(width: double.infinity, height: s.size.sidebarRow / 2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
