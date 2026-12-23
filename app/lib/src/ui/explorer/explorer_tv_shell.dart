import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../layout_kit/kit_tv_shell.dart';
import 'explorer_session.dart';
import 'explorer_tv_style.dart';

/// Televisions, with a remote control.
class ExplorerTvShell extends ConsumerWidget {
  const ExplorerTvShell({super.key, required this.content});

  /// The main area of the other forms. Here it is what waits for the engine,
  /// and the console: the files for a mouse are a single thing to the focus,
  /// with small letters and an arrow Left of their own.
  final Widget content;

  @override
  Widget build(BuildContext context, WidgetRef ref) => KitTvShell(
    style: const ExplorerTvStyle(),
    ready: ref.watch(explorerSessionProvider),
    content: content,
  );
}
