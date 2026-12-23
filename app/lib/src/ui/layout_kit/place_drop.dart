import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/job.dart';
import '../../rclone/models/remote.dart';
import '../../state/remote_features.dart';
import '../browser_transfer_actions.dart';
import '../commands/file_actions.dart' show uploadLocal;
import '../commands/window_scope.dart';
import '../native_drag.dart';
import '../pane_drag.dart';
import '../paste_action.dart';
import '../theme/tokens.dart';
import 'drag.dart';
import 'drag_keys.dart';
import 'places.dart';

bool _movesItself(WidgetRef ref, Remote remote) =>
    ref.read(remoteFeaturesProvider(remote.fs)).valueOrNull?['Move'] == true;

/// Told that files are about to come into or leave [path] on [remote].
typedef KitChangesComing =
    void Function(WidgetRef ref, Remote remote, String path);

/// Copies or moves dropped files into [to], asking first when a name is taken.
/// Without [move] it goes by the rule of the file area ([dropMoves]).
Future<void> dropOnPlace(
  BuildContext context,
  WidgetRef ref,
  PaneDragData files,
  KitPlace to, {
  bool? move,
  KitChangesComing? changesComing,
}) async {
  if (!canDropOn(files, to)) return;
  final moves =
      move ??
      dropMoves(
        files,
        to.remote,
        movesItself: files.remote == to.remote && _movesItself(ref, to.remote),
        keys: dragModifiers(),
      );
  // Said first, because a small file can be there before this returns.
  changesComing?.call(ref, to.remote, to.path);
  if (moves) changesComing?.call(ref, files.remote, files.parentPath);
  await transferNamesIntoFolder(
    context,
    ref,
    srcRemote: files.remote,
    srcParentPath: files.parentPath,
    names: [for (final f in files.files) f.name],
    destRemote: to.remote,
    destPath: to.path,
    type: moves ? JobType.move : JobType.copy,
  );
}

/// Takes files dropped on something that stands for a folder: a row of the side
/// bar, an item on the start page, a tab. It says what a drop would do, by
/// the same rule and with the same label as the file area.
class KitPlaceDropArea extends ConsumerStatefulWidget {
  const KitPlaceDropArea({
    super.key,
    required this.place,
    this.onDrop,
    this.onHold,
    this.holdFor = holdTime,
    this.borderRadius,
    this.highlight,
    this.changesComing,
    required this.label,
    required this.child,
  });

  /// Null: nothing can be dropped here now.
  final KitPlace? place;

  /// Null does what the label says.
  final KitPlaceDrop? onDrop;

  /// Files have been held here for [holdFor].
  final VoidCallback? onHold;
  final Duration holdFor;
  final BorderRadius? borderRadius;

  /// Around this while a drop would do something; null is the accent of the app.
  final Color? highlight;
  final KitChangesComing? changesComing;

  /// What floats at the pointer; see [KitDropLabel].
  final Widget Function(KitDropTarget target) label;
  final Widget child;

  static const holdTime = Duration(milliseconds: 600);

  @override
  ConsumerState<KitPlaceDropArea> createState() => KitPlaceDropAreaState();
}

class KitPlaceDropAreaState extends ConsumerState<KitPlaceDropArea> {
  final _label = OverlayPortalController();
  Timer? _hold;
  KitDropTarget? _target;
  Offset _at = Offset.zero;

  /// The last answer before the pointer left, which is what a drop goes by.
  ({KitDropTarget? target})? _last;

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }

  /// A drag of [files], or of files from another app when null, is at [at] on
  /// the screen.
  @visibleForTesting
  void over(PaneDragData? files, Offset at) {
    if (widget.onHold != null) {
      _hold ??= Timer(widget.holdFor, () {
        if (mounted) widget.onHold?.call();
      });
    }
    final place = widget.place;
    final target = place == null
        ? null
        : dropTargetFor(
            files,
            place,
            movesItself: () => _movesItself(ref, place.remote),
          );
    _last = (target: target);
    if (target == _target && at == _at) return;
    setState(() {
      _target = target;
      _at = at;
    });
    target == null ? _label.hide() : _label.show();
  }

  void _left() {
    _hold?.cancel();
    _hold = null;
    if (_target == null) return;
    _label.hide();
    setState(() => _target = null);
  }

  void _dropped(PaneDragData files) {
    final place = widget.place;
    final last = _last;
    _last = null;
    if (place == null || (last != null && last.target == null)) return;
    // What the label said is what happens, also when this stands for another
    // folder by now.
    final move = last?.target?.moves;
    final to = _labelled(place, last?.target);
    if (widget.onDrop case final drop?) return drop(files, to, move: move);
    final w = windowOf(context, ref);
    dropOnPlace(
      w.context,
      w.ref,
      files,
      to,
      move: move,
      changesComing: widget.changesComing,
    );
  }

  static KitPlace _labelled(KitPlace now, KitDropTarget? said) =>
      said == null || said.remote == now.remote && said.path == now.path
      ? now
      : KitPlace(
          kind: KitPlaceKind.folder,
          remote: said.remote,
          path: said.path,
          label: '',
        );

  /// Files from another app, which are always copied.
  Future<void> _upload(
    Future<void> Function(WindowScope w, KitPlace to) send,
  ) async {
    if (widget.place == null) return;
    final place = _labelled(widget.place!, _last?.target);
    widget.changesComing?.call(ref, place.remote, place.path);
    await send(windowOf(context, ref), place);
  }

  @override
  Widget build(BuildContext context) {
    final takes = widget.place != null;
    return NativePaneDropRegion(
      onDrop: takes ? _dropped : null,
      onOsFiles: !takes
          ? null
          : (paths) => _upload(
              (w, to) =>
                  uploadLocal(w.context, w.ref, paths, to.remote, to.path),
            ),
      onOsFileData: !takes
          ? null
          : (file) => _upload(
              (w, to) => uploadDroppedBytes(
                w.context,
                w.ref,
                file,
                to.remote,
                to.path,
              ),
            ),
      highlightColor: _target == null
          ? Colors.transparent
          : widget.highlight ?? AircloneTheme.of(context).primary,
      borderRadius: widget.borderRadius,
      child: KitDragWatch(
        onOver: (files, _, at) => over(files, at),
        onLeft: _left,
        child: OverlayPortal(
          controller: _label,
          // Over the whole window: a row is not as wide as its label.
          overlayChildBuilder: (context) {
            final target = _target;
            final window = Overlay.of(context).context.findRenderObject();
            if (target == null || window is! RenderBox) return const SizedBox();
            return Positioned.fill(
              child: IgnorePointer(
                child: CustomSingleChildLayout(
                  delegate: KitNearPointer(window.globalToLocal(_at)),
                  child: widget.label(target),
                ),
              ),
            );
          },
          child: widget.child,
        ),
      ),
    );
  }
}
