import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_layout.dart';
import '../../state/device_form.dart';
import '../../state/look_preview.dart';
import '../explorer/explorer_style.dart';
import '../layouts/layout_spec.dart';
import '../linux/linux_style.dart';
import '../mac/mac_style.dart';
import '../settings_screen.dart' show SettingsContent;
import '../theme/tokens.dart';

/// The settings on a page of their own, for a window too narrow for the dialog.
///
/// The page paints itself from the look in use now, like the window under it:
/// a theme or layout chosen here while it is open changes its colours too.
Future<void> showSettingsPage(BuildContext context) {
  // A page of its own is outside the shell that carries the scope.
  final mac = MacScope.read(context);
  final linux = LinuxScope.read(context);
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => _SettingsPage(mac: mac, linux: linux),
    ),
  );
}

class _SettingsPage extends ConsumerWidget {
  const _SettingsPage({required this.mac, required this.linux});

  final MacScope mac;
  final LinuxScope linux;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = arrangementOf(
      ref.watch(shownLayoutProvider),
      ref.watch(deviceFormProvider),
    );
    return switch (layout) {
      AppLayout.mac => MacScope(
        windowActive: mac.windowActive,
        listActive: mac.listActive,
        input: mac.input,
        compact: mac.compact,
        child: Builder(
          builder: (context) {
            final style = MacStyle.of(context);
            return _page(style.content, style.toolbar, style.name);
          },
        ),
      ),
      AppLayout.linux => LinuxScope(
        windowActive: linux.windowActive,
        sidebarFloats: linux.sidebarFloats,
        input: linux.input,
        narrow: linux.narrow,
        sheets: linux.sheets,
        child: Builder(
          builder: (context) {
            final style = LinuxStyle.of(context);
            return _page(
              style.color.content,
              style.color.content,
              style.color.text,
            );
          },
        ),
      ),
      AppLayout.explorer => Builder(
        builder: (context) {
          final style = ExplorerStyle.of(context);
          return _page(style.content, style.chrome, style.c.text);
        },
      ),
    };
  }

  Widget _page(Color background, Color bar, Color text) => Scaffold(
    backgroundColor: background,
    appBar: AppBar(
      // What is below has the title.
      backgroundColor: bar,
      foregroundColor: text,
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
