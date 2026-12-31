/// What is in the "..." menu of the narrow form: first what one looks for there,
/// then everything the wide form has in its menus.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/clipboard_controller.dart';
import '../commands/app_commands.dart';
import '../layout_kit/settings_page.dart';
import '../scan_from_desktop_sheet.dart';
import 'mac_icons.dart';
import 'mac_menu.dart';
import 'mac_menus.dart';
import 'mac_style.dart';
import 'mac_touch_form.dart';
import 'mac_touch_select.dart';

/// Settings on a page of their own: a dialog leaves too little of the width.
final macSettingsPage = AppCommand(
  id: AppCommands.settings.id,
  label: AppCommands.settings.label,
  icon: AppCommands.settings.icon,
  run: (s) {
    final style = MacStyle.of(s.context);
    showSettingsPage(
      s.context,
      background: style.content,
      bar: style.toolbar,
      text: style.name,
    );
  },
);

/// Takes remotes over from a computer that shows them as a QR code.
final _importQr = AppCommand(
  id: 'importQr',
  label: (_) => 'Import with a QR code\u2026',
  run: (s) => importConfigByQr(s.context),
);

final _everything = AppCommand(
  id: 'mac.everything',
  label: (_) => 'More',
  children: (_) => macMenuGroups(MacMenu.more),
);

List<List<AppCommand>> macCompactMore(CommandScope s) => s.remote == null
    ? [
        [
          AppCommands.addRemote,
          AppCommands.quickConnect,
          AppCommands.importRemotes,
          _importQr,
          AppCommands.encryptRemote,
          AppCommands.addLocation,
        ],
        [
          AppCommands.newTab,
          AppCommands.splitView,
          AppCommands.splitOrientation,
        ],
        [_everything],
        [macSettingsPage],
      ]
    : [
        [
          if (macIsTouch(s.ref)) MacTouchCommands.select,
          AppCommands.newFolder,
          AppCommands.uploadFile,
          if (s.ref.read(clipboardControllerProvider).isNotEmpty) ...[
            AppCommands.paste,
            AppCommands.undo,
            AppCommands.moveHere,
          ],
        ],
        [
          AppCommands.viewIcons,
          AppCommands.viewFolders,
          AppCommands.viewGallery,
        ],
        // Below the first few rows nobody would find the settings.
        [AppCommands.sort, macSettingsPage],
        [
          AppCommands.getInfo,
          AppCommands.pin,
          AppCommands.searchSubfolders,
          AppCommands.newTab,
          AppCommands.splitView,
          AppCommands.splitOrientation,
        ],
        [_everything],
      ];

/// The "..." button.
class MacCompactMore extends ConsumerWidget {
  const MacCompactMore({super.key, required this.title});

  /// What the menu is about.
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MacCompactButton(
    glyph: Glyph.more,
    label: 'More',
    words: false,
    onPressed: (button) {
      final s = CommandScope(context, ref);
      showMacMenuRows(
        context,
        macMenuRows(s, macCompactMore(s)),
        below: button,
        title: title,
      );
    },
  );
}
