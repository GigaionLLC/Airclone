import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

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
import '../touch.dart';
import 'explorer_file_area_drag.dart';
import 'explorer_file_area_keys.dart';
import 'explorer_nav_pane_place.dart';
import 'explorer_nav_pane_tree.dart';

bool _movesItself(WidgetRef ref, Remote remote) =>
    ref.read(remoteFeaturesProvider(remote.fs)).valueOrNull?['Move'] == true;

/// Copies or moves dropped files into [to], asking first when a name is taken.
/// Without [move] it goes by the rule of the file area ([explorerDropMoves]).
Future<void> explorerDrop(
  BuildContext context,
  WidgetRef ref,
  PaneDragData files,
  ExplorerPlace to, {
  bool? move,
}) async {
  if (!explorerCanDrop(files, to)) return;
  final moves =
      move ??
      explorerDropMoves(
        files,
        to.remote,
        movesItself: files.remote == to.remote && _movesItself(ref, to.remote),
        keys: dragModifiers(),
      );
  // Said first, because a small file can be there before this returns.
  final tree = ref.read(explorerNavTreeProvider.notifier)
    ..changesComing(to.remote, to.path);
  if (moves) tree.changesComing(files.remote, files.parentPath);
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

/// Takes files dropped on something that stands for a folder: a row of the
/// navigation pane, a tile on This PC, a tab. It says what a drop would do, by
/// the same rule and with the same label as the file area.
class ExplorerPlaceDropArea extends ConsumerStatefulWidget {
  const ExplorerPlaceDropArea({
    super.key,
    required this.place,
    this.onDrop,
    this.onHold,
    this.borderRadius,
    required this.child,
  });

  /// Null: nothing can be dropped here now.
  final ExplorerPlace? place;

  /// Null does what the label says.
  final ExplorerPlaceDrop? onDrop;

  /// Files have been held here for [holdTime].
  final VoidCallback? onHold;
  final BorderRadius? borderRadius;
  final Widget child;

  static const holdTime = Duration(milliseconds: 600);

  @override
  ConsumerState<ExplorerPlaceDropArea> createState() =>
      ExplorerPlaceDropAreaState();
}

class ExplorerPlaceDropAreaState extends ConsumerState<ExplorerPlaceDropArea> {
  final _label = OverlayPortalController();
  final _drag = ExplorerDragReader();
  Timer? _hold;
  ExplorerDropTarget? _target;
  Offset _at = Offset.zero;

  /// The last answer before the pointer left, which is what a drop goes by.
  ({ExplorerDropTarget? target})? _last;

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
      _hold ??= Timer(ExplorerPlaceDropArea.holdTime, () {
        if (mounted) widget.onHold?.call();
      });
    }
    final place = widget.place;
    final target = place == null
        ? null
        : explorerDropTarget(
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
    // What the label said is what happens.
    final move = last?.target?.moves;
    if (widget.onDrop case final drop?) return drop(files, place, move: move);
    final w = windowOf(context, ref);
    explorerDrop(w.context, w.ref, files, place, move: move);
  }

  /// Files from another app, which are always copied.
  Future<void> _upload(
    Future<void> Function(WindowScope w, ExplorerPlace to) send,
  ) async {
    final place = widget.place;
    if (place == null) return;
    ref
        .read(explorerNavTreeProvider.notifier)
        .changesComing(place.remote, place.path);
    await send(windowOf(context, ref), place);
  }

  @override
  Widget build(BuildContext context) {
    if (isTouchPrimary) return widget.child;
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
          : AircloneTheme.of(context).primary,
      borderRadius: widget.borderRadius,
      child: DropMonitor(
        formats: const [Formats.plainText, Formats.fileUri],
        hitTestBehavior: HitTestBehavior.opaque,
        onDropOver: (e) => e.isInside
            ? over(_drag.read(e.session), e.position.global)
            : _left(),
        onDropLeave: (_) => _left(),
        onDropEnded: (_) {
          _drag.forget();
          _left();
        },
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
                  delegate: ExplorerNearPointer(window.globalToLocal(_at)),
                  child: ExplorerDropLabel(target),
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
