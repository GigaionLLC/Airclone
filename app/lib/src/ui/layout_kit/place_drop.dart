import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/job.dart';
import '../../rclone/models/remote.dart';
import '../../state/remote_features.dart';
import '../../state/same_disk.dart';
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
  final keys = dragModifiers();
  if (!canDropOn(files, to, copies: move == false || keys.ctrl)) return;
  final moves =
      move ??
      dropMoves(
        files,
        to.remote,
        movesItself: files.remote == to.remote && _movesItself(ref, to.remote),
        keys: keys,
        sameDisk: onSameDisk(ref, files, to),
      );
  // Said first, because a small file can be there before this returns.
  changesComing?.call(ref, to.remote, to.path);
  if (moves) {
    for (final g in files.folders) {
      changesComing?.call(ref, files.remote, g.parentPath);
    }
  }
  await transferSourcesInto(
    context,
    ref,
    sources: dragSources(files),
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

  /// The place the last answer before the pointer left was about, and that
  /// answer. A drop goes by them: [KitPlaceDropArea.place] can be another one by
  /// the time the files have been read.
  ({KitPlace? place})? _last;
  final _said = KitLastDrop();

  /// Outlives this, which can be gone while files are still being read.
  WindowScope? _window;

  /// What is held over this now, and where.
  (PaneDragData?, Offset)? _over;

  /// Holding files here may have opened the place they can go to. They can be
  /// let go without having moved since. A place that a label names already stays
  /// the target until they move.
  @override
  void didUpdateWidget(KitPlaceDropArea old) {
    super.didUpdateWidget(old);
    if (old.place == widget.place || _over == null || _target != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_over case (final files, final at)) over(files, at);
    });
  }

  @override
  void dispose() {
    _hold?.cancel();
    _said.forget();
    super.dispose();
  }

  /// A drag of [files], or of files from another app when null, is at [at] on
  /// the screen.
  @visibleForTesting
  void over(PaneDragData? files, Offset at) {
    _over = (files, at);
    _window = windowOf(context, ref);
    if (widget.onHold != null) {
      _hold ??= Timer(widget.holdFor, () {
        if (mounted) widget.onHold?.call();
      });
    }
    _aim(files, at, widget.place);
  }

  void _aim(PaneDragData? files, Offset at, KitPlace? place) {
    final target = place == null
        ? null
        : dropTargetFor(
            files,
            place,
            movesItself: () => _movesItself(ref, place.remote),
            sameDisk: (files) => onSameDisk(ref, files, place),
          );
    _last = (place: place);
    _said.say(target);
    if (target == _target && at == _at) return;
    setState(() {
      _target = target;
      _at = at;
    });
    target == null ? _label.hide() : _label.show();
  }

  void _left() {
    _over = null;
    _said.left();
    _hold?.cancel();
    _hold = null;
    if (_target == null) return;
    _label.hide();
    setState(() => _target = null);
  }

  void _dropped(PaneDragData files) {
    // Nothing is held here any more, and nothing may open now.
    _hold?.cancel();
    _hold = null;
    final last = _last;
    final said = _said.take();
    _last = _over = null;
    final place = last == null ? widget.place : last.place;
    if (place == null || (last != null && said == null)) return;
    // What the label said is what happens, also when this stands for another
    // folder by now.
    final move = said?.moves;
    final to = _labelled(place, said);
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

  /// The place that the label named last, or [now] without a label.
  KitPlace? _shown(KitPlace? now) {
    final last = _last;
    final place = last == null ? now : last.place;
    return place == null ? null : _labelled(place, _said.target);
  }

  /// Files from another app, which are always copied.
  Future<void> _upload(
    KitPlace? place,
    Future<void> Function(WindowScope w, KitPlace to) send,
  ) async {
    if (place == null) return;
    final w = _window ??= windowOf(context, ref);
    widget.changesComing?.call(w.ref, place.remote, place.path);
    await send(w, place);
  }

  @override
  Widget build(BuildContext context) {
    // Which disk something is on can be known only after files came over this. The
    // label changes with it, and is still about the place it was about.
    ref.listen(sameDiskProvider, (_, _) {
      if ((_over, _last) case ((final files, final at), final last?)) {
        _aim(files, at, last.place);
      }
    });
    // Asked only when files come over this, which may be before there is a place.
    final takes = widget.place != null || widget.onHold != null;
    return NativePaneDropRegion(
      onDrop: takes ? _dropped : null,
      onOsDrop: !takes
          ? null
          : () {
              // One folder for all files of a drop: the last can come in minutes
              // after the first.
              final place = _shown(widget.place);
              return (
                paths: (paths) => _upload(
                  place,
                  (w, to) =>
                      uploadLocal(w.context, w.ref, paths, to.remote, to.path),
                ),
                data: (file) => _upload(
                  place,
                  (w, to) => uploadDroppedBytes(
                    w.context,
                    w.ref,
                    file,
                    to.remote,
                    to.path,
                  ),
                ),
              );
            },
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
