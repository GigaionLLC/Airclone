import 'dart:math' as math;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import '../../rclone/models/remote.dart';
import '../../state/host_platform.dart';
import '../native_drag.dart';
import '../pane_drag.dart';
import '../theme/tokens.dart';
import '../touch.dart';
import 'explorer_file_area_keys.dart';
import 'explorer_icons.dart';
import 'explorer_nav_pane_place.dart';
import 'explorer_style.dart';

/// Whether dropping [files] on [to] moves them: only within one remote that can
/// move on its own side ([movesItself]), because any other move is a download,
/// an upload and a delete. Ctrl always copies and Shift always moves.
bool explorerDropMoves(
  PaneDragData files,
  Remote to, {
  required bool movesItself,
  required ({bool ctrl, bool shift}) keys,
}) => !keys.ctrl && (keys.shift || files.remote == to && movesItself);

/// Where a drop would go right now, and what it would do.
@immutable
class ExplorerDropTarget {
  const ExplorerDropTarget({
    required this.remote,
    required this.path,
    required this.moves,
    this.item,
  });

  final Remote remote;
  final String path;
  final bool moves;

  /// The folder on screen that takes it, or null for the open folder.
  final String? item;

  String get label {
    final place = path.isEmpty ? remote.name : path.split('/').last;
    return '${moves ? 'Move' : 'Copy'} to $place';
  }

  @override
  bool operator ==(Object other) =>
      other is ExplorerDropTarget &&
      other.remote == remote &&
      other.path == path &&
      other.moves == moves &&
      other.item == item;

  @override
  int get hashCode => Object.hash(remote, path, moves, item);
}

/// What letting go of [files] over [to] would do, or null for nothing. Files
/// from another app are null here, and are always copied.
ExplorerDropTarget? explorerDropTarget(
  PaneDragData? files,
  ExplorerPlace to, {
  required bool Function() movesItself,
  String? item,
}) {
  if (files != null && !explorerCanDrop(files, to)) return null;
  return ExplorerDropTarget(
    remote: to.remote,
    path: to.path,
    item: item,
    moves:
        files != null &&
        explorerDropMoves(
          files,
          to.remote,
          movesItself: files.remote == to.remote && movesItself(),
          keys: dragModifiers(),
        ),
  );
}

/// What a drag carries, read once per drag: it can be thousands of files.
class ExplorerDragReader {
  Object? _session;
  PaneDragData? _files;

  /// Null for files from another app.
  PaneDragData? read(DropSession session) {
    if (!identical(_session, session)) {
      _session = session;
      final own = session.items.firstOrNull?.localData;
      _files = own is Map
          ? PaneDragData.fromJson(Map<String, dynamic>.from(own))
          : null;
    }
    return _files;
  }

  void forget() => _session = _files = null;
}

/// Tells where a drag over [child] is, whoever carries it: the system, or the app
/// itself where [dragsInApp]. It takes no drops.
class ExplorerDragWatch extends StatefulWidget {
  const ExplorerDragWatch({
    super.key,
    required this.onOver,
    required this.onLeft,
    required this.child,
  });

  /// [files] is null for files from another app.
  final void Function(PaneDragData? files, Offset local, Offset global) onOver;
  final VoidCallback onLeft;
  final Widget child;

  @override
  State<ExplorerDragWatch> createState() => _ExplorerDragWatchState();
}

class _ExplorerDragWatchState extends State<ExplorerDragWatch> {
  final _drag = ExplorerDragReader();

  @override
  Widget build(BuildContext context) => dragsInApp
      ? DragTarget<InAppDrag>(
          // The drop goes to what is around this.
          onWillAcceptWithDetails: (_) => false,
          onMove: (d) {
            final box = context.findRenderObject()! as RenderBox;
            widget.onOver(d.data.files, box.globalToLocal(d.offset), d.offset);
          },
          onLeave: (_) => widget.onLeft(),
          builder: (_, _, _) => widget.child,
        )
      : DropMonitor(
          formats: const [Formats.plainText, Formats.fileUri],
          hitTestBehavior: HitTestBehavior.opaque,
          onDropOver: (e) => e.isInside
              ? widget.onOver(
                  _drag.read(e.session),
                  e.position.local,
                  e.position.global,
                )
              : widget.onLeft(),
          onDropLeave: (_) => widget.onLeft(),
          onDropEnded: (_) {
            _drag.forget();
            widget.onLeft();
          },
          child: widget.child,
        );
}

/// Reports a drag over [child] with its position. It takes no drops itself: that
/// is the pane's `NativePaneDropRegion`, which asks for the target the last
/// report gave.
class ExplorerDropMonitor extends StatefulWidget {
  const ExplorerDropMonitor({
    super.key,
    required this.remote,
    required this.path,
    required this.movesItself,
    required this.folderAt,
    required this.onOver,
    required this.child,
  });

  final Remote remote;

  /// The open folder.
  final String path;

  /// Whether [remote] can move files on its own side.
  final bool movesItself;

  /// The folder at a position: its id on screen, and its path in [remote].
  final ({String id, String path})? Function(Offset at) folderAt;

  /// The target now, or null when a drop would do nothing, and where the
  /// pointer is, or null when it is not over this pane.
  final void Function(ExplorerDropTarget? target, Offset? at) onOver;
  final Widget child;

  @override
  State<ExplorerDropMonitor> createState() => ExplorerDropMonitorState();
}

class ExplorerDropMonitorState extends State<ExplorerDropMonitor> {
  /// A drag of [files], or of files from another app when null, is at [at].
  @visibleForTesting
  void over(PaneDragData? files, Offset at) =>
      widget.onOver(_targetAt(files, at), at);

  ExplorerDropTarget? _targetAt(PaneDragData? files, Offset at) {
    final folder = widget.folderAt(at);
    return explorerDropTarget(
      files,
      ExplorerPlace(
        kind: ExplorerPlaceKind.folder,
        remote: widget.remote,
        path: folder?.path ?? widget.path,
        label: '',
      ),
      item: folder?.id,
      movesItself: () => widget.movesItself,
    );
  }

  @override
  Widget build(BuildContext context) => ExplorerDragWatch(
    onOver: (files, at, _) => over(files, at),
    onLeft: () => widget.onOver(null, null),
    child: widget.child,
  );
}

/// Puts a drop label below and beside the pointer, always inside its area.
class ExplorerNearPointer extends SingleChildLayoutDelegate {
  const ExplorerNearPointer(this.at);
  final Offset at;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: math.min(320, constraints.maxWidth));

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    (at.dx + 14).clamp(0, math.max(0, size.width - childSize.width)),
    (at.dy + 58).clamp(0, math.max(0, size.height - childSize.height)),
  );

  @override
  bool shouldRelayout(ExplorerNearPointer old) => old.at != at;
}

/// One drag source around the whole view, so thousands of items need none of
/// their own. The drag is the one every pane makes (`NativePaneDraggable`): the
/// app's own payload, and for a local file a real file for other apps.
class ExplorerFilesDraggable extends StatefulWidget {
  const ExplorerFilesDraggable({
    super.key,
    required this.canStart,
    required this.start,
    required this.child,
  });

  /// Whether the press going on now is on something to drag.
  final bool Function() canStart;

  /// Called once when a drag starts; what it carries.
  final PaneDragData? Function() start;
  final Widget child;

  @override
  State<ExplorerFilesDraggable> createState() => _ExplorerFilesDraggableState();
}

class _ExplorerFilesDraggableState extends State<ExplorerFilesDraggable> {
  /// What the drag going on now carries.
  PaneDragData? _data;

  @override
  Widget build(BuildContext context) {
    if (dragsInApp) {
      return InAppDraggable(
        canStart: widget.canStart,
        start: widget.start,
        picture: ExplorerDragPicture.new,
        child: widget.child,
      );
    }
    return DragItemWidget(
      // Copy only, though a drop inside the app may move: another app offered a
      // move would take the files out of this folder unasked.
      allowedOperations: () => const [DropOperation.copy],
      dragItemProvider: (_) {
        final files = _data = widget.start();
        return files == null || files.files.isEmpty ? null : _itemFor(files);
      },
      dragBuilder: (context, _) => SnapshotSettings(
        constraintsTransform: (_) => const BoxConstraints(maxWidth: 260),
        translation: (_, at) => at + const Offset(8, 8),
        child: _data == null ? const SizedBox() : ExplorerDragPicture(_data!),
      ),
      child: DraggableWidget(
        hitTestBehavior: HitTestBehavior.opaque,
        isLocationDraggable: (_) => widget.canStart(),
        child: widget.child,
      ),
    );
  }

  static DragItem _itemFor(PaneDragData data) {
    final first = data.files.first;
    final item = DragItem(
      localData: data.toJson(),
      suggestedName: data.files.length == 1 ? first.name : null,
    );
    // Marks the drag as the app's own; see NativePaneDropRegion.
    item.add(Formats.plainText(data.files.map((f) => f.name).join('\n')));
    if (data.remote.isLocal) {
      final os = '${data.remote.fs}${joinPath(data.parentPath, first.name)}';
      final windows = HostPlatform.isWindows;
      item.add(
        Formats.fileUri(
          Uri.file(windows ? os.replaceAll('/', r'\') : os, windows: windows),
        ),
      );
    }
    return item;
  }
}

/// Under the pointer while dragging: the first item, and how many there are.
class ExplorerDragPicture extends StatelessWidget {
  const ExplorerDragPicture(this.data, {super.key});
  final PaneDragData data;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final count = data.files.length;
    return SizedBox(
      width: 60,
      height: 48,
      child: Stack(
        children: [
          Opacity(
            opacity: .8,
            child: ExplorerFileIcon(file: data.files.first, size: 44),
          ),
          if (count > 1)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                constraints: BoxConstraints(
                  minWidth: math.max(18, 8.0 * '$count'.length + 8),
                ),
                height: 18,
                alignment: Alignment.center,
                color: c.primary,
                child: Text(
                  '$count',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(fontSize: 11, color: c.onPrimary),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Says what letting go would do.
class ExplorerDropLabel extends StatelessWidget {
  const ExplorerDropLabel(this.target, {super.key});
  final ExplorerDropTarget target;

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: s.flyout,
        border: Border.all(color: s.c.borderStrong),
        borderRadius: BorderRadius.circular(Radii.sm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            target.moves
                ? FluentIcons.arrow_right_16_regular
                : FluentIcons.add_16_regular,
            size: 12,
            color: s.c.primary,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              target.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: s.c.text),
            ),
          ),
        ],
      ),
    );
  }
}
