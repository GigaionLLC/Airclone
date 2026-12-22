import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Around a question that a click beside it must not answer
/// (`barrierDismissible: false`), which switches off Escape as well. Here Escape
/// closes it without an answer. One of its buttons has to have the focus.
class EscapeCancels extends StatelessWidget {
  const EscapeCancels({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          Navigator.of(context).pop(),
    },
    child: child,
  );
}
