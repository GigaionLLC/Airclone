import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../native_drag.dart' show InAppDrag;
import '../pane_drag.dart';
import 'touch.dart';

/// Drags files with a finger that rested on them, where the app drags by itself
/// (`dragsInApp`). Resting alone opens a menu, so [onHold] does both: it opens
/// the menu, and says what goes along should the finger move on.
///
/// Until the finger has moved, nothing is dragged: letting go drops nothing,
/// wherever the rows may be by then.
class KitFingerDraggable extends StatefulWidget {
  const KitFingerDraggable({
    super.key,
    required this.enabled,
    required this.onHold,
    required this.onDrag,
    required this.picture,
    required this.child,
  });

  /// Off, fingers are left to [child].
  final bool enabled;

  /// What the finger can take along, or null for nothing.
  final PaneDragData? Function(Offset global) onHold;

  /// The finger moves on: this is a drag, and no menu was wanted.
  final VoidCallback onDrag;

  /// Goes along beside the finger.
  final Widget Function(PaneDragData files) picture;
  final Widget child;

  @override
  State<KitFingerDraggable> createState() => _FingerDraggableState();
}

class _FingerDraggableState extends State<KitFingerDraggable> {
  /// Without files until the finger has moved.
  final _drag = InAppDrag();
  final _moved = ValueNotifier(false);
  PaneDragData? _held;
  Offset _from = Offset.zero;

  @override
  void dispose() {
    _moved.dispose();
    super.dispose();
  }

  bool _hold(Offset at) {
    _drag.files = null;
    _moved.value = false;
    _from = at;
    _held = widget.onHold(at);
    return _held != null;
  }

  void _move(DragUpdateDetails d) {
    if (_moved.value) return;
    if ((d.globalPosition - _from).distance <= fingerSlop(context)) return;
    _drag.files = _held;
    _moved.value = true;
    widget.onDrag();
  }

  @override
  Widget build(BuildContext context) => _FingerDraggable(
    drag: _drag,
    // The recognizer is made once, and outlives the widget of today.
    enabled: () => widget.enabled,
    hold: _hold,
    onDragUpdate: _move,
    feedback: ValueListenableBuilder(
      valueListenable: _moved,
      builder: (_, moved, _) => moved && _held != null
          // Above the finger, which hides what is under it.
          ? Transform.translate(
              offset: const Offset(8, -56),
              child: widget.picture(_held!),
            )
          : const SizedBox(),
    ),
    child: widget.child,
  );
}

class _FingerDraggable extends Draggable<InAppDrag> {
  const _FingerDraggable({
    required InAppDrag drag,
    required this.enabled,
    required this.hold,
    required super.onDragUpdate,
    required super.feedback,
    required super.child,
  }) : super(
         data: drag,
         maxSimultaneousDrags: 1,
         rootOverlay: true,
         dragAnchorStrategy: pointerDragAnchorStrategy,
       );

  final bool Function() enabled;
  final bool Function(Offset at) hold;

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) =>
      _HoldRecognizer(enabled)..onStart = (at) => hold(at) ? onStart(at) : null;
}

class _HoldRecognizer extends DelayedMultiDragGestureRecognizer {
  _HoldRecognizer(this.enabled) : super(supportedDevices: touchDevices);
  final bool Function() enabled;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      super.isPointerAllowed(event) && enabled();
}
