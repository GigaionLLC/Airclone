import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'touch.dart';

/// Pairs mouse clicks on file rows and tiles into double-clicks without making
/// the first click wait.
///
/// `InkWell.onDoubleTap` holds every single click back about 300 ms to see
/// whether another follows. Here the first click acts at once, and a second one
/// on the same entry takes that action back before opening, so a double-click
/// ends exactly where it did when the first click waited.
class FileClicks {
  ({Object id, Offset at, VoidCallback? undo})? _last;
  Timer? _timer;

  /// A click on entry [id] at the global position [at]. [undo] takes [onTap]
  /// back; null means [onTap] opened the entry, which nothing takes back.
  void click({
    required Object id,
    required Offset at,
    required VoidCallback onTap,
    required VoidCallback? undo,
    required VoidCallback onDoubleTap,
  }) {
    final last = _last;
    dispose();
    if (last != null) {
      final apart = (at - last.at).distance;
      final undoLast = last.undo;
      if (undoLast == null) {
        // The first click already opened a folder, whose own rows may be under
        // the pointer by now. The rest of the double-click is not for them.
        if (apart <= kDoubleTapTouchSlop) return;
      } else if (last.id == id && apart <= kDoubleTapSlop) {
        undoLast();
        onDoubleTap();
        return;
      }
    }
    _last = (id: id, at: at, undo: undo);
    _timer = Timer(kDoubleTapTimeout, dispose);
    onTap();
  }

  /// Forget the last click.
  void dispose() {
    _timer?.cancel();
    _timer = null;
    _last = null;
  }
}

/// Shared by every row and tile: opening a folder replaces the clicked row
/// with another one, so no single row can remember the first click.
final fileClicksProvider = Provider<FileClicks>((ref) {
  final clicks = FileClicks();
  ref.onDispose(clicks.dispose);
  return clicks;
});

/// The click surface of one file row or tile. On touch a tap is just a tap;
/// with a mouse, two quick clicks are a double-click (see [FileClicks]).
class FileTapTarget extends ConsumerStatefulWidget {
  const FileTapTarget({
    super.key,
    required this.id,
    required this.onTap,
    required this.undoTap,
    required this.onDoubleTap,
    required this.child,
    this.borderRadius,
  });

  /// Identifies the entry across rebuilds: remote, folder and name.
  final Object id;
  final VoidCallback onTap;

  /// Takes [onTap] back when it turns out to start a double-click; null when
  /// [onTap] opens the entry.
  final VoidCallback? undoTap;
  final VoidCallback onDoubleTap;
  final BorderRadius? borderRadius;
  final Widget child;

  @override
  ConsumerState<FileTapTarget> createState() => _FileTapTargetState();
}

class _FileTapTargetState extends ConsumerState<FileTapTarget> {
  /// Where the pointer behind the next [_tap] went up. Null when the tap came
  /// from the keyboard or a screen reader, which never double-click.
  Offset? _pointer;

  void _tap() {
    final at = _pointer;
    _pointer = null;
    if (at == null) return widget.onTap();
    ref
        .read(fileClicksProvider)
        .click(
          id: widget.id,
          at: at,
          onTap: widget.onTap,
          undo: widget.undoTap,
          onDoubleTap: widget.onDoubleTap,
        );
  }

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: widget.borderRadius,
    onTapUp: isTouchPrimary ? null : (d) => _pointer = d.globalPosition,
    onTap: isTouchPrimary ? widget.onTap : _tap,
    child: widget.child,
  );
}
