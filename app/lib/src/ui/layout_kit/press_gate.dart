import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Takes every new press on [child] for itself while not [open], which is asked
/// at the moment of the press.
///
/// For the moment between a change and the picture of it: what is on screen then
/// belongs to another folder, and nobody can have meant what is not drawn yet.
class KitPressGate extends SingleChildRenderObjectWidget {
  const KitPressGate({super.key, required this.open, required super.child});
  final bool Function() open;

  @override
  RenderObject createRenderObject(BuildContext context) => _Gate(open);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _Gate).open = open;
}

class _Gate extends RenderProxyBox {
  _Gate(this.open);
  bool Function() open;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) => open()
      ? super.hitTest(result, position: position)
      : size.contains(position);
}
