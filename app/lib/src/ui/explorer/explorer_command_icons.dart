import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';

import '../commands/app_commands.dart';
import '../icons/app_glyph.dart';
import '../icons/command_glyphs.dart';

/// The Fluent icon of each command, by its id. The commands themselves carry
/// the icons of the other layouts.
const Map<String, IconData> kExplorerCommandIcons = {
  // Making things.
  'new': FluentIcons.add_20_regular,
  'newFolder': FluentIcons.folder_20_regular,
  'uploadFile': FluentIcons.arrow_upload_20_regular,
  'uploadUrl': FluentIcons.cloud_arrow_up_20_regular,
  'addRemote': FluentIcons.cloud_add_20_regular,
  'quickConnect': FluentIcons.flash_20_regular,
  'importRemotes': FluentIcons.arrow_download_20_regular,
  'encryptRemote': FluentIcons.lock_closed_20_regular,
  'addLocation': FluentIcons.folder_add_20_regular,
  // The clipboard and the selection.
  'cut': FluentIcons.cut_20_regular,
  'copy': FluentIcons.copy_20_regular,
  'paste': FluentIcons.clipboard_paste_20_regular,
  'pasteInto': FluentIcons.clipboard_paste_20_regular,
  'rename': FluentIcons.rename_20_regular,
  'share': FluentIcons.share_20_regular,
  'delete': FluentIcons.delete_20_regular,
  'deleteForGood': FluentIcons.delete_dismiss_20_regular,
  'selectAll': FluentIcons.select_all_on_20_regular,
  'selectNone': FluentIcons.select_all_off_20_regular,
  'invertSelection': FluentIcons.arrow_swap_20_regular,
  // Opening and looking.
  'open': FluentIcons.folder_open_20_regular,
  'openFile': FluentIcons.open_20_regular,
  'preview': FluentIcons.eye_20_regular,
  'openWith': FluentIcons.open_20_regular,
  'openExternal': FluentIcons.open_20_regular,
  'openNewTab': FluentIcons.tab_add_20_regular,
  'showInFolder': FluentIcons.folder_arrow_up_20_regular,
  'reveal': FluentIcons.folder_open_20_regular,
  'openTerminal': FluentIcons.window_console_20_regular,
  'openTerminalHere': FluentIcons.window_console_20_regular,
  'copyPath': FluentIcons.link_20_regular,
  'publicLink': FluentIcons.globe_arrow_up_20_regular,
  'checksums': FluentIcons.number_symbol_20_regular,
  'showThumbnail': FluentIcons.image_20_regular,
  'properties': FluentIcons.info_20_regular,
  'pin': FluentIcons.pin_20_regular,
  // Getting around.
  'back': FluentIcons.arrow_left_20_regular,
  'forward': FluentIcons.arrow_right_20_regular,
  'up': FluentIcons.arrow_up_20_regular,
  'refresh': FluentIcons.arrow_clockwise_20_regular,
  'editAddress': FluentIcons.edit_20_regular,
  'search': FluentIcons.search_20_regular,
  'searchSubfolders': FluentIcons.document_search_20_regular,
  // Remotes and locations.
  'testRemote': FluentIcons.plug_connected_20_regular,
  'editRemote': FluentIcons.settings_20_regular,
  'signInAgain': FluentIcons.person_key_20_regular,
  'duplicateRemote': FluentIcons.document_copy_20_regular,
  'saveQuick': FluentIcons.save_20_regular,
  'disconnectQuick': FluentIcons.plug_disconnected_20_regular,
  'deleteRemote': FluentIcons.delete_20_regular,
  'removeLocation': FluentIcons.subtract_circle_20_regular,
  // Sort and view.
  'sort': FluentIcons.arrow_sort_20_regular,
  'groupBy': FluentIcons.group_list_20_regular,
  'view': FluentIcons.grid_20_regular,
  'view.icons168': FluentIcons.square_20_regular,
  'view.icons128': FluentIcons.image_20_regular,
  'view.icons96': FluentIcons.grid_20_regular,
  'view.icons72': FluentIcons.grid_dots_20_regular,
  'view.columns': FluentIcons.text_bullet_list_square_20_regular,
  'view.list': FluentIcons.apps_list_20_regular,
  'view.tiles': FluentIcons.apps_list_detail_20_regular,
  'view.content': FluentIcons.text_bullet_list_square_20_regular,
  'view.media': FluentIcons.image_multiple_20_regular,
  'view.tree': FluentIcons.text_bullet_list_tree_20_regular,
  'thumbnails': FluentIcons.image_20_regular,
  'thumbnailScope': FluentIcons.info_20_regular,
  'thumbnailsAll': FluentIcons.image_multiple_20_regular,
  'thumbnailsPictures': FluentIcons.image_20_regular,
  'thumbnailsOff': FluentIcons.document_20_regular,
  'thumbnailsNever': FluentIcons.image_off_20_regular,
  'reloadThumbnails': FluentIcons.arrow_clockwise_20_regular,
  'loadAllThumbnails': FluentIcons.arrow_download_20_regular,
  'rebuildThumbnails': FluentIcons.broom_20_regular,
  'show': FluentIcons.eye_20_regular,
  'navPane': FluentIcons.panel_left_20_regular,
  'details': FluentIcons.panel_right_20_regular,
  'compactView': FluentIcons.text_line_spacing_20_regular,
  'checkBoxes': FluentIcons.checkbox_checked_20_regular,
  'extensions': FluentIcons.rename_20_regular,
  'hiddenItems': FluentIcons.eye_off_20_regular,
  'previewPane': FluentIcons.panel_right_gallery_20_regular,
  'splitOrientation': FluentIcons.split_horizontal_20_regular,
  'splitAdaptive': FluentIcons.layout_cell_four_20_regular,
  'splitSideBySide': FluentIcons.layout_column_two_20_regular,
  'splitStacked': FluentIcons.layout_row_two_20_regular,
  // Transfers.
  'transfer': FluentIcons.arrow_swap_20_regular,
  'copyTo': FluentIcons.copy_20_regular,
  'moveTo': FluentIcons.folder_arrow_right_20_regular,
  'copyToOther': FluentIcons.copy_20_regular,
  'moveToOther': FluentIcons.folder_arrow_right_20_regular,
  'sync': FluentIcons.arrow_sync_20_regular,
  'setSyncSource': FluentIcons.target_20_regular,
  'syncToHere': FluentIcons.folder_sync_20_regular,
  'compare': FluentIcons.branch_compare_20_regular,
  'download': FluentIcons.arrow_download_20_regular,
  'compress': FluentIcons.folder_zip_20_regular,
  'extractHere': FluentIcons.archive_20_regular,
  'extractTo': FluentIcons.arrow_export_20_regular,
  'listArchive': FluentIcons.text_bullet_list_square_20_regular,
  // Tools for the open folder.
  'folderSize': FluentIcons.ruler_20_regular,
  'calculateFolder': FluentIcons.ruler_20_regular,
  'calculateFolderSizes': FluentIcons.ruler_20_regular,
  'undo': FluentIcons.arrow_undo_20_regular,
  'storageBreakdown': FluentIcons.data_pie_20_regular,
  'findDuplicates': FluentIcons.document_multiple_20_regular,
  'emptyTrash': FluentIcons.bin_recycle_20_regular,
  // The app.
  'networkStream': FluentIcons.live_20_regular,
  'console': FluentIcons.window_console_20_regular,
  'consoleTab': FluentIcons.window_console_20_regular,
  'mount': FluentIcons.hard_drive_20_regular,
  'serve': FluentIcons.cast_20_regular,
  'savedTasks': FluentIcons.clipboard_task_20_regular,
  'backupWizard': FluentIcons.cloud_sync_20_regular,
  'bandwidth': FluentIcons.top_speed_20_regular,
  'showTransfers': FluentIcons.arrow_bidirectional_up_down_20_regular,
  'transfersPanel': FluentIcons.arrow_bidirectional_left_right_20_regular,
  'palette': FluentIcons.apps_list_20_regular,
  'keyboardHelp': FluentIcons.keyboard_20_regular,
  'settings': FluentIcons.settings_20_regular,
  // Tabs.
  'newTab': FluentIcons.tab_add_20_regular,
  'duplicateTab': FluentIcons.tab_desktop_multiple_20_regular,
  'closeTab': FluentIcons.dismiss_20_regular,
  'reopenTab': FluentIcons.history_20_regular,
};

/// The places in the lists under Copy to and Move to have ids made from their
/// addresses, so those go by the icon they were given.
final Map<IconData, IconData> _places = {
  Icons.folder_open_outlined: FluentIcons.folder_open_20_regular,
  Icons.push_pin_outlined: FluentIcons.pin_20_regular,
  Icons.folder_outlined: FluentIcons.folder_20_regular,
  Icons.computer: FluentIcons.hard_drive_20_regular,
  Icons.cloud_outlined: FluentIcons.cloud_20_regular,
};

/// The icon of [c] as things are now, or null when it has none.
IconData? explorerCommandIcon(AppCommand c, CommandScope s) {
  final own = c.icon?.call(s);
  if (c.id == AppCommands.view.id) {
    // The button shows the view that is on.
    final on = AppCommands.views.where((v) => v.isOn!(s)).firstOrNull;
    if (on != null) return kExplorerCommandIcons[on.id] ?? own;
  }
  if (c.id == AppCommands.pin.id && own == Icons.push_pin) {
    return FluentIcons.pin_off_20_regular;
  }
  if (c.id == AppCommands.moveToOther.id && s.otherIs == AxisDirection.left) {
    return FluentIcons.folder_arrow_left_20_regular;
  }
  return kExplorerCommandIcons[c.id] ?? _places[own] ?? own;
}

/// How our own signs are drawn here, where they stand among those of the font.
const kExplorerGlyphStyle = GlyphStyle.sharp;

/// The sign of [c], or null when it has none: of our own set where the font has
/// nothing that says it. [size] and [color] are those around it unless given.
Widget? explorerCommandArt(
  AppCommand c,
  CommandScope s, {
  double? size,
  Color? color,
}) {
  final way = c.id == AppCommands.moveToOther.id ? s.otherIs : null;
  final glyph =
      c.glyph ??
      (way == AxisDirection.up || way == AxisDirection.down
          ? moveGlyph(way!, mirrored: false)
          : null);
  if (glyph != null) {
    return AppGlyph(
      glyph,
      size: size,
      color: color,
      style: kExplorerGlyphStyle,
    );
  }
  final icon = explorerCommandIcon(c, s);
  return icon == null ? null : Icon(icon, size: size, color: color);
}

/// An 18 px command icon.
class ExplorerCommandGlyph extends StatelessWidget {
  const ExplorerCommandGlyph(this.icon, {super.key, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Icon(icon, size: 18, color: color);
}
