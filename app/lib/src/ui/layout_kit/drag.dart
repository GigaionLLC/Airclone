import 'dart:async';
import '../../state/display_name.dart';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:super_clipboard/super_clipboard.dart' show DataReader;
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import '../../rclone/models/remote.dart';
import '../../state/host_platform.dart';
import '../../state/local_locations.dart' show fsRoot;
import '../../state/same_disk.dart';
import '../drag_out.dart';
import '../native_drag.dart';
import '../overflow_name.dart';
import '../pane_drag.dart';
import '../theme/tokens.dart';
import '../touch.dart';
import 'drag_keys.dart';
import 'places.dart';

/// Whether dropping [files] on [to] moves them: only within one remote that can
/// move on its own side ([movesItself]), because any other move is a download,
/// an upload and a delete, or between two folders of this computer on one disk
/// ([sameDisk]; see [onSameDisk]). Ctrl always copies and Shift always moves; on
/// a Mac Option and Command do.
bool dropMoves(
  PaneDragData files,
  Remote to, {
  required bool movesItself,
  required ({bool ctrl, bool shift}) keys,
  bool sameDisk = false,
}) =>
    !keys.ctrl && (keys.shift || (files.remote == to ? movesItself : sameDisk));

/// Whether [files] and [to] are surely on one disk of this computer, though they
/// were opened as different places: Documents, a pin, a drive. The answer can
/// change a moment later: see [SameDisk].
bool onSameDisk(WidgetRef ref, PaneDragData files, KitPlace to) {
  final from = files.remote;
  // Within one place [dropMoves] does not ask for this.
  if (!from.isLocal || !to.remote.isLocal || from == to.remote) return false;
  String full(Remote remote, String path) => '${fsRoot(remote.fs)}$path';
  return ref
      .read(sameDiskProvider)
      .isOne(
        files,
        () => (
          folders: [for (final g in files.folders) full(from, g.parentPath)],
          // A folder can be another disk itself, or a link to one.
          dragged: [
            for (final g in files.folders)
              for (final f in g.files)
                if (f.isDir) full(from, joinPath(g.parentPath, f.name)),
          ],
        ),
        full(to.remote, to.path),
      );
}

/// Where a drop would go right now, and what it would do.
@immutable
class KitDropTarget {
  const KitDropTarget({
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
    return '${moves ? 'Move' : 'Copy'} to ${displayName(place)}';
  }

  @override
  bool operator ==(Object other) =>
      other is KitDropTarget &&
      other.remote == remote &&
      other.path == path &&
      other.moves == moves &&
      other.item == item;

  @override
  int get hashCode => Object.hash(remote, path, moves, item);
}

/// What letting go of [files] over [to] would do, or null for nothing. Files
/// from another app are null here, and are always copied.
KitDropTarget? dropTargetFor(
  PaneDragData? files,
  KitPlace to, {
  required bool Function() movesItself,
  required bool Function(PaneDragData files) sameDisk,
  String? item,
}) {
  final keys = dragModifiers();
  if (files != null && !canDropOn(files, to, copies: keys.ctrl)) return null;
  return KitDropTarget(
    remote: to.remote,
    path: to.path,
    item: item,
    moves:
        files != null &&
        dropMoves(
          files,
          to.remote,
          movesItself: files.remote == to.remote && movesItself(),
          keys: keys,
          sameDisk: sameDisk(files),
        ),
  );
}

/// What the label of a drag said last, which is what a drop does. Every area that
/// takes drops has one.
///
/// A hand leaves the key and the button at the same moment, and the system may
/// tell of the key first. The label that Ctrl gave then still counts: files that
/// "Copy" was said of would be moved otherwise.
class KitLastDrop {
  /// Between letting go of a key and of the button, meant as one.
  static const handSpread = Duration(milliseconds: 200);

  KitDropTarget? _now;
  KitDropTarget? _withKey;
  ({bool ctrl, bool shift}) _keys = _none;
  bool _left = true;
  Timer? _spread;

  static const _none = (ctrl: false, shift: false);

  /// Null: a drop does nothing.
  KitDropTarget? get target => _withKey ?? _now;

  /// The label says [now], or there is none.
  void say(KitDropTarget? now) {
    final was = _left ? null : _now;
    final keys = dragModifiers();
    final before = _keys;
    _keys = keys;
    final let = before.ctrl && !keys.ctrl || before.shift && !keys.shift;
    // A key that is pressed says what is wanted from now on.
    if (!before.ctrl && keys.ctrl || !before.shift && keys.shift) _end();
    _now = now;
    if (!_left && was == now) return;
    _left = false;
    final said = _withKey ?? was;
    _end();
    // Only what a key changes: never another folder.
    if (!let || was == null || now == null || was.moves == now.moves) return;
    if (was.remote != now.remote || was.path != now.path) return;
    // Of two keys the first one let go of: in between is only the hand leaving.
    _withKey = said;
    _spread = Timer(handSpread, () => _withKey = null);
  }

  /// The pointer went away, as it also does right before a drop is told.
  void left() => _left = true;

  /// For a drop, which is the end of the drag.
  KitDropTarget? take() {
    final said = target;
    forget();
    return said;
  }

  void forget() {
    _end();
    _now = null;
    _keys = _none;
    _left = true;
  }

  void _end() {
    _spread?.cancel();
    _withKey = null;
  }
}

/// What a drag carries, read once per drag: it can be thousands of files.
class KitDragReader {
  Object? _session;
  PaneDragData? _files;

  /// Null for files from another app.
  PaneDragData? read(DropSession session) {
    if (!identical(_session, session)) {
      _session = session;
      _files = ownDragIn(session);
    }
    return _files;
  }

  void forget() => _session = _files = null;
}

/// Whether there is a folder among the files that another program drags over the
/// window. A desktop system lets an app look at them before they are dropped;
/// what comes from a browser's desktop has no folder to go back to.
class KitOutsideDrag {
  KitOutsideDrag._();
  static final instance = KitOutsideDrag._();

  /// More are not looked at: the answer stays open.
  static const most = 100;

  Object? _session;
  final _asked = <int>{};
  int _open = 0;

  /// Null while it is not known.
  bool? get hasFolders => HostPlatform.isWeb ? false : _hasFolders;
  bool? _hasFolders;

  @visibleForTesting
  set hasFolders(bool? value) => _hasFolders = value;

  void look(DropSession session) {
    if (!identical(_session, session)) {
      _session = session;
      _asked.clear();
      _open = 0;
      _hasFolders = null;
    }
    if (_hasFolders != null || HostPlatform.isWeb) return;
    final items = session.items;
    for (var i = 0; i < items.length && i < most; i++) {
      // They come in one after the other.
      final reader = items[i].dataReader;
      if (reader == null || !_asked.add(i)) continue;
      _open++;
      _isFolder(reader).then((yes) {
        if (!identical(_session, session)) return;
        _open--;
        if (yes) {
          _hasFolders = true;
        } else if (_open == 0 && _asked.length == items.length) {
          _hasFolders ??= false;
        }
      });
    }
  }

  static Future<bool> _isFolder(DataReader reader) async {
    try {
      if (!reader.canProvide(Formats.fileUri)) return false;
      final uri = Completer<Uri?>();
      final going = reader.getValue<Uri>(
        Formats.fileUri,
        uri.complete,
        onError: (_) => uri.complete(),
      );
      if (going == null) return false;
      final path = (await uri.future)?.toFilePath(
        windows: HostPlatform.isWindows,
      );
      return path != null && await FileSystemEntity.isDirectory(path);
    } catch (_) {
      return false; // Not a file, or not to be looked at.
    }
  }
}

/// Tells where a drag over [child] is, whoever carries it: the system, or the app
/// itself where [dragsInApp]. It takes no drops.
class KitDragWatch extends StatefulWidget {
  const KitDragWatch({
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
  State<KitDragWatch> createState() => _DragWatchState();
}

class _DragWatchState extends State<KitDragWatch> {
  final _drag = KitDragReader();

  @override
  Widget build(BuildContext context) => dragsInApp
      ? DragTarget<InAppDrag>(
          // The drop goes to what is around this.
          onWillAcceptWithDetails: (_) => false,
          onMove: (d) {
            // A finger that rests on something, and drags nothing yet.
            if (d.data.files == null) return;
            final box = context.findRenderObject()! as RenderBox;
            widget.onOver(d.data.files, box.globalToLocal(d.offset), d.offset);
          },
          onLeave: (_) => widget.onLeft(),
          builder: (_, _, _) => widget.child,
        )
      : DropMonitor(
          formats: const [Formats.plainText, Formats.fileUri],
          hitTestBehavior: HitTestBehavior.opaque,
          onDropOver: (e) {
            if (!e.isInside) return widget.onLeft();
            final files = _drag.read(e.session);
            if (files == null) KitOutsideDrag.instance.look(e.session);
            widget.onOver(files, e.position.local, e.position.global);
          },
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
class KitDropMonitor extends ConsumerStatefulWidget {
  const KitDropMonitor({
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
  final void Function(KitDropTarget? target, Offset? at) onOver;
  final Widget child;

  @override
  ConsumerState<KitDropMonitor> createState() => KitDropMonitorState();
}

class KitDropMonitorState extends ConsumerState<KitDropMonitor> {
  /// Says again what letting go would do, about the folder it was about.
  VoidCallback? _again;

  /// A drag of [files], or of files from another app when null, is at [at].
  @visibleForTesting
  void over(PaneDragData? files, Offset at) {
    final folder = widget.folderAt(at);
    final place = KitPlace(
      kind: KitPlaceKind.folder,
      remote: widget.remote,
      path: folder?.path ?? widget.path,
      label: '',
    );
    _again = () => widget.onOver(
      dropTargetFor(
        files,
        place,
        item: folder?.id,
        movesItself: () => widget.movesItself,
        sameDisk: (files) => onSameDisk(ref, files, place),
      ),
      at,
    );
    _again!();
  }

  void _left() {
    _again = null;
    widget.onOver(null, null);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sameDiskProvider, (_, _) => _again?.call());
    return KitDragWatch(
      onOver: (files, at, _) => over(files, at),
      onLeft: _left,
      child: widget.child,
    );
  }
}

/// Puts a drop label below and beside the pointer, always inside its area.
class KitNearPointer extends SingleChildLayoutDelegate {
  const KitNearPointer(this.at);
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
  bool shouldRelayout(KitNearPointer old) => old.at != at;
}

/// One drag source around the whole view, so thousands of items need none of
/// their own. The drag is the one every pane makes (`NativePaneDraggable`): the
/// app's own payload, and for local files the real files for other apps.
class KitFilesDraggable extends StatelessWidget {
  const KitFilesDraggable({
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

  /// What is under the pointer meanwhile; see [KitDragPicture].
  final Widget Function(PaneDragData files) picture;
  final Widget child;

  @override
  Widget build(BuildContext context) => dragsInApp
      ? InAppDraggable(
          canStart: canStart,
          start: start,
          picture: picture,
          child: child,
        )
      : SystemFilesDraggable(
          canStart: canStart,
          start: start,
          picture: picture,
          hitTestBehavior: HitTestBehavior.opaque,
          child: child,
        );
}

/// Under the pointer while dragging: the [icon] of the first item, 44 wide, and
/// how many there are.
class KitDragPicture extends StatelessWidget {
  const KitDragPicture({
    super.key,
    required this.count,
    required this.icon,
    required this.badge,
    required this.badgeText,
    this.badgeRadius = 0,
  });

  final int count;
  final Widget icon;
  final Color badge;
  final Color badgeText;
  final double badgeRadius;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 60,
    height: 48,
    child: Stack(
      children: [
        Opacity(opacity: .8, child: icon),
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
              decoration: BoxDecoration(
                color: badge,
                borderRadius: BorderRadius.circular(badgeRadius),
              ),
              child: Text(
                '$count',
                textScaler: TextScaler.noScaling,
                style: TextStyle(fontSize: 11, color: badgeText),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Says what letting go would do.
class KitDropLabel extends StatelessWidget {
  KitDropLabel(
    KitDropTarget this.target, {
    super.key,
    required this.background,
    required this.border,
    required Color text,

    /// Of the icon.
    required Color accent,
    required IconData moveIcon,
    required IconData copyIcon,
    this.radius = Radii.sm,
    this.fontSize = 12,
  }) : text = target.label,
       textColor = text,
       sentence = false,
       leading = Icon(
         target.moves ? moveIcon : copyIcon,
         size: 12,
         color: accent,
       );

  /// Something else than where files would go.
  const KitDropLabel.saying(
    this.text, {
    super.key,
    required this.leading,
    required this.background,
    required this.border,
    required this.textColor,
    this.radius = Radii.sm,
    this.fontSize = 12,
    this.sentence = false,
  }) : target = null;

  final KitDropTarget? target;
  final String text;

  /// Not a name: its lines end between words.
  final bool sentence;
  final Widget leading;
  final Color background;
  final Color border;
  final Color textColor;
  final double radius;
  final double fontSize;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    decoration: BoxDecoration(
      color: background,
      border: Border.all(color: border),
      borderRadius: BorderRadius.circular(radius),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        leading,
        const SizedBox(width: 5),
        Flexible(
          child: sentence
              ? Text(displayText(text), style: style)
              : OverflowName(text, style: style),
        ),
      ],
    ),
  );

  TextStyle get style => TextStyle(fontSize: fontSize, color: textColor);
}
