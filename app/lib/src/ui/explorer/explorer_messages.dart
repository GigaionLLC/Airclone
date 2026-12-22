import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/tokens.dart';

/// How high the command bar at the bottom of the window is; 0 without one.
final explorerBottomBarProvider = StateProvider<double>((_) => 0);

/// Around the page that shows the messages of the window. They float above the
/// command bar, whose buttons they may be about.
class ExplorerMessages extends ConsumerWidget {
  const ExplorerMessages({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bar = ref.watch(explorerBottomBarProvider);
    final theme = Theme.of(context);
    return Theme(
      data: bar == 0
          ? theme
          : theme.copyWith(
              snackBarTheme: theme.snackBarTheme.copyWith(
                behavior: SnackBarBehavior.floating,
                insetPadding: EdgeInsets.fromLTRB(
                  Space.x2,
                  0,
                  Space.x2,
                  bar + Space.x2,
                ),
              ),
            ),
      child: child,
    );
  }
}
