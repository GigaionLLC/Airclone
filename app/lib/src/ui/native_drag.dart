import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import '../state/host_platform.dart';
import 'drag_out.dart';
import 'pane_drag.dart';
import 'touch.dart';

/// Wraps [child] so the WHOLE widget can be dragged. The drag carries the in-app
/// [PaneDragData] as `localData` (read back by [NativePaneDropRegion]) AND, for
/// local files, all of the real files — so the SAME gesture can be dropped
/// in-app (copy into a folder/pane) OR onto the OS (Explorer/Finder/desktop) to
/// copy the files out.
///
/// Replaces Flutter's `Draggable`. Besides enabling OS drag-out, this fixes the
/// "list jumps to the top when you start dragging" behavior that Flutter's
/// `Draggable` exhibited inside the scrollable list.
class NativePaneDraggable extends StatelessWidget {
  const NativePaneDraggable({
    super.key,
    required this.data,
    this.picture,
    required this.child,
  });

  final PaneDragData data;

  /// Goes along beside the mouse where the app drags by itself, which without
  /// this it does not.
  final Widget Function(PaneDragData files)? picture;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Phones don't drag between panes — and DraggableWidget's long-press drag
    // recognizer would swallow the long-press that opens the context menu.
    if (dragsInApp) {
      final picture = this.picture;
      return picture == null
          ? child
          : InAppDraggable(
              canStart: () => true,
              start: () => data,
              picture: picture,
              child: child,
            );
    }
    return SystemFilesDraggable(start: () => data, child: child);
  }
}

/// Lets the system drag files, in the app and out of it.
class SystemFilesDraggable extends StatefulWidget {
  const SystemFilesDraggable({
    super.key,
    this.canStart,
    required this.start,
    this.picture,
    this.hitTestBehavior = HitTestBehavior.deferToChild,
    required this.child,
  });

  /// Whether the press going on now is on something to drag. Null: always.
  final bool Function()? canStart;

  /// Called once when a drag starts; what it carries.
  final PaneDragData? Function() start;

  /// What is under the pointer meanwhile; null shows [child].
  final Widget Function(PaneDragData files)? picture;
  final HitTestBehavior hitTestBehavior;
  final Widget child;

  @override
  State<SystemFilesDraggable> createState() => _SystemFilesDraggableState();
}

class _SystemFilesDraggableState extends State<SystemFilesDraggable> {
  /// What the drag going on now carries, and where it is on this computer.
  PaneDragData? _data;
  List<String> _paths = const [];

  @override
  Widget build(BuildContext context) => DragItemWidget(
    // Copy only, though a drop inside the app may move: another app offered a
    // move would take the files out of this folder unasked.
    allowedOperations: () => const [DropOperation.copy],
    dragItemProvider: (_) async {
      final files = widget.start();
      if (files == null || files.files.isEmpty) return null;
      final paths = await pathsToDrag(files);
      _data = files;
      _paths = paths;
      return dragItemFor(files, paths);
    },
    dragBuilder: widget.picture == null
        ? null
        : (_, _) => SnapshotSettings(
            constraintsTransform: (_) => const BoxConstraints(maxWidth: 260),
            translation: (_, at) => at + const Offset(8, 8),
            child: _data == null ? const SizedBox() : widget.picture!(_data!),
          ),
    child: DraggableWidget(
      hitTestBehavior: widget.hitTestBehavior,
      isLocationDraggable: (_) => widget.canStart?.call() ?? true,
      onDragConfiguration: (first, _) => withOtherFiles(first, _paths),
      child: widget.child,
    ),
  );
}

/// What a drag made by the app itself carries, where [dragsInApp].
class InAppDrag {
  PaneDragData? files;
}

/// Drags files with a mouse where [dragsInApp]. Fingers and pens never start
/// one: they scroll, and hold things.
class InAppDraggable extends StatefulWidget {
  const InAppDraggable({
    super.key,
    required this.canStart,
    required this.start,
    required this.picture,
    required this.child,
  });

  /// Whether the press going on now is on something to drag.
  final bool Function() canStart;

  /// Called once when a drag starts; what it carries.
  final PaneDragData? Function() start;

  /// Goes along beside the pointer.
  final Widget Function(PaneDragData files) picture;
  final Widget child;

  @override
  State<InAppDraggable> createState() => _InAppDraggableState();
}

class _InAppDraggableState extends State<InAppDraggable> {
  final _drag = InAppDrag();

  @override
  Widget build(BuildContext context) => MouseDraggable(
    data: _drag,
    // The recognizer is made once, and outlives the widget of today.
    canStart: () => widget.canStart(),
    start: () {
      final files = widget.start();
      if (files == null || files.files.isEmpty) return false;
      _drag.files = files;
      return true;
    },
    feedback: Transform.translate(
      offset: const Offset(8, 8),
      child: Builder(
        builder: (_) => switch (_drag.files) {
          final files? => widget.picture(files),
          null => const SizedBox(),
        },
      ),
    ),
    child: widget.child,
  );
}

/// A drag that the app makes by itself, for a recognizer to answer with. Esc calls
/// it off, as the system does with its own.
class OwnDrag extends Drag {
  OwnDrag._(Drag this._drag) {
    _now = this;
    // Before the window, where Esc would also close or clear something.
    FocusManager.instance.addEarlyKeyEventHandler(_onKey);
  }

  static Drag? of(Drag? drag) => drag == null ? null : OwnDrag._(drag);

  static OwnDrag? _now;

  /// Looks again at what is under the pointer, for when something moved below it.
  /// False when the app itself drags nothing now.
  static bool lookAgain() {
    final drag = _now?._drag;
    drag?.update(DragUpdateDetails(globalPosition: Offset.zero));
    return drag != null;
  }

  /// Null once it is over, though the button may still be down.
  Drag? _drag;

  Drag? _finish() {
    final drag = _drag;
    _drag = null;
    if (identical(_now, this)) _now = null;
    return drag;
  }

  void _forgetKeys() =>
      FocusManager.instance.removeEarlyKeyEventHandler(_onKey);

  KeyEventResult _onKey(KeyEvent e) {
    if (e.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    // Held down it repeats, and is still about this.
    if (e is! KeyUpEvent) {
      _finish()?.cancel();
    } else if (_drag == null) {
      _forgetKeys();
    }
    return KeyEventResult.handled;
  }

  @override
  void update(DragUpdateDetails details) => _drag?.update(details);

  @override
  void end(DragEndDetails details) {
    if (_drag == null) return;
    _forgetKeys();
    _finish()?.end(details);
  }

  @override
  void cancel() {
    if (_drag == null) return;
    _forgetKeys();
    _finish()?.cancel();
  }
}

/// Drags [data] with a mouse, inside the app only.
class MouseDraggable<T extends Object> extends Draggable<T> {
  const MouseDraggable({
    super.key,
    required T super.data,
    required this.canStart,
    required this.start,
    required super.feedback,
    required super.child,
  }) : super(
         maxSimultaneousDrags: 1,
         rootOverlay: true,
         dragAnchorStrategy: pointerDragAnchorStrategy,
       );

  final bool Function() canStart;

  /// Called once when a drag starts; false for no drag after all.
  final bool Function() start;

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) =>
      _MouseDragRecognizer(canStart)
        ..onStart = (at) => start() ? OwnDrag.of(onStart(at)) : null;
}

class _MouseDragRecognizer extends MultiDragGestureRecognizer {
  _MouseDragRecognizer(this.canStart)
    : super(
        debugOwner: null,
        supportedDevices: const {PointerDeviceKind.mouse},
      );
  final bool Function() canStart;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      super.isPointerAllowed(event) && canStart();

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) =>
      _MouseDragState(event.position, event.kind, gestureSettings);

  @override
  String get debugDescription => 'mouse drag';
}

class _MouseDragState extends MultiDragPointerState {
  _MouseDragState(super.initialPosition, super.kind, super.gestureSettings);

  /// Set once nothing else wants the pointer, which can be as soon as it is
  /// down: a click must not start a drag.
  GestureMultiDragStartCallback? _starter;

  @override
  void checkForResolutionAfterMove() {
    // Flutter's own starts after one pixel, which a click can make too.
    if (pendingDelta!.distance <= 4) return;
    final starter = _starter;
    starter == null
        ? resolve(GestureDisposition.accepted)
        : starter(initialPosition);
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) {
    _starter = starter;
    checkForResolutionAfterMove();
  }
}

/// One dropped file delivered as BYTES rather than a filesystem path.
///
/// The path route is better wherever it exists - the host hands rclone a path
/// and nothing crosses the UI - but a browser never provides one, so the Web UI
/// needs this. [bytes] may be read ONCE, and only before the callback that
/// received this returns.
class DroppedBytes {
  const DroppedBytes({required this.name, required this.bytes, this.size});

  final String name;

  /// Byte length when the platform reports one; null is common and fine.
  final int? size;

  final Stream<List<int>> bytes;
}

/// What becomes of files from another app: `paths` gets their absolute paths, and
/// `data` each file as bytes where there are none. Both are about one place, fixed
/// when the files are let go of.
typedef OsDrop = ({
  void Function(List<String> paths)? paths,
  Future<void> Function(DroppedBytes file)? data,
});

/// Wraps [child] as a drop target. Handles two kinds of drops:
/// - **In-app** drags carrying [PaneDragData] in `localData` → [onDrop].
/// - **OS files** dragged in from Explorer/Finder → [onOsDrop]. Provide this only
///   where uploads make sense (the pane / locations); omit it and OS-file drops
///   are ignored.
///
/// Since `super_native_extensions` owns native drops once any DropRegion exists,
/// OS-file drops are handled here rather than via a separate `desktop_drop`.
/// While an in-app drag hovers near the top/bottom edge, [scrollController] (if
/// given) auto-scrolls so you can reach off-screen folders — like Explorer.
class NativePaneDropRegion extends StatefulWidget {
  const NativePaneDropRegion({
    super.key,
    required this.child,
    this.onDrop,
    this.onOsDrop,
    this.accepts,
    this.scrollController,
    this.highlightColor,
    this.borderRadius,
  });

  final void Function(PaneDragData data)? onDrop;

  /// Asked once for a drop, at the moment of it.
  final OsDrop Function()? onOsDrop;

  /// Asked at every movement: whether a drop would do something here. Null: yes,
  /// always.
  final bool Function()? accepts;

  @visibleForTesting
  void Function(List<String> paths)? get onOsFiles => onOsDrop?.call().paths;
  @visibleForTesting
  Future<void> Function(DroppedBytes file)? get onOsFileData =>
      onOsDrop?.call().data;
  final ScrollController? scrollController;
  final Widget child;
  final Color? highlightColor;
  final BorderRadius? borderRadius;

  @override
  State<NativePaneDropRegion> createState() => _NativePaneDropRegionState();
}

class _NativePaneDropRegionState extends State<NativePaneDropRegion> {
  bool _over = false;
  Timer? _autoScroll;
  double _dir = 0; // -1 up, +1 down, 0 idle

  static const _edge = 52.0; // px from an edge that triggers auto-scroll
  static const _step = 14.0; // px per ~60fps tick

  void _setOver(bool v) {
    if (_over != v && mounted) setState(() => _over = v);
  }

  void _updateAutoScroll(double localDy) {
    final sc = widget.scrollController;
    if (sc == null) return;
    final h = (context.findRenderObject() as RenderBox?)?.size.height;
    if (h == null) return;
    _dir = localDy < _edge ? -1 : (localDy > h - _edge ? 1 : 0);
    if (_dir == 0) {
      _stopAutoScroll();
    } else {
      _autoScroll ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
        if (!sc.hasClients || _dir == 0) return;
        final next = (sc.offset + _dir * _step).clamp(
          0.0,
          sc.position.maxScrollExtent,
        );
        if (next != sc.offset) sc.jumpTo(next);
      });
    }
  }

  void _stopAutoScroll() {
    _autoScroll?.cancel();
    _autoScroll = null;
    _dir = 0;
  }

  @override
  void dispose() {
    _stopAutoScroll();
    super.dispose();
  }

  Future<List<String>> _readDroppedPaths(List<DropItem> items) async {
    final paths = <String>[];
    final waits = <Future<void>>[];
    for (final item in items) {
      final reader = item.dataReader;
      if (reader == null || !reader.canProvide(Formats.fileUri)) continue;
      final c = Completer<void>();
      reader.getValue<Uri>(Formats.fileUri, (uri) {
        if (uri != null) {
          try {
            paths.add(uri.toFilePath(windows: HostPlatform.isWindows));
          } catch (_) {
            /* not a file path; skip */
          }
        }
        c.complete();
      }, onError: (_) => c.complete());
      waits.add(c.future);
    }
    await Future.wait(waits);
    return paths;
  }

  /// Reads each dropped item as BYTES and hands it to [OsDrop]'s `data`.
  ///
  /// Sequential, and awaited INSIDE the `onFile` callback, because the reader
  /// contract says the stream must be requested there and may be taken only
  /// once. Passing the stream outwards to consume later yields a closed one,
  /// which would look exactly like the silent failure this replaces.
  Future<void> _readDroppedData(
    List<DropItem> items,
    Future<void> Function(DroppedBytes file) sink,
  ) async {
    for (final item in items) {
      final reader = item.dataReader;
      if (reader == null) continue;
      final done = Completer<void>();
      reader.getFile(
        null,
        (file) async {
          try {
            await sink(
              DroppedBytes(
                name:
                    file.fileName ?? await reader.getSuggestedName() ?? 'file',
                size: file.fileSize,
                bytes: file.getStream(),
              ),
            );
          } finally {
            if (!done.isCompleted) done.complete();
          }
        },
        onError: (_) {
          if (!done.isCompleted) done.complete();
        },
      );
      await done.future;
    }
  }

  @override
  Widget build(BuildContext context) {
    // No drag of the system can start on touch (see NativePaneDraggable), so its
    // drop machinery is dead weight there. A mouse can drag inside the app.
    if (dragsInApp) {
      return DragTarget<InAppDrag>(
        onWillAcceptWithDetails: (_) {
          if (widget.onDrop == null) return false;
          _setOver(true);
          return true;
        },
        onMove: (d) {
          final box = context.findRenderObject()! as RenderBox;
          _updateAutoScroll(box.globalToLocal(d.offset).dy);
        },
        onLeave: (_) {
          _setOver(false);
          _stopAutoScroll();
        },
        onAcceptWithDetails: (d) {
          _setOver(false);
          _stopAutoScroll();
          if (d.data.files case final files?) widget.onDrop?.call(files);
        },
        builder: (_, _, _) => _highlighted(),
      );
    }
    return DropRegion(
      formats: widget.onOsDrop != null
          ? const [Formats.plainText, Formats.fileUri]
          : const [Formats.plainText],
      hitTestBehavior: HitTestBehavior.opaque,
      onDropOver: (event) {
        if (widget.accepts?.call() == false) return DropOperation.none;
        if (isOwnDrag(event.session)) {
          if (widget.onDrop == null) return DropOperation.none;
          _updateAutoScroll(event.position.local.dy);
          return DropOperation.copy;
        }
        // OS files (no in-app localData): accept only where uploads happen.
        // BOTH routes count. Promising copy when only the PATH route exists is
        // what made a browser drop vanish: the badge said it would work, the
        // format was never provided, and nothing happened.
        return widget.onOsDrop != null
            ? DropOperation.copy
            : DropOperation.none;
      },
      onDropEnter: (_) => _setOver(true),
      onDropLeave: (_) {
        _setOver(false);
        _stopAutoScroll();
      },
      onPerformDrop: (event) async {
        _setOver(false);
        _stopAutoScroll();
        final items = event.session.items;
        if (items.isEmpty) return;
        // A drag of the app has the real files as well. Not to be read here:
        // they are what it carries anyway.
        if (ownDragIn(event.session) case final own?) {
          widget.onDrop?.call(own);
          return;
        }
        // Asked now, not when this was drawn, which can be a movement ago, and not
        // later: while the files are read this can be about another folder, or
        // gone.
        final to = widget.onOsDrop?.call();
        final toPaths = to?.paths;
        final toData = to?.data;
        // PATHS FIRST wherever they exist: the host then has rclone copy the
        // file itself and no bytes travel through the UI at all.
        if (toPaths != null) {
          final paths = await _readDroppedPaths(items);
          if (paths.isNotEmpty) return toPaths(paths);
        }
        // Nothing gave up a path. In a BROWSER nothing ever will - a page is
        // handed a File object and deliberately never the local path behind it -
        // so the Web UI reached exactly here on every drop and silently did
        // nothing, having already shown a copy badge. Read the bytes instead.
        if (toData != null) await _readDroppedData(items, toData);
      },
      child: _highlighted(),
    );
  }

  Widget _highlighted() => Stack(
    children: [
      widget.child,
      // Transparent is no highlight. With an opacity it would be a black veil.
      if (_over && widget.highlightColor?.a != 0)
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color:
                    (widget.highlightColor ??
                            Theme.of(context).colorScheme.primary)
                        .withValues(alpha: 0.12),
                borderRadius: widget.borderRadius,
              ),
            ),
          ),
        ),
    ],
  );
}
