import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../commands/app_commands.dart';
import '../mobile_home.dart';
import '../shell/classic_shell.dart';

/// Stands in for a layout that is not built yet: Airclone's arrangement with the
/// keys and the window tabs of that layout. Everything works; it only does not
/// look like it yet.
class PlainShell extends ConsumerWidget {
  const PlainShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Focus(
    autofocus: true,
    onKeyEvent: (_, e) => runCommandKey(e, () => CommandScope(context, ref)),
    child: MediaQuery.sizeOf(context).width < 700
        ? const MobileHomeScreen()
        : const ClassicShell(),
  );
}
