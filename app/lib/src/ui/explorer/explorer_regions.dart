import 'package:flutter/widgets.dart';

/// The focus of a part of the window that F6 goes to.
class _RegionNode extends FocusNode {
  _RegionNode()
    : super(
        debugLabel: 'part of the window',
        canRequestFocus: false,
        skipTraversal: true,
      );

  /// What in here had the focus last, to come back to.
  FocusNode? last;

  static bool _usable(FocusNode? n) =>
      n != null &&
      // A node that is gone still knows where it was.
      (n.context?.mounted ?? false) &&
      n.canRequestFocus &&
      !n.skipTraversal;

  FocusNode? get entry => _usable(last) && last!.ancestors.contains(this)
      ? last
      : traversalDescendants.where((n) => n is! FocusScopeNode).fold(null, (
          first,
          n,
        ) {
          if (first == null) return n;
          final (a, b) = (first.rect, n.rect);
          // The edge that resizes a pane is the last resort: arrow keys meant
          // for what is in the pane would drag it.
          if (_edge(a) != _edge(b)) return _edge(a) ? n : first;
          return b.top < a.top || b.top == a.top && b.left < a.left ? n : first;
        });

  static bool _edge(Rect r) => r.width < 12;
}

/// Marks a part of the window: F6 and Shift+F6 go from one to the next.
class ExplorerRegion extends StatefulWidget {
  const ExplorerRegion({super.key, required this.child, this.onFocusChange});
  final Widget child;
  final ValueChanged<bool>? onFocusChange;

  /// Puts the keyboard in the part after or [back] before the one in [window]
  /// that has it: from the top down, and beside each other from the left.
  static void go(FocusNode window, {required bool back}) {
    final parts =
        window.descendants.whereType<_RegionNode>().where((n) {
          return n.context != null && n.entry != null;
        }).toList()..sort((a, b) {
          final by = a.rect.top.compareTo(b.rect.top);
          return by != 0 ? by : a.rect.left.compareTo(b.rect.left);
        });
    if (parts.isEmpty) return;
    final at = parts.indexWhere((n) => n.hasFocus);
    final to = back ? (at < 0 ? -1 : at - 1) : at + 1;
    parts[to % parts.length].entry!.requestFocus();
  }

  @override
  State<ExplorerRegion> createState() => _ExplorerRegionState();
}

class _ExplorerRegionState extends State<ExplorerRegion> {
  final _node = _RegionNode();

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_moved);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_moved);
    _node.dispose();
    super.dispose();
  }

  void _moved() {
    if (_node.hasFocus) _node.last = FocusManager.instance.primaryFocus;
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _node,
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    onFocusChange: widget.onFocusChange,
    child: widget.child,
  );
}
