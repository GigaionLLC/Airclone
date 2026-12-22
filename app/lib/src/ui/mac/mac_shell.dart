import 'package:flutter/widgets.dart';

import '../layouts/plain_shell.dart';

/// The macOS Style layout. Its place in the app is in `layouts/layout_spec.dart`.
class MacShell extends StatelessWidget {
  const MacShell({super.key});

  @override
  Widget build(BuildContext context) => const PlainShell();
}
