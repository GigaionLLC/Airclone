/// What the rest of the app knows about the Explorer layout.
library;

import '../../state/device_form.dart';
import '../commands/app_commands.dart' show explorerRenamesInPlace;
import '../layout_kit/text_size.dart';
import '../layouts/layout_page.dart';
import '../layouts/layout_spec.dart';
import '../restore_tabs_row.dart';
import '../settings_screen.dart' show TitleBarSettingsRow;
import 'explorer_form.dart';
import 'explorer_keys.dart';
import 'explorer_messages.dart';
import '../layout_kit/explorer_places_row.dart';
import '../layout_kit/show_open_folder_row.dart';
import 'explorer_session.dart';
import 'explorer_shell.dart';
import 'explorer_style.dart';
import 'explorer_theme.dart';

final explorerSpec = LayoutSpec(
  keys: explorerKeys,
  pageColors: (context) {
    final style = ExplorerStyle.of(context);
    return (background: style.content, bar: style.chrome, text: style.c.text);
  },
  shell: () =>
      const ExplorerMessages(child: LayoutPage(child: ExplorerShell())),
  forms: DeviceForm.values.toSet(),
  windowTabs: true,
  parts: const {
    LayoutPart.hiddenItems,
    LayoutPart.extensions,
    LayoutPart.checkBoxes,
    LayoutPart.compact,
    LayoutPart.previewPane,
  },
  settings: const [
    TitleBarSettingsRow(),
    RestoreTabsSettingsRow(),
    ShowOpenFolderSettingsRow(),
    ExplorerPlacesSettingsRow(),
  ],
  enter: (ref, {required keepTabs}) =>
      ref.read(explorerSessionProvider.notifier).enter(),
  leave: (ref, {required keepTabs}) =>
      ref.read(explorerSessionProvider.notifier).leave(keepTabs: keepTabs),
  // A television has sizes of its own for all of this.
  theme: (base, form) => form == DeviceForm.tv
      ? base
      : explorerTheme(
          base,
          touch: form == DeviceForm.phone || form == DeviceForm.tablet,
        ),
  titleBar: explorerTitleBar,
  isSolid: true,
  explorerViews: true,
  renamesInPlace: explorerRenamesInPlace,
);

/// As high and as colored as the row of tabs there.
final explorerTitleBar = TitleBarLook(
  height: (context) => scaledHeight(context, ExplorerSizing.mouse.tabStrip),
  color: (context) => ExplorerStyle.of(context).strip,
);
