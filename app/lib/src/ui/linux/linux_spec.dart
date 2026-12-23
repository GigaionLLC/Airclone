/// What the rest of the app knows about the Linux Style layout.
library;

import '../../state/app_layout.dart';
import '../../state/device_form.dart';
import '../layouts/layout_page.dart';
import '../layouts/layout_session.dart';
import '../layouts/layout_spec.dart';
import 'linux_keys.dart';
import 'linux_shell.dart';

final linuxSpec = LayoutSpec(
  keys: linuxKeys,
  shell: () => const LayoutPage(child: LinuxShell()),
  forms: const {DeviceForm.desktop, DeviceForm.web},
  windowTabs: true,
  parts: const {LayoutPart.iconView},
  namesBin: true,
  enter: (ref, {required keepTabs}) =>
      ref.read(layoutSessionProvider(AppLayout.linux).notifier).enter(),
  leave: (ref, {required keepTabs}) => ref
      .read(layoutSessionProvider(AppLayout.linux).notifier)
      .leave(keepTabs: keepTabs),
  sidebarName: 'Sidebar',
  favoritesName: 'Bookmarks',
);
