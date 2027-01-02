import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/device_form.dart';
import '../../state/look_preview.dart';
import '../layouts/layout_spec.dart';
import '../settings_screen.dart' show SettingsContent;
import '../theme/tokens.dart';

/// The settings on a page of their own, for a window too narrow for the dialog.
///
/// The page paints itself from the look in use now, like the window under it:
/// a theme or layout chosen here while it is open changes its colours too.
Future<void> showSettingsPage(BuildContext context) => Navigator.of(
  context,
).push<void>(MaterialPageRoute(builder: (_) => const _SettingsPage()));

class _SettingsPage extends ConsumerWidget {
  const _SettingsPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = arrangementOf(
      ref.watch(shownLayoutProvider),
      ref.watch(deviceFormProvider),
    );
    final colors = layoutSpec(layout).pageColors(context);
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        // What is below has the title.
        backgroundColor: colors.bar,
        foregroundColor: colors.text,
        scrolledUnderElevation: 0,
      ),
      body: const SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(Space.x4),
          child: SettingsContent(embedded: true),
        ),
      ),
    );
  }
}
