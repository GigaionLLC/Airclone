import 'dart:async';
import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/explorer_view.dart';
import '../../state/remotes_provider.dart';
import '../add_remote_dialog.dart';
import '../theme/tokens.dart';
import '../touch.dart' show textEditingHasFocus;
import 'explorer_form.dart';
import 'explorer_nav_pane_place.dart';
import 'explorer_nav_pane_row.dart';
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

/// The tile selected on This PC in a pane, for the details pane, the status bar
/// and the commands.
///
/// Each tab has its own: a new one starts without, and Back finds the place that
/// was opened from it.
final explorerPcSelectedProvider =
    NotifierProvider.family<ExplorerPcSelected, ExplorerPlace?, int>(
      ExplorerPcSelected.new,
    );

class ExplorerPcSelected extends FamilyNotifier<ExplorerPlace?, int> {
  final _byTab = Expando<ExplorerPlace>();
  late Object _tab;

  @override
  ExplorerPlace? build(int arg) {
    final pane = paneProvider(arg);
    final ctrl = ref.watch(pane.notifier);
    _tab = ref.watch(pane.select((_) => ctrl.currentTab));
    return _byTab[_tab];
  }

  void select(ExplorerPlace? place) => state = _byTab[_tab] = place;
}

/// The same while it means something: the pane is on This PC, and the place is
/// still there.
final explorerPcPickedProvider = Provider.family<ExplorerPlace?, int>((
  ref,
  pane,
) {
  final picked = ref.watch(explorerPcSelectedProvider(pane));
  if (picked == null) return null;
  final home = ref.watch(
    paneProvider(pane).select((s) => s.remote == null && !s.activeIsConsole),
  );
  if (!home) return null;
  final there =
      ref.watch(explorerPinsProvider).contains(picked) ||
      ref.watch(explorerDrivesProvider).contains(picked) ||
      (ref.watch(explorerRemotesProvider).valueOrNull?.contains(picked) ??
          false);
  return there ? picked : null;
});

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
  final ExplorerPlaceMenu? onMenu;

  /// Null shows the app's own dialog.
  final VoidCallback? onAddRemote;

  /// Null does what the label under the pointer says.
  final ExplorerPlaceDrop? onDrop;

  /// Blank space after the last tile, so it can scroll clear of what floats
  /// over the pane.
  final double bottomRoom;

  @override
  ConsumerState<ExplorerThisPc> createState() => _ExplorerThisPcState();
}

/// A tile, where it is in reading order, and how far down the page.
typedef _Spot = ({ExplorerPlace place, int row, int column, Rect at});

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
  bool _keyboard = false;
  bool _hadFocus = false;
  List<_Spot> _spots = const [];

  /// The tile clicked a moment ago; a second click on it opens it.
  ExplorerPlace? _clicked;
  Timer? _clickTimer;

  ExplorerPlace? get _selected =>
      ref.read(explorerPcSelectedProvider(widget.pane));
  set _selected(ExplorerPlace? place) =>
      ref.read(explorerPcSelectedProvider(widget.pane).notifier).select(place);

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

  void _open(ExplorerPlace p) =>
      ref.read(paneProvider(widget.pane).notifier).goTo(p.remote, p.path);

  void _press(ExplorerPlace p) {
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

  void _menu(ExplorerPlace p, Offset at) {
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

  List<ExplorerPlace> _placesOf(ExplorerPcGroup group) => switch (group) {
    ExplorerPcGroup.folders => ref.read(explorerPinsProvider),
    ExplorerPcGroup.drives => ref.read(explorerDrivesProvider),
    ExplorerPcGroup.cloud =>
      ref.read(explorerRemotesProvider).valueOrNull ?? const [],
  };

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    final keys = HardwareKeyboard.instance;
    // Group headings inside the page handle their own keys.
    if (e is KeyUpEvent ||
        !node.hasPrimaryFocus ||
        keys.isAltPressed ||
        keys.isMetaPressed ||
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
        keys.isControlPressed ? explorerOpenInTab(ref, p) : _open(p);
      }
      return KeyEventResult.handled;
    }
    if (keys.isControlPressed) return KeyEventResult.ignored;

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
      return KeyEventResult.ignored;
    }
    setState(() => _keyboard = true);
    if (to >= 0 && to < _spots.length) {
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
    final pins = ref.watch(explorerPinsProvider);
    final drives = ref.watch(explorerDrivesProvider);
    final remotes = ref.watch(explorerRemotesProvider);
    final folded = ref.watch(explorerPcFoldedProvider);
    final selected = ref.watch(explorerPcSelectedProvider(widget.pane));
    final active = ref.watch(activePaneProvider) == widget.pane;
    final ready = ref.watch(engineControllerProvider.select((e) => e.isReady));
    final scale = explorerTextScale(context);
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
          List<ExplorerPlace> places, {
          List<Widget> extra = const [],
        }) {
          final count = places.length + extra.length;
          if (count == 0) return;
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
          for (var i = 0; i < places.length; i++) {
            spots.add((
              place: places[i],
              row: row + i ~/ columns,
              column: i % columns,
              at: Rect.fromLTWH(
                _inset.left + i % columns * width,
                y + i ~/ columns * height,
                width,
                height,
              ),
            ));
          }
          if (places.isNotEmpty) row += (places.length - 1) ~/ columns + 1;
          y += ((count - 1) ~/ columns + 1) * height + _gap;
          slivers.add(
            SliverPadding(
              padding: EdgeInsets.only(
                right: room - columns * width,
                bottom: _gap,
              ),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisExtent: height,
                ),
                itemCount: count,
                itemBuilder: (context, i) => i < places.length
                    ? _tile(places[i], selected, active)
                    : extra[i - places.length],
              ),
            ),
          );
        }

        group(ExplorerPcGroup.folders, pins);
        group(ExplorerPcGroup.drives, drives);
        group(
          ExplorerPcGroup.cloud,
          remotes.valueOrNull ?? const [],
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
          ],
        );
        _spots = spots;

        return Listener(
          onPointerDown: (_) {
            _keyboard = false;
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

  Widget _tile(ExplorerPlace p, ExplorerPlace? selected, bool active) {
    final focusOn = selected ?? _spots.firstOrNull?.place;
    return ExplorerPlaceTile(
      key: ValueKey(p),
      place: p,
      selected: selected == p,
      ring: _keyboard && _focus.hasPrimaryFocus && focusOn == p,
      paneActive: active,
      onPress: () => _press(p),
      onOpen: () => _open(p),
      onNewTab: () => explorerOpenInTab(ref, p),
      onMenu: (at) => _menu(p, at),
      onDrop: widget.onDrop,
      menuButton: ExplorerSizing.of(context).touch,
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
