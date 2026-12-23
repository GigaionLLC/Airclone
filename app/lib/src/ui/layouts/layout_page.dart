import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/title_bar.dart';

/// The page around the shell of a layout: messages can be shown on it, and it
/// keeps out of the way of the system's bars. Our own title bar is not one of
/// those: the top row of the shell stands in it.
class LayoutPage extends ConsumerWidget {
  const LayoutPage({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    body: MediaQuery.removePadding(
      context: context,
      removeTop: ref.watch(titleBarProvider.select((b) => b.shown)),
      child: SafeArea(child: child),
    ),
  );
}
