import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/quick/quick_connections.dart';
import '../quick_connect_dialog.dart';
import '../../state/browser_controller.dart';
import '../../state/cloud_folders.dart';
import '../../state/engine_controller.dart';
import '../../state/layout_options.dart';
import '../../state/local_locations.dart' show foldersNeedGrantProvider;
import '../../state/remotes_provider.dart';
import '../../state/side_bar_order.dart';
import '../add_remote_dialog.dart';
import '../commands/app_commands.dart';
import '../commands/primary_key.dart';
import '../layout_kit/cloud_tree.dart';
import '../layout_kit/places.dart';
import '../layout_kit/side_list.dart';
import '../layout_kit/side_order.dart';
import '../layout_kit/text_size.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart';
import 'explorer_form.dart';
import 'explorer_home.dart';
import 'explorer_menu_commands.dart';
import 'explorer_nav_pane_row.dart';
import 'explorer_nav_pane_tree.dart';
import 'explorer_menu.dart';
import 'explorer_side.dart';
import 'explorer_style.dart';

/// The width the user dragged the navigation pane to, for this run of the app.
final explorerNavWidthProvider = StateProvider<double>(
  (_) => ExplorerNavPane.defaultWidth,
);

/// Quick access, This PC and Cloud, in the order the user gave them.
class ExplorerNavPane extends ConsumerWidget {
  const ExplorerNavPane({
    super.key,
    this.onMenu,
    this.onGroupMenu,
    this.onFolderMenu,
    this.onAddRemote,
    this.onDrop,
    this.onOpened,
    this.room = double.infinity,
    this.fixedWidth,
  });

  /// Right-click on a place, or the menu key.
  final KitPlaceMenu? onMenu;

  /// The same for a heading. Null opens it at the pointer.
  final void Function(SideBarGroup group, Offset at)? onGroupMenu;

  /// The menu of a folder of clouds.
  final void Function(String folder)? onFolderMenu;

  /// Null shows the app's own dialog.
  final VoidCallback? onAddRemote;

  /// Null does what the label under the pointer says.
  final KitPlaceDrop? onDrop;

  /// Something was opened from here, which closes a drawer.
  final VoidCallback? onOpened;

  /// As a drawer it is this wide, and has no edge to drag.
  final double? fixedWidth;

  /// The most the window can spare. A small window squeezes the pane without
  /// forgetting the chosen width.
  final double room;

  static const minWidth = 170.0;
  static const maxWidth = 420.0;
  static const defaultWidth = 240.0;

  /// The widest it gets without being dragged.
  static const mostByItself = 320.0;

  double _widthForNames(BuildContext context, WidgetRef ref) {
    final remotes = ref.watch(remotesProvider).valueOrNull ?? const [];
    return ExplorerNavPaneRow.widthFor(
          context,
          widestName(context, [
            for (final r in remotes)
              if (!r.isLocal) r.name,
          ], style: const TextStyle(fontSize: ExplorerNavPaneRow.nameSize)),
        ) +
        2 * _NavListState._padding +
        6;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ExplorerStyle.of(context);
    final chosen = ref.watch(explorerNavWidthProvider);
    // Until it is dragged it is as wide as the longest name needs on one line,
    // within reason, and large text gets a little more room.
    final wanted = chosen == defaultWidth
        ? max(
            defaultWidth + 60 * (min(textScaleOf(context), 2) - 1),
            min(mostByItself, _widthForNames(context, ref)),
          )
        : chosen;
    final width = wanted
        .clamp(minWidth, max(minWidth, min(maxWidth, room)))
        .toDouble();
    final fixed = fixedWidth;
    return SizedBox(
      width: fixed ?? width,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: s.nav,
          border: Border(right: BorderSide(color: s.c.border)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _NavList(
                onMenu: onMenu,
                onGroupMenu: onGroupMenu,
                onFolderMenu: onFolderMenu,
                onAddRemote: onAddRemote,
                onDrop: onDrop,
                onOpened: onOpened,
              ),
            ),
            fixed == null
                ? _Resizer(width: width)
                : const SizedBox(width: Space.x1),
          ],
        ),
      ),
    );
  }
}

class _NavList extends ConsumerStatefulWidget {
  const _NavList({
    this.onMenu,
    this.onGroupMenu,
    this.onFolderMenu,
    this.onAddRemote,
    this.onDrop,
    this.onOpened,
  });
  final VoidCallback? onOpened;
  final KitPlaceMenu? onMenu;
  final void Function(SideBarGroup group, Offset at)? onGroupMenu;

  /// The menu of a folder of clouds.
  final void Function(String folder)? onFolderMenu;
  final VoidCallback? onAddRemote;
  final KitPlaceDrop? onDrop;

  @override
  ConsumerState<_NavList> createState() => _NavListState();
}

class _NavListState extends ConsumerState<_NavList> {
  // Puts these rows level with the file rows and headings beside them.
  static const _padding = Space.x1;
  double _rowHeight = 32;
  static const _dividerHeight = 17.0;

  /// Of every row: the name of a remote takes the lines it needs.
  List<double> _extents = const [];
  late final _names = OverflowNameSizer(onFonts: () => setState(() {}));

  final _focus = FocusNode(debugLabel: 'Navigation pane');
  final _scroll = ScrollController();
  late final ExplorerNavTreeController _tree;
  List<ExplorerNavItem> _items = const [];

  /// The row for where the active pane is. A console is nowhere, so then no row
  /// is lit and this is only where the keyboard starts.
  int _current = 0;
  bool _lit = true;

  /// The row that was used last, for a folder that is on several.
  String? _opened;

  /// The row the keyboard is on. The ring shows only after keyboard use.
  String? _cursor;
  bool _keyboard = false;

  @override
  void initState() {
    super.initState();
    _tree = ref.read(explorerNavTreeProvider.notifier);
  }

  @override
  void dispose() {
    // Not while the widget tree is being taken down, when no provider may
    // change.
    final tree = _tree;
    Future.microtask(tree.cancelWaiting);
    _names.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  double _extent(int i) => i < _extents.length ? _extents[i] : _rowHeight;

  /// A name of three lines and more gets some air.
  double _highFor(double extra) => _rowHeight + (extra > 0 ? extra + 6 : 0);

  /// For a list that is [width] wide.
  void _measure(BuildContext context, double width) {
    _extents = [
      for (final item in _items)
        if (item.isDivider)
          _dividerHeight
        else if (item.whole)
          _highFor(
            _names.extra(
              context,
              item.label,
              ExplorerNavPaneRow.nameRoom(context, item, width),
              rowHeight: _rowHeight - 2,
              style: const TextStyle(fontSize: ExplorerNavPaneRow.nameSize),
            ),
          )
        else
          _rowHeight,
    ];
    _names.sweep();
  }

  /// The row that is about [by] pixels below or above row [from].
  int _rowsIn(int from, double by) {
    final way = by.sign.toInt();
    var left = by.abs();
    var rows = 0;
    for (var i = from + way; i >= 0 && i < _items.length; i += way) {
      left -= _extent(i);
      if (left < 0 && rows > 0) break;
      if (_items[i].isStop) rows++;
    }
    return max(1, rows) * way;
  }

  int get _cursorIndex {
    final i = _items.indexWhere((e) => e.id == _cursor);
    return i >= 0 ? i : _current;
  }

  /// What a click on [item] does, or null when that is nothing now.
  VoidCallback? _action(ExplorerNavItem item) => switch (item.kind) {
    ExplorerNavKind.thisPc || ExplorerNavKind.place => () {
      _opened = item.id;
      openPlace(ref, item.place);
      widget.onOpened?.call();
    },
    // They have no page of their own, so their rows only fold.
    ExplorerNavKind.pins ||
    ExplorerNavKind.explorer ||
    ExplorerNavKind.folder ||
    ExplorerNavKind.cloud => () => _toggle(item),
    ExplorerNavKind.problem when item.place == null => () => ref.invalidate(
      remotesProvider,
    ),
    ExplorerNavKind.problem => () => _tree.retry(item.place!),
    ExplorerNavKind.addRemote
        when ref.watch(engineControllerProvider.select((e) => e.isReady)) =>
      widget.onAddRemote ?? () => showAddRemoteDialog(context),
    ExplorerNavKind.quickConnect
        when ref.watch(engineControllerProvider.select((e) => e.isReady)) =>
      () => showQuickConnect(context),
    ExplorerNavKind.addRemote ||
    ExplorerNavKind.quickConnect ||
    ExplorerNavKind.hint ||
    ExplorerNavKind.divider => null,
  };

  void _openInTab(ExplorerNavItem item) {
    if (item.kind == ExplorerNavKind.thisPc ||
        item.kind == ExplorerNavKind.place) {
      openPlaceInTab(ref, item.place);
      widget.onOpened?.call();
    }
  }

  void _setOpen(ExplorerNavItem item, bool open) {
    if (!item.canExpand) return;
    _wanted = null;
    if (item.folder case final folder?) {
      return foldCloudRow(ref, folder, open: open);
    }
    open
        ? _tree.expand(item.id, item.place)
        : _tree.collapse(item.id, item.place);
  }

  void _toggle(ExplorerNavItem item) =>
      _setOpen(item, !item.expanded && !item.loading);

  void _menu(ExplorerNavItem item, Offset at) {
    if (item.isHeading) {
      final open = widget.onGroupMenu;
      return open == null
          ? showExplorerGroupMenu(
              context,
              ref,
              group: item.group!,
              at: at,
            ).ignore()
          : open(item.group!, at);
    }
    if (item.folder case final folder?) {
      final open = widget.onFolderMenu;
      return open == null
          ? showExplorerMenu(
              context,
              at,
              kitCloudFolderRows(ref, explorerSide, folder.folder),
            ).ignore()
          : open(folder.folder);
    }
    final place = item.kind == ExplorerNavKind.place ? item.place : null;
    if (place != null) widget.onMenu?.call(place, at);
  }

  /// Moves a pin, a cloud or a group, and keeps the keyboard on it.
  void _move(ExplorerNavItem item, int by) {
    final spot = item.isHeading
        ? KitSideSpot.ofGroup(ref, explorerSide, item.group!)
        : item.folder != null
        ? KitSideSpot.ofFolder(ref, item.folder!.folder)
        // Not the same folder further down in the tree.
        : item.above == null || item.place == null
        ? null
        : KitSideSpot.ofPlace(ref, explorerSide, item.place!);
    if (spot == null) return;
    setState(() {
      _cursor = item.id;
      _keyboard = true;
    });
    spot.step(by);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final at = _items.indexWhere((e) => e.id == item.id);
      if (at >= 0) _moveTo(at);
    });
  }

  void _moveTo(int i) {
    if (i < 0 || i >= _items.length) return;
    setState(() {
      _cursor = _items[i].id;
      _keyboard = true;
    });
    _scrollTo(i);
  }

  void _scrollTo(int i) {
    var top = _padding;
    for (var n = 0; n < i; n++) {
      top += _extent(n);
    }
    final view = _scroll.position;
    final bottom = top + _extent(i);
    if (top < view.pixels) {
      _scroll.jumpTo(i == 0 ? 0 : top);
    } else if (bottom > view.pixels + view.viewportDimension) {
      _scroll.jumpTo(
        min(bottom - view.viewportDimension + _padding, view.maxScrollExtent),
      );
    }
  }

  // ── what opens by itself ───────────────────────────────────────────────────

  /// The folder the active pane is in, for [LayoutOptions.showOpenFolder].
  String? _inFolder;

  /// The same until its row is there, and what was unfolded on the way to it.
  String? _wanted;
  final _unfolded = <String>{};

  /// After each build: lists the next folder that was open last time, and takes
  /// the next step to the open folder.
  void _keepUp() {
    if (!mounted || !ref.read(engineControllerProvider).isReady) return;
    if (!_tree.busyQuietly) {
      final next = _items.where((i) => i.unlisted).firstOrNull;
      if (next != null) return _tree.unfoldQuietly(next.id, next.place);
    }
    final pane = ref.read(paneProvider(ref.read(activePaneProvider)));
    final remote = pane.remote;
    if (remote == null ||
        pane.activeIsConsole ||
        !ref.read(layoutOptionsProvider).showOpenFolder) {
      _inFolder = _wanted = null;
      return;
    }
    final here = placeKey(remote, pane.path);
    if (here != _inFolder) {
      _inFolder = _wanted = here;
      _unfolded.clear();
    }
    if (_wanted == null || _current < 0 || _current >= _items.length) return;
    final item = _items[_current];
    if (item.loading) return;
    final there =
        item.kind == ExplorerNavKind.place && item.place?.address == here;
    // A folder that has no row, such as a hidden one, ends it at the one above.
    if (there || !item.canExpand || item.expanded || !_unfolded.add(item.id)) {
      _wanted = null;
      return _scrollTo(_current);
    }
    if (item.folder case final folder?) {
      ref
          .read(cloudFoldersOpenForNowProvider.notifier)
          .update((all) => {...all, folder.folder});
    } else {
      _tree.unfoldQuietly(item.id, item.place);
    }
  }

  void _step(int from, int by) {
    final way = by.sign;
    var at = from;
    var left = by.abs();
    for (
      var i = from + way;
      i >= 0 && i < _items.length && left > 0;
      i += way
    ) {
      if (!_items[i].isStop) continue;
      at = i;
      left--;
    }
    _moveTo(at);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    final keys = HardwareKeyboard.instance;
    if (kitMoveKey(e) case final by?) {
      _move(_items[_cursorIndex], by);
      return KeyEventResult.handled;
    }
    if (e is KeyUpEvent ||
        keys.isAltPressed ||
        keys.isMetaPressed && !isAppleKeys) {
      return KeyEventResult.ignored;
    }
    final at = _cursorIndex;
    final item = _items[at];
    final key = e.logicalKey;
    final enter =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    if (primaryOrCtrlPressed()) {
      if (!enter) return _pasteKey(e, item);
      _openInTab(item);
      return KeyEventResult.handled;
    }
    final page = _scroll.position.viewportDimension - _rowHeight;
    if (enter || key == LogicalKeyboardKey.space) {
      _moveTo(at);
      // Holding the key down must not list a folder over and over.
      if (e is KeyDownEvent) _actions[item.id]?.call();
    } else if (key == LogicalKeyboardKey.arrowDown) {
      _step(at, 1);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      _step(at, -1);
    } else if (key == LogicalKeyboardKey.pageDown) {
      _step(at, _rowsIn(at, page));
    } else if (key == LogicalKeyboardKey.pageUp) {
      _step(at, _rowsIn(at, -page));
    } else if (key == LogicalKeyboardKey.home) {
      _moveTo(0);
    } else if (key == LogicalKeyboardKey.end) {
      _step(at, _items.length);
    } else if (key == LogicalKeyboardKey.arrowRight) {
      if (item.expanded) {
        if (at + 1 < _items.length && _items[at + 1].depth > item.depth) {
          _moveTo(at + 1);
        }
      } else {
        _moveTo(at);
        if (!item.loading) _setOpen(item, true);
      }
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      if (item.expanded || item.loading) {
        _moveTo(at);
        _setOpen(item, false);
      } else if (item.depth > 0) {
        _moveTo(_items.lastIndexWhere((e) => e.depth < item.depth, at));
      }
    } else if (key == LogicalKeyboardKey.contextMenu ||
        (key == LogicalKeyboardKey.f10 && keys.isShiftPressed)) {
      _menu(item, _menuPoint(at));
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Pastes into the row the keys went to and that has the ring, which need not
  /// be the folder that is open. Without one it is the paste of the files.
  KeyEventResult _pasteKey(KeyEvent e, ExplorerNavItem item) {
    final keys = CommandScope(context, ref).spec.keys;
    final pastes =
        _keyboard &&
        !_isOpen(item) &&
        e is KeyDownEvent &&
        keys
            .of(AppCommands.paste.id)
            .any(
              (k) => k.accepts(
                e,
                HardwareKeyboard.instance,
                ctrlToo: keys.ctrlToo,
              ),
            );
    if (!pastes) return KeyEventResult.ignored;
    if (item.kind != ExplorerNavKind.place) return KeyEventResult.handled;
    final place = item.place;
    if (place == null) return KeyEventResult.handled;
    final to = CommandScope(context, ref, place: explorerCommandPlace(place));
    if (AppCommands.pasteInto.applies(to)) {
      sayWhyNotPasted(to, AppCommands.pasteInto);
      AppCommands.pasteInto.call(to);
    }
    return KeyEventResult.handled;
  }

  bool _isOpen(ExplorerNavItem item) {
    final s = ref.read(paneProvider(ref.read(activePaneProvider)));
    final place = item.place;
    return place != null &&
        place.remote == s.remote &&
        place.path == s.openFolder;
  }

  /// Just under row [i], for a menu opened from the keyboard.
  Offset _menuPoint(int i) {
    var y = _padding - _scroll.offset;
    for (var n = 0; n <= i; n++) {
      y += _extent(n);
    }
    final box = context.findRenderObject()! as RenderBox;
    return box.localToGlobal(Offset(Space.x6, y));
  }

  Widget _row(BuildContext context, int i) {
    final item = _items[i];
    return KitSideRow(
      key: ValueKey('side:${item.id}'),
      place: item.kind == ExplorerNavKind.place ? item.place : null,
      heading: item.isHeading,
      folder: item.kind == ExplorerNavKind.cloud ? '' : item.folder?.folder,
      group: item.group,
      above: item.above,
      below: item.below,
      whole: item.between,
      onMenu: (at) => _menu(item, at),
      child: item.isDivider
          ? Center(
              child: Divider(
                height: 1,
                thickness: 1,
                indent: Space.x2,
                endIndent: Space.x2,
                color: AircloneTheme.of(context).border,
              ),
            )
          : _place(item, i),
    );
  }

  Widget _place(ExplorerNavItem item, int i) {
    final action = _actions[item.id];
    return ExplorerNavPaneRow(
      key: ValueKey(item.id),
      item: item,
      height: _rowHeight,
      current: _lit && i == _current,
      ring: _keyboard && _focus.hasFocus && i == _cursorIndex,
      onOpen: action == null
          ? null
          : () {
              _cursor = item.id;
              primaryPressed() ? _openInTab(item) : action();
            },
      onNewTab: () => _openInTab(item),
      onToggle: () => _toggle(item),
      onMenu: (at) => _menu(item, at),
      onDrop: widget.onDrop,
    );
  }

  Map<String, VoidCallback?> _actions = const {};

  @override
  Widget build(BuildContext context) {
    _rowHeight = scaledHeight(context, ExplorerSizing.of(context).placeRow);
    final (remote, path, console) = ref.watch(
      paneProvider(
        ref.watch(activePaneProvider),
      ).select((s) => (s.remote, s.path, s.activeIsConsole)),
    );
    // On a phone nothing is dragged: the menu of a folder pins it.
    final drags = ExplorerFormScope.of(context).form != ExplorerForm.compact;
    _items = explorerNavItems(
      tree: ref.watch(explorerNavTreeProvider),
      groups: explorerSide.watchGroups(ref),
      // A folder of this Mac cannot be dropped in the sandbox of the Mac App
      // Store. It has to be added first.
      hint: ref.watch(foldersNeedGrantProvider)
          ? 'Folders you add or pin will be here'
          : drags
          ? 'Drag a folder here to pin it'
          : 'Folders you pin will be here',
      pins: explorerSide.watchPins(ref),
      explorer: ref.watch(explorerSidePlacesProvider),
      drives: ref.watch(drivePlacesProvider),
      remotes: ref.watch(remotePlacesProvider),
      clouds: ref.watch(cloudRowsProvider).valueOrNull,
      quick: ref.watch(quickConnectAllowedProvider),
      home: explorerHomeName(ref),
      cloudsNote: ref.watch(cloudsNoteProvider),
    );
    _actions = {for (final i in _items) i.id: _action(i)};
    _current = explorerNavCurrent(_items, remote, path, from: _opened);
    _lit = !console;
    ref.watch(layoutOptionsProvider.select((o) => o.showOpenFolder));
    WidgetsBinding.instance.addPostFrameCallback((_) => _keepUp());
    return Semantics(
      container: true,
      label: 'Navigation pane',
      child: Listener(
        onPointerDown: (_) {
          if (_keyboard) setState(() => _keyboard = false);
          _focus.requestFocus();
        },
        child: Focus(
          focusNode: _focus,
          onFocusChange: (has) => setState(() {
            _keyboard = has && explorerTabbing();
            if (!has) _cursor = null;
          }),
          onKeyEvent: _onKey,
          child: LayoutBuilder(
            builder: (context, box) {
              _measure(context, box.maxWidth - Space.x1);
              return KitSideList(
                side: explorerSide,
                look: explorerSideLook(context),
                scroll: _scroll,
                fingers: drags,
                child: CustomScrollView(
                  controller: _scroll,
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        Space.x1,
                        _padding,
                        0,
                        _padding,
                      ),
                      sliver: SliverVariedExtentList.builder(
                        itemCount: _items.length,
                        itemExtentBuilder: (i, _) =>
                            i < _items.length ? _extent(i) : null,
                        itemBuilder: _row,
                      ),
                    ),
                    // The empty room below is for pins as well.
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: KitSideRow(
                        whole: (list: SideBarList.pins, before: null, into: ''),
                        child: SizedBox.expand(),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The draggable right edge. Left and Right work on it too.
class _Resizer extends ConsumerStatefulWidget {
  const _Resizer({required this.width});
  final double width;

  @override
  ConsumerState<_Resizer> createState() => _ResizerState();
}

class _ResizerState extends ConsumerState<_Resizer> {
  bool _hover = false;
  bool _focused = false;
  bool _dragging = false;
  double _startX = 0;
  double _startWidth = 0;

  void _resize(double to) => ref.read(explorerNavWidthProvider.notifier).state =
      to.clamp(ExplorerNavPane.minWidth, ExplorerNavPane.maxWidth);

  void _reset() => _resize(ExplorerNavPane.defaultWidth);

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final by = HardwareKeyboard.instance.isShiftPressed ? 40.0 : 10.0;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _resize(widget.width - by);
      case LogicalKeyboardKey.arrowRight:
        _resize(widget.width + by);
      case LogicalKeyboardKey.home:
        _reset();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Semantics(
      label: 'Resize navigation pane',
      child: Focus(
        onFocusChange: (has) => setState(() => _focused = has),
        onKeyEvent: _onKey,
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeLeftRight,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            // From the press point, so the edge stays under the pointer.
            dragStartBehavior: DragStartBehavior.down,
            onHorizontalDragStart: (d) => setState(() {
              _dragging = true;
              _startX = d.globalPosition.dx;
              _startWidth = widget.width;
            }),
            onHorizontalDragUpdate: (d) =>
                _resize(_startWidth + d.globalPosition.dx - _startX),
            onHorizontalDragEnd: (_) => setState(() => _dragging = false),
            onHorizontalDragCancel: () => setState(() => _dragging = false),
            onDoubleTap: _reset,
            child: AnimatedContainer(
              duration: explorerHoverTime(context),
              width: 2,
              color: _hover || _focused || _dragging
                  ? c.primary
                  : c.primary.withValues(alpha: 0),
              margin: EdgeInsets.only(
                left: ExplorerSizing.of(context).touch ? Space.x4 : Space.x1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
