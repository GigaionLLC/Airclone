/// Dragging in a side bar: pins, clouds and groups to another spot, and folders
/// in between the pins. The same for every style; what it does is in
/// `side_order.dart`.
///
/// Around the whole list goes a [KitSideList], and around each row a
/// [KitSideRow], which says what is above and below it. A row in which a drop
/// means "copy into this folder" keeps its `KitPlaceDropArea`: its middle is for
/// that, and its upper and lower edge are for the gap beside it.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/cloud_folders.dart';
import '../../state/mac_bookmarks.dart';
import '../../state/side_bar_order.dart';
import '../commands/window_scope.dart';
import '../native_drag.dart' show MouseDraggable, OwnDrag;
import '../pane_drag.dart';
import 'back.dart' show KitFloats;
import 'drag.dart';
import 'finger_drag.dart';
import 'place_drop.dart';
import 'places.dart';
import 'side_order.dart';

/// In front of what: a pin or a cloud by its address, a group by its name. Null
/// is after the last one. [into] is the folder of a cloud, and empty at the top
/// and for all others.
typedef KitGap = ({SideBarList list, String? before, String into});

/// The gap in front of [places] number [at], for the rows of one list.
KitGap kitGapAt(SideBarList list, List<KitPlace> places, int at) => (
  list: list,
  before: at < places.length ? places[at].address : null,
  into: '',
);

/// Something of the side bar, or a place of a start page, on its way. Never
/// files: it can be pinned and put somewhere else, and nothing can be copied or
/// moved by it.
class KitSideDrag {
  /// All null as long as a finger only rests on it.
  KitPlace? place;
  SideBarGroup? group;

  /// A folder of clouds.
  String? folder;
}

/// How a style shows what is going on.
@immutable
class KitSideLook {
  const KitSideLook({
    required this.line,
    required this.label,
    required this.picture,
    this.inset = const EdgeInsets.symmetric(horizontal: 8),
  });

  /// The color of the line that shows where something will land.
  final Color line;

  /// How far the line stays away from the edges of the list.
  final EdgeInsets inset;

  /// Floats beside the pointer. [no]: it says why something cannot be.
  final Widget Function(String text, {required bool no}) label;

  /// Goes along with the pointer: a place of the side bar, or null for a group
  /// with that name.
  final Widget Function(KitPlace? place, String name) picture;
}

class KitSideList extends ConsumerStatefulWidget {
  const KitSideList({
    super.key,
    required this.side,
    required this.look,
    this.scroll,
    this.fingers = true,
    required this.child,
  });

  final KitSide side;
  final KitSideLook look;

  /// Goes on by itself while something is dragged near an edge.
  final ScrollController? scroll;

  /// Whether a finger can drag what it rested on. On a phone it only gets the
  /// menu, which covers the list.
  final bool fingers;
  final Widget child;

  @override
  ConsumerState<KitSideList> createState() => KitSideListState();
}

class KitSideListState extends ConsumerState<KitSideList> {
  static const _edgeOfList = 28.0;

  /// How long files that were at the edge of a row stay meant for the gap, whatever
  /// is under them next. A hand that lets go slips a little, and must not copy or
  /// move anything by that.
  static const settle = Duration(milliseconds: 250);

  final _rows = <_KitSideRowState>{};
  final _label = OverlayPortalController()..show();

  /// Tells the line to be painted again.
  final _painted = ValueNotifier(0);

  KitGap? _gap;
  String? _says;
  bool _no = false;
  Offset _at = Offset.zero;
  Object? _owner;

  KitGap? _edge;
  Timer? _settling;
  VoidCallback? _again;

  Timer? _scrolling;
  double _scrollBy = 0;
  VoidCallback? _moved;

  /// Where a drop would go now.
  @visibleForTesting
  KitGap? get aim => _gap;

  @visibleForTesting
  String? get says => _says;

  @override
  void dispose() {
    _settling?.cancel();
    _scrolling?.cancel();
    _painted.dispose();
    super.dispose();
  }

  // -- What is aimed at -------------------------------------------------------

  void _aim(
    Object owner,
    KitGap? gap,
    String? says,
    Offset at, {
    bool no = false,
  }) {
    _owner = owner;
    _painted.value++;
    if (gap == _gap && says == _says && at == _at && no == _no) return;
    setState(() {
      _gap = gap;
      _says = says;
      _no = no;
      _at = at;
    });
  }

  void _clear(Object owner) {
    if (!identical(owner, _owner)) return;
    _owner = null;
    _scrollNear(null);
    if (_gap == null && _says == null) return;
    if (!mounted) return;
    // A row can be told so while it goes away.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      _gap = _says = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _owner != null) return;
        setState(() {});
      });
      return;
    }
    setState(() => _gap = _says = null);
  }

  KitBeside? _filesOver(
    _KitSideRowState row,
    Object owner,
    PaneDragData? files,
    Offset at, {
    required bool only,
    required VoidCallback again,
  }) {
    _owner = owner;
    // Whatever they are: a place further down may take them.
    _scrollNear(at, () {
      if (OwnDrag.lookAgain()) return;
      // The system tells where its drag is when it wants to.
      _aim(owner, null, null, at);
      again();
    });
    final pins = files == null ? null : pinsAmong(files);
    final folders = pins == null
        // Not known yet counts as yes: it is looked at again when dropped.
        ? KitOutsideDrag.instance.hasFolders ?? true
        : pins.isNotEmpty;
    final gap = folders ? _gapFor(row, at, only: only) : null;
    if (gap == null) {
      if (_gap != null || _says != null) _aim(owner, null, null, at);
      return null;
    }
    _again = again;
    final side = widget.side;
    if (pins == null && bookmarksRequired) {
      _aim(owner, null, kitNoPinByDrop(side), at, no: true);
      return (files: (_, _) {}, paths: (_, _) {}, takes: false);
    }
    final many = pins != null && pins.length > 1 ? ' (${pins.length})' : '';
    _aim(owner, gap, '${side.pinTo}$many', at);
    return (
      files: (w, files) =>
          pinFolders(w.ref, pinsAmong(files), side: side, before: gap.before),
      paths: (w, paths) => _pinPaths(w, paths, side, gap.before),
      takes: true,
    );
  }

  static Future<void> _pinPaths(
    WindowScope w,
    List<String> paths,
    KitSide side,
    String? before,
  ) async {
    if (await pinPaths(w.ref, paths, side: side, before: before)) return;
    if (!w.context.mounted) return;
    ScaffoldMessenger.maybeOf(w.context)?.showSnackBar(
      const SnackBar(content: Text('Only folders can be pinned.')),
    );
  }

  /// The gap between the pins that files at [at] over [row] are meant for.
  KitGap? _gapFor(_KitSideRowState row, Offset at, {required bool only}) {
    final w = row.widget;
    bool pins(KitGap? gap) => gap?.list == SideBarList.pins;
    if (w.whole case final gap?) return _edged(gap);
    final above = pins(w.above) ? w.above : null;
    final below = pins(w.below) ? w.below : null;
    final box = row.box;
    if (box != null) {
      final y = box.globalToLocal(at).dy;
      final h = box.size.height;
      final zone = only ? h / 2 : (h / 4).clamp(6.0, 12.0);
      if (above != null && y < zone) return _edged(above);
      if (below != null && y >= h - zone) return _edged(below);
    }
    _settle();
    return _edge;
  }

  /// The files are not at a gap any more, or not over that row.
  void _settle() {
    if (_edge == null) return;
    _settling ??= Timer(settle, () {
      _settling = null;
      _edge = null;
      _again?.call();
    });
  }

  KitGap _edged(KitGap gap) {
    _settling?.cancel();
    _settling = null;
    return _edge = gap;
  }

  void _filesLeft(Object owner) {
    if (!identical(owner, _owner)) return;
    // The next row may take over within the same movement.
    _settle();
    _again = null;
    _clear(owner);
  }

  // -- Places and groups on their way -----------------------------------------

  void _over(KitSideDrag drag, Offset at) {
    _scrollNear(at, () => _over(drag, at));
    final (gap, says) = switch (drag) {
      KitSideDrag(group: final group?) => _groupGap(group, at.dy),
      KitSideDrag(folder: final folder?) => _cloudGap(
        KitSideSpot.ofFolder(ref, folder),
        at.dy,
      ),
      KitSideDrag(place: final place?) => _placeGap(place, at.dy),
      _ => (null, null),
    };
    _aim(this, gap, says, at);
  }

  (KitGap?, String?) _placeGap(KitPlace place, double y) {
    // A cloud can be a pin as well. Among the clouds it is dragged as a cloud.
    final spot = KitSideSpot.ofPlace(ref, widget.side, place);
    final own = spot?.list;
    if (own == SideBarList.pins) return (_nearest(SideBarList.pins, y), null);
    final pins = _around(
      (r) =>
          r.widget.group == SideBarGroup.pins ||
          r.widget.whole?.list == SideBarList.pins,
      near: y,
    );
    if (pins != null && y >= pins.top && y < pins.bottom) {
      final known = widget.side
          .readPins(ref)
          .any((p) => p.address == place.address);
      return (_nearest(SideBarList.pins, y), known ? null : widget.side.pinTo);
    }
    return spot == null ? (null, null) : _cloudGap(spot, y);
  }

  /// Between two clouds, or into the folder that [y] is in the middle of.
  (KitGap?, String?) _cloudGap(KitSideSpot spot, double y) {
    for (final row in _rows) {
      final into = row.widget.folder;
      final r = row.rect;
      if (into == null || r == null || y < r.top || y >= r.bottom) continue;
      final edge = into.isEmpty ? 0.0 : r.height / 4;
      if (y < r.top + edge || y >= r.bottom - edge) break;
      final KitGap gap = (list: SideBarList.clouds, before: null, into: into);
      if (!spot.canGo(gap)) {
        if (into.isEmpty) break;
        return (null, null);
      }
      return (
        gap,
        into.isEmpty
            ? 'Move out of the folder'
            : 'Move to “${cloudFolderName(into)}”',
      );
    }
    final gap = _nearest(SideBarList.clouds, y);
    if (gap == null || !spot.canGo(gap, beside: true)) return (null, null);
    // Where a folder ends is seen by nobody, so it is said.
    return (
      gap,
      gap.into == spot.folder
          ? null
          : gap.into.isEmpty
          ? 'Move out of the folder'
          : 'Move to “${cloudFolderName(gap.into)}”',
    );
  }

  /// The gap of [list] that is nearest to [y].
  KitGap? _nearest(SideBarList list, double y) {
    KitGap? nearest;
    var least = double.infinity;
    for (final row in _rows) {
      final r = row.rect;
      if (r == null) continue;
      for (final (gap, edge) in [
        (row.widget.above, r.top),
        (row.widget.below, r.bottom),
      ]) {
        final far = (y - edge).abs();
        if (gap?.list != list || far > least) continue;
        // Where two rows meet, the one that is pointed at: what is above can be in
        // a folder, and what is below not.
        if (far == least && (y < r.top || y >= r.bottom)) continue;
        least = far;
        nearest = gap;
      }
    }
    return nearest;
  }

  /// All rows that [which] says, as one. With [near] only the stretch of them
  /// that is around it: a room below the list is not next to the pins.
  Rect? _around(bool Function(_KitSideRowState) which, {double? near}) {
    Rect? all;
    for (final row in _rows) {
      if (!which(row)) continue;
      final r = row.rect;
      if (r == null) continue;
      if (near != null && row.widget.group == null) {
        if (near >= r.top && near < r.bottom) return r;
        continue;
      }
      all = all?.expandToInclude(r) ?? r;
    }
    return all;
  }

  /// The groups on screen, from the top down.
  List<(SideBarGroup, Rect)> _groups() => [
    for (final g in widget.side.groups.keys)
      if (_around((r) => r.widget.group == g) case final r?) (g, r),
  ]..sort((a, b) => a.$2.top.compareTo(b.$2.top));

  /// The gap for [moving], and in words where that is when it cannot be seen: a
  /// group can be longer than the window.
  (KitGap?, String?) _groupGap(SideBarGroup moving, double y) {
    final view = _view;
    final all = [
      for (final (g, r) in _groups())
        if (r.overlaps(view)) (g, r),
    ];
    if (all.isEmpty) return (null, null);
    KitGap gap(SideBarGroup? before) =>
        (list: SideBarList.groups, before: before?.name, into: '');
    String? where(String way, SideBarGroup beside, double edge) =>
        beside == moving || _isSeen(edge)
        ? null
        : '$way “${widget.side.nameOf(beside)}”';
    for (final (g, r) in all) {
      // Of what is on screen of it.
      if (y < r.intersect(view).center.dy) {
        return (gap(g), where('Above', g, r.top));
      }
    }
    final (last, r) = all.last;
    // There can be more of them than those that are on screen.
    final order = widget.side.readGroups(ref);
    return (
      gap(order.skip(order.indexOf(last) + 1).firstOrNull),
      where('Below', last, r.bottom),
    );
  }

  /// Where this is on the screen.
  Rect get _view => switch (context.findRenderObject()) {
    final RenderBox box when box.hasSize =>
      box.localToGlobal(Offset.zero) & box.size,
    _ => Rect.zero,
  };

  /// Whether [y] of the screen is not above or below what this shows.
  bool _isSeen(double y) => y >= _view.top && y <= _view.bottom;

  void _dropped(KitSideDrag drag) {
    final gap = _gap;
    _clear(this);
    if (gap == null) return;
    final side = widget.side;
    if (drag.group case final group?) {
      KitSideSpot.ofGroup(ref, side, group).moveBefore(gap.before);
    } else if (drag.folder case final folder?) {
      KitSideSpot.ofFolder(ref, folder).moveTo(gap);
    } else if (drag.place case final place?) {
      final spot = KitSideSpot.ofPlace(ref, side, place);
      spot != null && spot.list == gap.list
          ? spot.moveTo(gap)
          : pinFolders(ref, [pinOf(place)], side: side, before: gap.before);
    }
  }

  // -- The list ---------------------------------------------------------------

  /// Null: nothing is dragged here any more. [moved] is told when there is
  /// something else at the same spot.
  void _scrollNear(Offset? at, [VoidCallback? moved]) {
    _moved = moved;
    final scroll = widget.scroll;
    _scrollBy = 0;
    // Nothing to look for when it stops, which can be because this goes away.
    final box = at == null ? null : context.findRenderObject();
    if (at != null && scroll != null && box is RenderBox && box.hasSize) {
      final y = box.globalToLocal(at).dy;
      _scrollBy = y < _edgeOfList
          ? -5
          : y > box.size.height - _edgeOfList
          ? 5
          : 0;
    }
    if (_scrollBy == 0) {
      _scrolling?.cancel();
      _scrolling = null;
      return;
    }
    _scrolling ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (scroll == null || !scroll.hasClients) return;
      final next = (scroll.offset + _scrollBy).clamp(
        0.0,
        scroll.position.maxScrollExtent,
      );
      if (next == scroll.offset) return;
      scroll.jumpTo(next);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _painted.value++;
        _moved?.call();
      });
    });
  }

  /// Where the line is, down from the top of this.
  double? _lineAt() {
    final gap = _gap;
    final box = context.findRenderObject();
    if (gap == null || box is! RenderBox || !box.hasSize) return null;
    double? y;
    if (gap.list == SideBarList.groups) {
      final all = _groups();
      y =
          all.where((g) => g.$1.name == gap.before).firstOrNull?.$2.top ??
          all.lastOrNull?.$2.bottom;
      // Then it is said in words where that is.
      if (y == null || !_isSeen(y)) return null;
    } else {
      for (final row in _rows) {
        final r = row.rect;
        if (r == null) continue;
        if (row.widget.above == gap) {
          y = r.top;
          break;
        }
        if (row.widget.below == gap) y = r.bottom;
      }
    }
    if (y == null) return null;
    return box
        .globalToLocal(Offset(0, y))
        .dy
        .clamp(2.0, math.max(2.0, box.size.height - 2));
  }

  @override
  Widget build(BuildContext context) => _ListScope(
    list: this,
    look: widget.look,
    fingers: widget.fingers,
    child: DragTarget<KitSideDrag>(
      onMove: (d) => _over(d.data, d.offset),
      onLeave: (_) => _clear(this),
      onAcceptWithDetails: (d) => _dropped(d.data),
      builder: (_, _, _) => Stack(
        fit: StackFit.passthrough,
        children: [
          // The rows are passed over, not looked at.
          TooltipVisibility(
            visible: _gap == null && _says == null,
            child: widget.child,
          ),
          // Keyed, or one of them would be made anew when the other comes.
          if (_gap != null)
            Positioned.fill(
              key: const ValueKey('line'),
              child: IgnorePointer(
                child: CustomPaint(painter: _Line(this, widget.look)),
              ),
            ),
          // Only while it says something, and not around the rows: Flutter
          // loses track of what a screen reader reads below one of these when
          // a dialog closes.
          if (_says != null)
            Positioned(
              key: const ValueKey('label'),
              left: 0,
              top: 0,
              child: OverlayPortal(
                controller: _label,
                overlayChildBuilder: _pointerLabel,
                child: const SizedBox.shrink(),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _pointerLabel(BuildContext context) {
    final says = _says;
    final window = Overlay.of(context).context.findRenderObject();
    if (says == null || window is! RenderBox) return const SizedBox();
    return Positioned.fill(
      child: IgnorePointer(
        child: CustomSingleChildLayout(
          delegate: KitNearPointer(window.globalToLocal(_at)),
          child: _gap?.list == SideBarList.groups
              ? widget.look.picture(null, says)
              : widget.look.label(says, no: _no),
        ),
      ),
    );
  }
}

/// What to say where a folder from another program cannot be pinned by a drop:
/// the system gives the app no lasting permission with it.
String kitNoPinByDrop(KitSide side) =>
    'To pin a folder of this Mac, use ${side.addFolder}: '
    'dropping one gives no lasting permission.';

class _Line extends CustomPainter {
  _Line(this.list, this.look) : super(repaint: list._painted);
  final KitSideListState list;
  final KitSideLook look;

  @override
  void paint(Canvas canvas, Size size) {
    final y = list._lineAt();
    if (y == null) return;
    final paint = Paint()
      ..color = look.line
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    // A ring at its beginning, so that it is not taken for a line of the list.
    const r = 3.0;
    final from = look.inset.left + r;
    canvas
      ..drawCircle(Offset(from, y), r, paint)
      ..drawLine(
        Offset(from + r, y),
        Offset(size.width - look.inset.right, y),
        paint,
      );
  }

  @override
  bool shouldRepaint(_Line old) => true;
}

class _ListScope extends InheritedWidget {
  const _ListScope({
    required this.list,
    required this.look,
    required this.fingers,
    required super.child,
  });
  final KitSideListState list;
  final KitSideLook look;
  final bool fingers;

  @override
  bool updateShouldNotify(_ListScope old) =>
      old.look != look || old.fingers != fingers || old.list != list;
}

/// A row of a [KitSideList]. Without one around it, it is only its [child].
class KitSideRow extends StatefulWidget {
  const KitSideRow({
    super.key,
    this.place,
    this.heading = false,
    this.folder,
    this.group,
    this.above,
    this.below,
    this.whole,
    this.onMenu,
    required this.child,
  });

  /// What is dragged by it, and moved by the keys, when it has an order.
  final KitPlace? place;

  /// Stands for its [group] in the same way.
  final bool heading;

  /// The folder of clouds it stands for: it is dragged by it, and a cloud dropped on
  /// it goes into that folder. Empty for a heading that clouds without a folder can
  /// be dropped on.
  final String? folder;

  /// The group it belongs to; null for what is not part of one.
  final SideBarGroup? group;

  /// What is at its upper and its lower edge.
  final KitGap? above;
  final KitGap? below;

  /// Not a place: folders dropped anywhere on it are for this gap.
  final KitGap? whole;

  /// Opens its menu when a finger rests on it, unless the row does so itself.
  final void Function(Offset at)? onMenu;
  final Widget child;

  @override
  State<KitSideRow> createState() => _KitSideRowState();
}

class _KitSideRowState extends State<KitSideRow> {
  KitSideListState? _list;

  RenderBox? get box {
    final box = mounted ? context.findRenderObject() : null;
    return box is RenderBox && box.attached && box.hasSize ? box : null;
  }

  Rect? get rect => switch (box) {
    final box? => box.localToGlobal(Offset.zero) & box.size,
    null => null,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final list = context.dependOnInheritedWidgetOfExactType<_ListScope>()?.list;
    if (identical(list, _list)) return;
    _list?._rows.remove(this);
    (_list = list)?._rows.add(this);
  }

  // Not only when it is gone for good: until the frame is done it has no place on
  // the screen any more, and the line is painted by then.
  @override
  void deactivate() {
    _list?._rows.remove(this);
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _list?._rows.add(this);
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final by = kitMoveKey(e);
    final list = _list;
    if (by == null || list == null) return KeyEventResult.ignored;
    final side = list.widget.side;
    final spot = widget.heading
        ? KitSideSpot.ofGroup(list.ref, side, widget.group!)
        : (widget.folder ?? '').isNotEmpty
        ? KitSideSpot.ofFolder(list.ref, widget.folder!)
        : widget.place == null
        ? null
        : KitSideSpot.ofPlace(list.ref, side, widget.place!);
    if (spot == null) return KeyEventResult.ignored;
    spot.step(by);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final p in [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        Scrollable.ensureVisible(context, alignmentPolicy: p);
      }
    });
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    if (list == null) return widget.child;
    final scope = context.dependOnInheritedWidgetOfExactType<_ListScope>()!;
    Widget child = widget.child;
    if (widget.whole != null) {
      child = KitPlaceDropArea(
        place: null,
        label: (_) => const SizedBox(),
        child: child,
      );
    }
    child = KitBesideScope(
      over: (owner, files, at, {required only, required again}) =>
          list._filesOver(this, owner, files, at, only: only, again: again),
      left: list._filesLeft,
      child: child,
    );
    final group = widget.heading ? widget.group : null;
    final folder = group == null ? widget.folder : null;
    if (widget.place == null && group == null && folder == null) return child;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: _onKey,
      child: KitSideDraggable(
        place: widget.place,
        group: group,
        folder: folder,
        name:
            widget.place?.label ??
            list.widget.side.nameOf(group) ??
            cloudFolderName(folder ?? ''),
        picture: scope.look.picture,
        onHold: scope.fingers ? widget.onMenu : null,
        child: child,
      ),
    );
  }
}

/// Lets a place of a page, or a row of the side bar, be dragged to a spot in the
/// side bar: with a mouse at once, with a finger that rested on it when there is
/// an [onHold], which opens the menu that resting is for.
class KitSideDraggable extends StatefulWidget {
  const KitSideDraggable({
    super.key,
    this.place,
    this.group,
    this.folder,
    required this.name,
    required this.picture,
    this.onHold,
    required this.child,
  });

  final KitPlace? place;
  final SideBarGroup? group;
  final String? folder;
  final String name;
  final Widget Function(KitPlace? place, String name) picture;
  final void Function(Offset at)? onHold;
  final Widget child;

  @override
  State<KitSideDraggable> createState() => _SideDraggableState();
}

class _SideDraggableState extends State<KitSideDraggable> {
  final _drag = KitSideDrag();

  /// It floats over the window, where nothing says how texts look.
  Widget _picture() => DefaultTextStyle(
    style: _text,
    child: widget.picture(widget.place, widget.name),
  );
  TextStyle _text = const TextStyle();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _text = DefaultTextStyle.of(context).style;
  }

  @override
  Widget build(BuildContext context) =>
      KitHoldDraggable<KitSideDrag, KitSideDraggable>(
        enabled: widget.onHold != null,
        // A little before the row itself would open the menu: only one may.
        delay: kLongPressTimeout - const Duration(milliseconds: 60),
        drag: KitSideDrag.new,
        fill: (drag, held) => drag
          ..place = held?.place
          ..group = held?.group
          ..folder = held?.folder,
        onHold: (at) {
          widget.onHold?.call(at);
          return widget;
        },
        onDrag: KitFloats.instance.closeLast,
        picture: (_) => _picture(),
        child: MouseDraggable<KitSideDrag>(
          data: _drag,
          canStart: () => true,
          start: () {
            _drag
              ..place = widget.place
              ..group = widget.group
              ..folder = widget.folder;
            return true;
          },
          feedback: Transform.translate(
            offset: const Offset(12, 12),
            child: Builder(builder: (_) => _picture()),
          ),
          child: widget.child,
        ),
      );
}
