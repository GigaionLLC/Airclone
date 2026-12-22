/// What the rest of the app knows about the macOS Style layout.
library;

import '../../state/app_layout.dart';
import '../../state/device_form.dart';
import '../layouts/layout_page.dart';
import '../layouts/layout_session.dart';
import '../layouts/layout_spec.dart';
import 'mac_keys.dart';
import 'mac_shell.dart';

final macSpec = LayoutSpec(
  keys: macKeys,
  shell: () => const LayoutPage(child: MacShell()),
  forms: const {DeviceForm.desktop, DeviceForm.web},
  windowTabs: true,
  parts: const {LayoutPart.iconView, LayoutPart.columnView},
  enter: (ref, {required keepTabs}) =>
      ref.read(layoutSessionProvider(AppLayout.mac).notifier).enter(),
  leave: (ref, {required keepTabs}) => ref
      .read(layoutSessionProvider(AppLayout.mac).notifier)
      .leave(keepTabs: keepTabs),
  sidebarName: 'Sidebar',
  favoritesName: 'Favorites',
);
