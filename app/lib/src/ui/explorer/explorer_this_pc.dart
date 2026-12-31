import 'dart:async';
import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/quick/quick_connections.dart';
import '../quick_connect_dialog.dart';
import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/explorer_view.dart';
import '../../state/remotes_provider.dart';
import '../../state/type_to_find.dart';
import '../add_remote_dialog.dart';
import '../commands/primary_key.dart';
import '../layout_kit/home_pick.dart';
import '../layout_kit/places.dart';
import '../layout_kit/side_list.dart';
import '../layout_kit/text_size.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart';
import '../touch.dart' show textEditingHasFocus;
import 'explorer_file_area_touch.dart' show ExplorerItemCorner;
import 'explorer_form.dart';
import 'explorer_nav_pane_row.dart';
import 'explorer_side.dart';
import 'explorer_style.dart';
import 'explorer_this_pc_tile.dart';

enum ExplorerPcGroup {
  folders('Folders'),
  drives('Devices and drives'),
  cloud('Cloud');

  const ExplorerPcGroup(this.title);
  final String title;
}

/// Groups folded away on This PC, so they stay so after opening a place.
final explorerPcFoldedProvider = StateProvider<Set<ExplorerPcGroup>>(
  (_) => const {},
);

/// What a pane shows on Home: folders, disks and remotes as tiles.
class ExplorerThisPc extends ConsumerStatefulWidget {
  const ExplorerThisPc({
    super.key,
    required this.pane,
    this.onMenu,
    this.onAddRemote,
    this.onDrop,
    this.bottomRoom = 0,
  });

  /// 0 left, 1 right.
  final int pane;

  /// Right-click on a tile, or the menu key.
  final KitPlaceMenu? onMenu;

  /// Null shows the app's own dialog.
  final VoidCallback? onAddRemote;

  /// Null does what the label under the pointer says.
  final KitPlaceDrop? onDrop;

  /// Blank space after the last tile, so it can scroll clear of what floats
  /// over the pane.
  final double bottomRoom;

  @override
  ConsumerState<ExplorerThisPc> createState() => _ExplorerThisPcState();
}

/// A tile, where it is in reading order, and how far down the page.
typedef _Spot = ({KitPlace place, int row, int column, Rect at});

class _ExplorerThisPcState extends ConsumerState<ExplorerThisPc> {
  /// How wide a tile is. Large text widens it, so that "120 GB free of 1.0 TB"
  /// still fits beside the icon.
  static double _pitchAt(double scale) => max(254, 90 + 150 * scale);

  /// Where the tiles share the whole width, they get no wider than this.
  static const _widest = 380.0;
  static const _gap = Space.x2;
  static const _inset = EdgeInsets.fromLTRB(
    Space.x3,
    Space.x1,
    Space.x3,
    Space.x4,
  );

  late final _focus = FocusNode(debugLabel: 'This PC')
    ..addListener(_focusMoved);
  final _scroll = ScrollController();
  final _typing = TypeToFind();
  bool _keyboard = false;
  bool _hadFocus = false;
  List<_Spot> _spots = const [];
  late final _names = OverflowNameSizer(onFonts: () => setState(() {}));

  /// The tile clicked a moment ago; a second click on it opens it.
  KitPlace? _clicked;
  Timer? _clickTimer;

  KitPlace? get _selected => ref.read(homeSelectedProvider(widget.pane));
  set _selected(KitPlace? place) =>
      ref.read(homeSelectedProvider(widget.pane).notifier).select(place);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _takeFocus();
    });
  }

  /// For the active pane, unless a text box or a dialog is in use.
  void _takeFocus() {
    if (ref.read(activePaneProvider) != widget.pane || textEditingHasFocus()) {
      return;
    }
    if (ModalRoute.of(context)?.isCurrent ?? true) _focus.requestFocus();
  }

  @override
  void dispose() {
    _clickTimer?.cancel();
    _names.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _focusMoved() {
    final has = _focus.hasPrimaryFocus;
    final gained = has && !_hadFocus;
    setState(() {
      if (has != _hadFocus) _keyboard = has && explorerTabbing();
      _hadFocus = has;
    });
    // Reached with Tab: the rest of the window must follow this pane.
    if (gained) _activate();
  }

  void _activate() {
    if (ref.read(activePaneProvider) != widget.pane) {
      ref.read(activePaneProvider.notifier).state = widget.pane;
    }
  }

  void _open(KitPlace p) =>
      ref.read(paneProvider(widget.pane).notifier).goTo(p.remote, p.path);

  void _press(KitPlace p) {
    _clickTimer?.cancel();
    if (_clicked == p) {
      _clicked = null;
      return _open(p);
    }
    _clicked = p;
    _clickTimer = Timer(
      const Duration(milliseconds: 500),
      () => _clicked = null,
    );
    _selected = p;
  }

  void _menu(KitPlace p, Offset at) {
    _selected = p;
    widget.onMenu?.call(p, at);
  }

  void _fold(ExplorerPcGroup group, bool? fold) {
    final folded = ref.read(explorerPcFoldedProvider);
    final folding = fold ?? !folded.contains(group);
    ref.read(explorerPcFoldedProvider.notifier).state = folding
        ? {...folded, group}
        : folded.difference({group});
    if (folding && _placesOf(group).contains(_selected)) _selected = null;
  }

  List<KitPlace> _placesOf(ExplorerPcGroup group) => switch (group) {
    ExplorerPcGroup.folders => ref.read(pinnedPlacesProvider),
    ExplorerPcGroup.drives => ref.read(drivePlacesProvider),
    ExplorerPcGroup.cloud =>
      ref.read(remotePlacesProvider).valueOrNull ?? const [],
  };

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    final keys = HardwareKeyboard.instance;
    // Group headings inside the page handle their own keys.
    if (e is KeyUpEvent ||
        !node.hasPrimaryFocus ||
        keys.isAltPressed ||
        keys.isMetaPressed && !isAppleKeys ||
        _spots.isEmpty) {
      return KeyEventResult.ignored;
    }
    final at = _spots.indexWhere((t) => t.place == _selected);
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (at < 0) return KeyEventResult.ignored;
      final p = _spots[at].place;
      if (e is KeyDownEvent) {
        primaryOrCtrlPressed() ? openPlaceInTab(ref, p) : _open(p);
      }
      return KeyEventResult.handled;
    }
    if (primaryOrCtrlPressed()) return KeyEventResult.ignored;

    // Same column one row away, or the last tile of a shorter row.
    int vertical(int by) {
      final from = _spots[at];
      return _spots.lastIndexWhere(
        (t) => t.row == from.row + by && t.column <= from.column,
      );
    }

    final int to;
    if (key == LogicalKeyboardKey.home) {
      to = 0;
    } else if (key == LogicalKeyboardKey.end) {
      to = _spots.length - 1;
    } else if (key == LogicalKeyboardKey.arrowRight) {
      to = at + 1;
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      to = at < 0 ? 0 : at - 1;
    } else if (key == LogicalKeyboardKey.arrowDown) {
      to = at < 0 ? 0 : vertical(1);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      to = at < 0 ? 0 : vertical(-1);
    } else if (key == LogicalKeyboardKey.escape && at >= 0) {
      _selected = null;
      return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.contextMenu ||
        (key == LogicalKeyboardKey.f10 && keys.isShiftPressed)) {
      if (at < 0) return KeyEventResult.ignored;
      final box = context.findRenderObject()! as RenderBox;
      final center = _spots[at].at.center.translate(0, -_scroll.offset);
      _menu(_spots[at].place, box.localToGlobal(center));
      return KeyEventResult.handled;
    } else {
      return _type(e, at);
    }
    _typing.reset();
    setState(() => _keyboard = true);
    if (to >= 0 && to < _spots.length) {
      _selected = _spots[to].place;
      _reveal(_spots[to]);
    }
    return KeyEventResult.handled;
  }

  /// Goes to the next place whose name starts with what is typed.
  KeyEventResult _type(KeyEvent e, int at) {
    final current = at < 0 ? null : at;
    String nameAt(int i) => _spots[i].place.label;
    final TypeToFindResult? found;
    if (e.logicalKey == LogicalKeyboardKey.backspace) {
      if (!_typing.isActive) return KeyEventResult.ignored;
      found = _typing.backspace(
        count: _spots.length,
        nameAt: nameAt,
        current: current,
      );
    } else {
      found = _typing.type(
        e.character ?? '',
        count: _spots.length,
        nameAt: nameAt,
        current: current,
      );
      if (found == null) return KeyEventResult.ignored;
    }
    if (found?.index case final to?) {
      setState(() => _keyboard = true);
      _selected = _spots[to].place;
      _reveal(_spots[to]);
    }
    return KeyEventResult.handled;
  }

  void _reveal(_Spot spot) {
    final view = _scroll.position;
    // The first row brings its heading with it.
    final top = spot.row == 0 ? 0.0 : spot.at.top;
    if (top < view.pixels) {
      _scroll.jumpTo(top);
    } else if (spot.at.bottom > view.pixels + view.viewportDimension) {
      _scroll.jumpTo(
        min(spot.at.bottom - view.viewportDimension, view.maxScrollExtent),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(explorerFileAskProvider(widget.pane), (_, ask) {
      if (ask != null && ask.$1 != ExplorerFileAsk.rename) {
        _focus.requestFocus();
      }
    });
    final filter = ref.watch(paneProvider(widget.pane).select((s) => s.filter));
    List<KitPlace> shown(List<KitPlace> places) => filter.trim().isEmpty
        ? places
        : [
            for (final p in places)
              if (matchesName(p.label, filter)) p,
          ];
    final pins = shown(ref.watch(pinnedPlacesProvider));
    final drives = shown(ref.watch(drivePlacesProvider));
    final remotes = ref.watch(remotePlacesProvider);
    final folded = ref.watch(explorerPcFoldedProvider);
    final selected = ref.watch(homeSelectedProvider(widget.pane));
    final active = ref.watch(activePaneProvider) == widget.pane;
    final ready = ref.watch(engineControllerProvider.select((e) => e.isReady));
    final scale = textScaleOf(context);
    final pitch = _pitchAt(scale);

    return LayoutBuilder(
      builder: (context, box) {
        final room = max(0.0, box.maxWidth - _inset.horizontal);
        final columns = max(1, room ~/ pitch);
        final sizing = ExplorerSizing.of(context);
        final width = sizing.touch
            ? min(room / columns, max(_widest, pitch))
            : min(pitch, room);
        final header = max(sizing.columnTitles, 32 * scale);
        final spots = <_Spot>[];
        final slivers = <Widget>[];
        var y = _inset.top;
        var row = 0;

        void group(
          ExplorerPcGroup group,
          List<KitPlace> places, {
          List<Widget> extra = const [],
        }) {
          if (places.isEmpty && extra.isEmpty) return;
          final open = !folded.contains(group);
          slivers.add(
            SliverToBoxAdapter(
              child: SizedBox(
                height: header,
                child: _GroupHeader(
                  title: group.title,
                  folded: !open,
                  onToggle: (fold) => _fold(group, fold),
                  onDown: _focus.requestFocus,
                ),
              ),
            ),
          );
          y += header;
          if (!open) return;
          // Remotes have one more line of text than disks.
          final height = (group == ExplorerPcGroup.cloud ? 76.0 : 62.0) * scale;
          final tiles = ExplorerTileRows(
            context,
            _names,
            places: places,
            extra: extra,
            columns: columns,
            width: width,
            height: height,
            beside: sizing.touch ? ExplorerItemCorner.width : 0,
          );
          for (var i = 0; i < places.length; i++) {
            spots.add((
              place: places[i],
              row: row + i ~/ columns,
              column: i % columns,
              at: Rect.fromLTWH(
                _inset.left + i % columns * width,
                y + tiles.topOf(i),
                width,
                tiles.heightOf(i),
              ),
            ));
          }
          if (places.isNotEmpty) row += (places.length - 1) ~/ columns + 1;
          y += tiles.height + _gap;
          slivers.add(
            SliverPadding(
              padding: EdgeInsets.only(
                right: room - columns * width,
                bottom: _gap,
              ),
              sliver: tiles.sliver((p) => _tile(p, selected, active)),
            ),
          );
        }

        group(ExplorerPcGroup.folders, pins);
        group(ExplorerPcGroup.drives, drives);
        group(
          ExplorerPcGroup.cloud,
          shown(remotes.valueOrNull ?? const []),
          extra: [
            if (remotes.hasError && !remotes.isLoading)
              Tooltip(
                message: '${remotes.error}',
                child: ExplorerActionTile(
                  icon: FluentIcons.arrow_clockwise_24_regular,
                  label: 'Could not load. Retry',
                  onTap: () => ref.invalidate(remotesProvider),
                ),
              ),
            ExplorerActionTile.add(
              onTap: ready
                  ? widget.onAddRemote ?? () => showAddRemoteDialog(context)
                  : null,
            ),
            if (ref.watch(quickConnectAllowedProvider))
              ExplorerActionTile(
                icon: FluentIcons.flash_24_regular,
                label: 'Quick Connect',
                onTap: ready ? () => showQuickConnect(context) : null,
              ),
          ],
        );
        // Below the last group, so that no tile moves.
        if (ref.watch(cloudsNoteProvider) case final note?
            when !folded.contains(ExplorerPcGroup.cloud)) {
          slivers.add(
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.x2),
                child: Text(
                  note,
                  style: TextStyle(
                    color: ExplorerStyle.of(context).c.textMuted,
                  ),
                ),
              ),
            ),
          );
        }
        _spots = spots;
        _names.sweep();

        return Listener(
          onPointerDown: (_) {
            _keyboard = false;
            _typing.reset();
            _focus.requestFocus();
            _activate();
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: () => _selected = null,
            child: Focus(
              focusNode: _focus,
              onKeyEvent: _onKey,
              child: CustomScrollView(
                controller: _scroll,
                slivers: [
                  SliverPadding(
                    padding: _inset.copyWith(
                      bottom: _inset.bottom + widget.bottomRoom,
                    ),
                    sliver: SliverMainAxisGroup(slivers: slivers),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _tile(KitPlace p, KitPlace? selected, bool active) {
    final focusOn = selected ?? _spots.firstOrNull?.place;
    return KitSideDraggable(
      place: p,
      name: p.label,
      picture: explorerSidePicture,
      onHold: (at) => _menu(p, at),
      child: ExplorerPlaceTile(
        key: ValueKey(p),
        place: p,
        selected: selected == p,
        ring: _keyboard && _focus.hasPrimaryFocus && focusOn == p,
        paneActive: active,
        onPress: () => _press(p),
        onOpen: () => _open(p),
        onNewTab: () => openPlaceInTab(ref, p),
        onMenu: (at) => _menu(p, at),
        onDrop: widget.onDrop,
        menuButton: ExplorerSizing.of(context).touch,
      ),
    );
  }
}

class _GroupHeader extends StatefulWidget {
  const _GroupHeader({
    required this.title,
    required this.folded,
    required this.onToggle,
    required this.onDown,
  });

  final String title;
  final bool folded;

  /// Null toggles; true folds; false unfolds.
  final ValueChanged<bool?> onToggle;
  final VoidCallback onDown;

  @override
  State<_GroupHeader> createState() => _GroupHeaderState();
}

class _GroupHeaderState extends State<_GroupHeader> {
  bool _hover = false;
  bool _focused = false;

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent || HardwareKeyboard.instance.isAltPressed) {
      return KeyEventResult.ignored;
    }
    switch (e.logicalKey) {
      case LogicalKeyboardKey.enter ||
          LogicalKeyboardKey.numpadEnter ||
          LogicalKeyboardKey.space:
        widget.onToggle(null);
      case LogicalKeyboardKey.arrowLeft:
        widget.onToggle(true);
      case LogicalKeyboardKey.arrowRight:
        widget.onToggle(false);
      case LogicalKeyboardKey.arrowDown:
        widget.onDown();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    return Semantics(
      button: true,
      expanded: !widget.folded,
      child: Focus(
        onKeyEvent: _onKey,
        onFocusChange: (has) => setState(() => _focused = has),
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onToggle(null),
            child: AnimatedContainer(
              duration: explorerHoverTime(context),
              padding: const EdgeInsets.symmetric(horizontal: Space.x1),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(Radii.sm),
                color: _hover ? s.itemHover : s.itemHover.withValues(alpha: 0),
              ),
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(Radii.sm),
                border: _focused
                    ? Border.all(color: s.c.text, width: 1.5)
                    : null,
              ),
              child: Row(
                children: [
                  Icon(
                    widget.folded
                        ? FluentIcons.chevron_right_12_regular
                        : FluentIcons.chevron_down_12_regular,
                    size: 12,
                    color: s.c.textMuted,
                  ),
                  const SizedBox(width: Space.x2),
                  Expanded(
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: s.c.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
