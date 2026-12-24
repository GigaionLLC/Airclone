import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../native_drag.dart' show InAppDrag, OwnDrag;
import '../pane_drag.dart';
import 'touch.dart';

/// Drags files with a finger that rested on them, where the app drags by itself
/// (`dragsInApp`). Resting alone opens a menu, so [onHold] does both: it opens
/// the menu, and says what goes along should the finger move on.
///
/// Until the finger has moved, nothing is dragged: letting go drops nothing,
/// wherever the rows may be by then.
class KitFingerDraggable extends StatelessWidget {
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
  Widget build(BuildContext context) =>
      KitHoldDraggable<InAppDrag, PaneDragData>(
        enabled: enabled,
        drag: InAppDrag.new,
        fill: (drag, files) => drag.files = files,
        onHold: onHold,
        onDrag: onDrag,
        picture: picture,
        child: child,
      );
}

/// The same for whatever can be dragged. The payload is a [D] from the start, and
/// gets its [T] by [fill] when the finger moves; until then no target may take it.
class KitHoldDraggable<D extends Object, T extends Object>
    extends StatefulWidget {
  const KitHoldDraggable({
    super.key,
    required this.enabled,
    required this.drag,
    required this.fill,
    this.delay = kLongPressTimeout,
    required this.onHold,
    required this.onDrag,
    required this.picture,
    required this.child,
  });

  final bool enabled;
  final D Function() drag;
  final void Function(D drag, T? held) fill;
  final Duration delay;
  final T? Function(Offset global) onHold;
  final VoidCallback onDrag;
  final Widget Function(T held) picture;
  final Widget child;

  @override
  State<KitHoldDraggable<D, T>> createState() => _HoldDraggableState<D, T>();
}

class _HoldDraggableState<D extends Object, T extends Object>
    extends State<KitHoldDraggable<D, T>> {
  /// Without anything in it until the finger has moved.
  late final _drag = widget.drag();
  final _moved = ValueNotifier(false);
  T? _held;
  Offset _from = Offset.zero;

  @override
  void dispose() {
    _moved.dispose();
    super.dispose();
  }

  bool _hold(Offset at) {
    widget.fill(_drag, null);
    _moved.value = false;
    _from = at;
    _held = widget.onHold(at);
    return _held != null;
  }

  void _move(DragUpdateDetails d) {
    if (_moved.value) return;
    if ((d.globalPosition - _from).distance <= fingerSlop(context)) return;
    widget.fill(_drag, _held);
    _moved.value = true;
    widget.onDrag();
  }

  @override
  Widget build(BuildContext context) => _FingerDraggable<D>(
    data: _drag,
    delay: widget.delay,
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

class _FingerDraggable<D extends Object> extends Draggable<D> {
  const _FingerDraggable({
    required D super.data,
    required this.delay,
    required this.enabled,
    required this.hold,
    required super.onDragUpdate,
    required super.feedback,
    required super.child,
  }) : super(
         maxSimultaneousDrags: 1,
         rootOverlay: true,
         dragAnchorStrategy: pointerDragAnchorStrategy,
       );

  final Duration delay;
  final bool Function() enabled;
  final bool Function(Offset at) hold;

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) =>
      _HoldRecognizer(enabled, delay)
        ..onStart = (at) => hold(at) ? OwnDrag.of(onStart(at)) : null;
}

class _HoldRecognizer extends DelayedMultiDragGestureRecognizer {
  _HoldRecognizer(this.enabled, Duration delay)
    : super(delay: delay, supportedDevices: touchDevices);
  final bool Function() enabled;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      super.isPointerAllowed(event) && enabled();
}
