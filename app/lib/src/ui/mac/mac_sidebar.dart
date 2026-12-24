import 'dart:async';
import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart' show MountInfo;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/bookmarks_controller.dart';
import '../../state/browser_controller.dart';
import '../../state/local_locations.dart' show foldersNeedGrantProvider;
import '../../state/mount_controller.dart';
import '../../state/remotes_provider.dart';
import '../../state/shell_layout.dart';
import '../../state/title_bar.dart';
import '../commands/app_commands.dart';
import '../commands/primary_key.dart';
import '../commands/side_panes.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/places.dart';
import '../overflow_name.dart';
import 'mac_button.dart';
import 'mac_icons.dart';
import 'mac_menu.dart';
import 'mac_menus.dart';
import 'mac_place_drop.dart';
import 'mac_region.dart';
import 'mac_sidebar_row.dart';
import 'mac_sidebar_sections.dart';
import 'mac_style.dart';

/// What the user dragged it to. Until then as wide as the longest name needs on
/// one line, within reason.
double macSidebarWidth(BuildContext context, WidgetRef ref) {
  final chosen = ref.watch(sidebarWidthProvider);
  if (chosen != MacSizes.sidebarWidth) return chosen;
  final remotes = ref.watch(remotesProvider).valueOrNull ?? const [];
  final names = widestName(
    context,
    [
      for (final r in remotes)
        if (!r.isLocal) r.name,
    ],
    // As the selected one is.
    style: MacStyle.of(context).text(13, weight: FontWeight.w600),
  );
  return max(
    chosen,
    min(
      MacSizes.sidebarMostByItself,
      names + MacSizes.sidebarText + 2 * MacSizes.sidebarInset,
    ),
  );
}

/// The places on the left, over the whole height of the window: Favorites, Cloud
/// and Locations. An empty section is not there, except that a remote can always
/// be added.
///
/// `MacShell` looks for this widget to know that the keyboard is on a place, and
/// then keeps the keys that are for files away from them.
class MacSidebar extends ConsumerWidget {
  const MacSidebar({super.key, required this.most, this.floats = false});

  /// The widest it can be in this window.
  final double most;

  /// It is over the files and the toolbar, which then has the only empty room
  /// that moves the window.
  final bool floats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final width = macSidebarWidth(context, ref).clamp(
      MacSizes.sidebarMinWidth,
      max<double>(MacSizes.sidebarMinWidth, most),
    );
    return SizedBox(
      width: width,
      child: Stack(
        children: [
          Positioned.fill(
            child: Material(
              color: s.sidebar,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: s.size.toolbar,
                    child: floats ? null : const _Top(),
                  ),
                  const Expanded(child: _Places()),
                ],
              ),
            ),
          ),
          // As wide as its names need: a finger would hit this by mistake.
          if (s.size.input == MacInput.mouse)
            PositionedDirectional(
              end: 0,
              top: 0,
              bottom: 0,
              width: s.size.grip,
              child: _Edge(width: width),
            ),
        ],
      ),
    );
  }
}

/// The empty room beside the toolbar. In our own title bar it moves the window.
class _Top extends ConsumerWidget {
  const _Top();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ours = ref.watch(titleBarProvider.select((b) => b.shown));
    if (!ours) return const SizedBox.expand();
    final here = ref.watch(macSideMovesWindowProvider);
    return MouseRegion(
      onEnter: (_) =>
          ref.read(macSideMovesWindowProvider.notifier).state = true,
      child: here
          ? Listener(
              key: ref.read(titleBarProvider.notifier).dragArea,
              behavior: HitTestBehavior.opaque,
              child: const SizedBox.expand(),
            )
          : const SizedBox.expand(),
    );
  }
}

/// The edge that makes the side bar wider. Left and Right work on it too, and a
/// double click brings the first width back.
class _Edge extends ConsumerStatefulWidget {
  const _Edge({required this.width});
  final double width;

  @override
  ConsumerState<_Edge> createState() => _EdgeState();
}

class _EdgeState extends ConsumerState<_Edge> {
  bool _ring = false;
  double _from = 0;
  double _width = 0;

  double get _way => Directionality.of(context) == TextDirection.rtl ? -1 : 1;

  void _to(double width) => ref.read(sidebarWidthProvider.notifier).state =
      width.clamp(MacSizes.sidebarMinWidth, MacSizes.sidebarMaxWidth);

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _to(widget.width - 10 * _way);
      case LogicalKeyboardKey.arrowRight:
        _to(widget.width + 10 * _way);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Width of the sidebar',
    slider: true,
    value: '${widget.width.round()}',
    increasedValue: '${widget.width.round() + 10}',
    decreasedValue: '${widget.width.round() - 10}',
    onIncrease: () => _to(widget.width + 10),
    onDecrease: () => _to(widget.width - 10),
    child: Focus(
      onFocusChange: (has) => setState(() => _ring = has),
      onKeyEvent: _key,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeLeftRight,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          excludeFromSemantics: true,
          // From where it was pressed, so that the edge stays at the pointer.
          dragStartBehavior: DragStartBehavior.down,
          onDoubleTap: () => _to(MacSizes.sidebarWidth),
          onHorizontalDragStart: (d) {
            _from = d.globalPosition.dx;
            _width = widget.width;
          },
          onHorizontalDragUpdate: (d) =>
              _to(_width + (d.globalPosition.dx - _from) * _way),
          child: _ring
              ? Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Container(
                    width: MacSizes.ring,
                    color: MacStyle.of(context).accent,
                  ),
                )
              : const SizedBox.expand(),
        ),
      ),
    ),
  );
}

/// The menu of a place. Favorites can also be moved in it, for who has no mouse.
void showMacPlaceMenu(
  BuildContext context,
  WidgetRef ref,
  KitPlace place, {
  required Offset at,
}) {
  final scope = CommandScope(context, ref, place: macPlace(place));
  final pins = ref.read(bookmarksProvider);
  final n = place.kind != KitPlaceKind.favorite
      ? -1
      : pins.indexWhere((b) => b.key == _pinKey(place));
  if (n < 0 || pins.length < 2) {
    unawaited(showMacMenu(context, MacMenu.place, scope, at: at));
    return;
  }
  void move(int to) =>
      ref.read(bookmarksProvider.notifier).move(_pinKey(place), to);
  unawaited(
    showMacMenuRows(
      context,
      [
        ...macMenuRows(scope, macMenuGroups(MacMenu.place)),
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
      at: at,
      title: place.label,
    ),
  );
}

String _pinKey(KitPlace p) => '${p.remote.fs}|${p.path}';

/// The mount manager is where a mount is made, and only from then on does
/// anything ask for them. It is a dialog, and closing one builds this again.
List<MountInfo> macMountsOf(BuildContext context, WidgetRef ref) {
  ModalRoute.isCurrentOf(context);
  return ref.exists(mountControllerProvider)
      ? ref.watch(mountControllerProvider)
      : const [];
}

/// One line that the arrow keys go to.
typedef _Line = ({String id, String section, KitPlace? place, Widget row});

class _Places extends ConsumerStatefulWidget {
  const _Places();

  @override
  ConsumerState<_Places> createState() => _PlacesState();
}

class _PlacesState extends ConsumerState<_Places> {
  final _scroll = ScrollController();
  final _nodes = <String, FocusNode>{};
  List<_Line> _lines = const [];

  /// The line the keyboard was on last.
  String? _cursor;

  /// A favorite that is dragged, by the key of its pin, and the gap it is over.
  String? _moving;
  int _gap = 0;
  final _pinRows = <String, GlobalKey>{};

  @override
  void dispose() {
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

  void _open(KitPlace place) {
    final inTab = primaryPressed();
    // Over the files it has done its work.
    ref.read(sidePanesProvider.notifier).close();
    if (inTab) return openPlaceInTab(ref, place);
    openPlace(ref, place);
    macFocusFiles(ref);
  }

  void _menu(KitPlace place, Offset at) =>
      showMacPlaceMenu(context, ref, place, at: at);

  void _fold(String section, bool folded) {
    ref.read(macFoldedProvider.notifier).fold(section, folded);
    if (folded && _lineAt(_focused)?.section == section) {
      _go('title $section');
    }
  }

  // -- The keyboard -----------------------------------------------------------

  String? get _focused =>
      _nodes.entries.where((e) => e.value.hasPrimaryFocus).firstOrNull?.key;

  _Line? _lineAt(String? id) => _lines.where((l) => l.id == id).firstOrNull;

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
    final id = _focused;
    final at = _lines.indexWhere((l) => l.id == id);
    final keys = HardwareKeyboard.instance;
    if (e is KeyUpEvent || at < 0 || keys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final line = _lines[at];
    final title = line.id.startsWith('title ');
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space) {
      // Holding it down must not list a folder over and over.
      if (e is KeyDownEvent) {
        Actions.maybeInvoke(_nodes[id]!.context!, const ActivateIntent());
      }
      return KeyEventResult.handled;
    }
    if (macIsMenuKey(e)) {
      final box = _nodes[id]!.context!.findRenderObject()! as RenderBox;
      if (line.place case final place? when e is KeyDownEvent) {
        _menu(place, box.localToGlobal(Offset(24, box.size.height)));
      }
      return KeyEventResult.handled;
    }
    if (keys.isControlPressed || keys.isMetaPressed || keys.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final left = rtl
        ? LogicalKeyboardKey.arrowRight
        : LogicalKeyboardKey.arrowLeft;
    final right = rtl
        ? LogicalKeyboardKey.arrowLeft
        : LogicalKeyboardKey.arrowRight;
    if (key == LogicalKeyboardKey.arrowDown) {
      if (at + 1 < _lines.length) _go(_lines[at + 1].id);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      if (at > 0) _go(_lines[at - 1].id);
    } else if (key == LogicalKeyboardKey.home) {
      _go(_lines.first.id);
    } else if (key == LogicalKeyboardKey.end) {
      _go(_lines.last.id);
    } else if (key == left) {
      title ? _fold(line.section, true) : _go('title ${line.section}');
    } else if (key == right) {
      if (title) _fold(line.section, false);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // -- Another order for the favorites ----------------------------------------

  /// To the gap nearest to the pointer. Rows with a long name are higher.
  void _movePin(Offset global, List<KitPlace> pins) {
    var gap = 0;
    for (final p in pins) {
      final row = _pinRows[_pinKey(p)]?.currentContext?.findRenderObject();
      if (row is! RenderBox) return;
      if (row.globalToLocal(global).dy > row.size.height / 2) gap++;
    }
    setState(() => _gap = gap);
  }

  void _dropPin(List<KitPlace> pins) {
    final key = _moving;
    if (key == null) return;
    setState(() => _moving = null);
    final from = pins.indexWhere((p) => _pinKey(p) == key);
    final to = _gap > from ? _gap - 1 : _gap;
    if (from < 0 || to == from) return;
    // A pin can be hidden behind another for the same folder, so the place is
    // that of the pin that is there now.
    final all = ref.read(bookmarksProvider);
    ref
        .read(bookmarksProvider.notifier)
        .move(key, all.indexWhere((b) => b.key == _pinKey(pins[to])));
  }

  Widget _movable(KitPlace place, List<KitPlace> pins, int n, Widget row) {
    final s = MacStyle.of(context);
    Widget line(bool on) => on
        ? Container(
            height: 2,
            margin: const EdgeInsets.symmetric(
              horizontal: MacSizes.sidebarInset,
            ),
            color: s.accent,
          )
        : const SizedBox.shrink();
    final moves = _moving != null;
    return RawGestureDetector(
      key: _pinRows.putIfAbsent(_pinKey(place), GlobalKey.new),
      gestures: {
        // Only for a mouse: a finger scrolls.
        VerticalDragGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<VerticalDragGestureRecognizer>(
              () => VerticalDragGestureRecognizer(
                supportedDevices: const {PointerDeviceKind.mouse},
              ),
              (r) => r
                ..onStart = (d) {
                  _moving = _pinKey(place);
                  _movePin(d.globalPosition, pins);
                }
                ..onUpdate = ((d) => _movePin(d.globalPosition, pins))
                ..onEnd = ((_) => _dropPin(pins))
                ..onCancel = () {
                  if (_moving != null) setState(() => _moving = null);
                },
            ),
      },
      child: Stack(
        children: [
          Opacity(opacity: _moving == _pinKey(place) ? .5 : 1, child: row),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: line(moves && _gap == n),
          ),
          if (n == pins.length - 1)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: line(moves && _gap == n + 1),
            ),
        ],
      ),
    );
  }

  // -- What is shown ----------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final here = ref.watch(
      paneProvider(ref.watch(activePaneProvider)).select(
        (p) => p.remote == null ? null : placeKey(p.remote!, p.openFolder),
      ),
    );
    final remotes = ref.watch(remotePlacesProvider);
    final folded = ref.watch(macFoldedProvider);
    final mounts = macMountsOf(context, ref);
    final needsGrant = ref.watch(foldersNeedGrantProvider);
    final sections = [
      ('Favorites', ref.watch(pinnedPlacesProvider), true),
      ('Cloud', remotes.valueOrNull ?? const <KitPlace>[], true),
      ('Locations', ref.watch(drivePlacesProvider), false),
    ];
    // The deepest place that holds the open folder.
    KitPlace? current;
    for (final p in [for (final (_, places, _) in sections) ...places]) {
      if (here == null || !placeIsWithin(here, p.address)) continue;
      if (p.address.length > (current?.address.length ?? 0)) current = p;
    }

    final lines = <_Line>[];
    void add(String id, String section, Widget row, [KitPlace? place]) =>
        lines.add((id: id, section: section, place: place, row: row));
    for (final (title, places, accent) in sections) {
      final cloud = title == 'Cloud';
      // Where a folder of this computer is only there once it was added, the
      // way to do that is on the page and not only in a menu.
      final addsFolder = title == 'Favorites' && needsGrant;
      if (places.isEmpty && !cloud && !addsFolder) continue;
      final closed = folded.contains(title);
      Widget head = MacSidebarTitle(
        title,
        folded: closed,
        onFold: () => _fold(title, !closed),
        focusNode: _node('title $title'),
      );
      if (title == 'Favorites') head = MacPinDropArea(child: head);
      add('title $title', title, head);
      if (closed) continue;
      final pins = [
        for (final p in places)
          if (p.kind == KitPlaceKind.favorite) p,
      ];
      for (final p in places) {
        final mount = !p.remote.isLocal && p.path.isEmpty
            ? mounts.where((m) => m.fs == p.remote.fs).firstOrNull
            : null;
        final id = '$title ${p.address}';
        Widget row = MacPlaceDropArea(
          place: p,
          borderRadius: BorderRadius.circular(MacSizes.sidebarRadius),
          child: MacSidebarRow(
            glyph: macPlaceGlyph(p),
            label: p.label,
            // Only one of them, where a favorite and a remote are the same.
            selected: identical(p, current),
            accent: accent,
            focusNode: _node(id),
            tooltip: p.path.isEmpty || p.remote.isLocal
                ? null
                : '${p.remote.name}:${p.path}',
            onTap: () => _open(p),
            onNewTab: () => openPlaceInTab(ref, p),
            onMenu: (at) => _menu(p, at),
            trailing: p.path.isNotEmpty
                ? null
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MacTransferRing(remote: p.remote),
                      if (mount != null)
                        ExcludeFocus(
                          child: MacToolbarButton(
                            glyph: Glyph.eject,
                            label: 'Eject ${mount.mountPoint}',
                            size: 22,
                            onPressed: () => macEject(context, ref, mount),
                          ),
                        ),
                    ],
                  ),
          ),
        );
        final n = pins.indexOf(p);
        if (n >= 0 && pins.length > 1) row = _movable(p, pins, n, row);
        add(id, title, row, p);
      }
      if (addsFolder) {
        add(
          'addFolder',
          title,
          MacSidebarRow(
            glyph: Glyph.add,
            label: kMacAddFolder,
            accent: false,
            focusNode: _node('addFolder'),
            onTap: () =>
                AppCommands.addLocation.call(CommandScope(context, ref)),
          ),
        );
      }
      if (!cloud) continue;
      if (remotes.hasError && places.isEmpty) {
        add(
          'retry',
          title,
          MacSidebarRow(
            glyph: Glyph.warning,
            label: 'Not loaded. Try again',
            accent: false,
            focusNode: _node('retry'),
            onTap: () => ref.invalidate(remotesProvider),
          ),
        );
      }
      add(
        'add',
        title,
        MacSidebarRow(
          glyph: Glyph.add,
          label: 'Add a remote\u2026',
          accent: false,
          focusNode: _node('add'),
          onTap: () => AppCommands.addRemote.call(CommandScope(context, ref)),
        ),
      );
    }
    _lines = lines;
    final ids = {for (final l in lines) l.id};
    if (!ids.contains(_cursor)) _cursor = null;
    _onlyStop(
      _cursor ??
          lines.where((l) => identical(l.place, current)).firstOrNull?.id ??
          lines.where((l) => l.place != null).firstOrNull?.id ??
          lines.first.id,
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
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final l in lines)
                    KeyedSubtree(key: ValueKey(l.id), child: l.row),
                ],
              ),
            ),
            // Below the last row, also while there are no favorites yet.
            SliverFillRemaining(
              hasScrollBody: false,
              child: MacPinDropArea(
                child: SizedBox(
                  width: double.infinity,
                  height: 2 * s.size.sidebarRow,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
