---
type: "component"
name: "App glyphs and art"
status: "used by the macOS Style and Linux Style layouts"
description: "Our own icon set: how it is drawn, how to use it, and which glyph replaces which older icon."
---

# App glyphs and art

One icon set of our own for every platform and layout, drawn in code. Nothing in it is copied or traced from another set,
and it stays that way: draw a new shape from scratch, never from someone else's icon on screen. A sign everybody uses (a
magnifier, a bin, three linked dots) is fine; the way one company draws it is not. So `link` is two hooked links rather than
two halves with a bar, `rename` a file beside a text cursor rather than a cursor in a box, `sidebar` a filled pane rather than
one with small lines, and the `audio` picture one white note on orange rather than two on pink.

| Source | What it is |
| :--- | :--- |
| [`app_glyph.dart`](../../app/lib/src/ui/icons/app_glyph.dart) | `AppGlyph`, the widget for line icons, and `GlyphStyleScope`, which sets the style of a layout |
| [`glyphs.dart`](../../app/lib/src/ui/icons/glyphs.dart) | `Glyph`: every drawing, once, on a 24 grid |
| [`glyph_geometry.dart`](../../app/lib/src/ui/icons/glyph_geometry.dart) | The shapes and how they are fitted to pixels |
| [`command_glyphs.dart`](../../app/lib/src/ui/icons/command_glyphs.dart) | The glyph of each command, by id |
| [`app_art.dart`](../../app/lib/src/ui/icons/app_art.dart) | `AppArt`: colored pictures of files, folders and places |

## Using it

```dart
GlyphStyleScope(style: GlyphStyle.soft, child: ...)          // once per layout
AppGlyph(Glyph.copy, size: 16, accent: c.primary)            // size and color default to the IconTheme
AppGlyph(Glyph.eject, semanticLabel: 'Eject')                // only where no text says it
AppArt(Art.document, size: 48, mark: 'pdf', tint: ...)
```

- `sharp` has thin lines and tight corners, for the Windows-style layout; `soft` is heavier and rounder, for the Mac-style one;
  `bold` is the heaviest, for the Linux-style one. A contrast theme makes the first two heavier, never past what fits at 12 px.
  Folders are yellow in the first and blue in the second.
- Straight lines, circles and 45 degree slopes land on whole device pixels. `PixelSnap`, inside both widgets, moves the icon
  itself onto whole pixels, which it is often not at 125% or 150%. It does so when it paints, so an icon that is being
  scaled, or scrolled by part of a pixel, is softer until it is painted again.
- Thin curves and other slopes are drawn up to a fifth heavier than straight lines, or they look paler.
- Glyphs that point somewhere turn around in a right-to-left language. Art does not.
- A high-contrast theme gets heavier lines and no accent.

## Adding or changing a glyph

1. Keep to x and y from 3 to 21 (2.5 for wide things), and leave 3 between parallel lines, or they merge at 16.
2. Draw diagonals at 45 degrees where possible: other slopes look lighter when small.
3. Draw a cross as two lines through its middle point (three points each): that keeps it symmetric at every size.
4. Put what the command does in `accent`, the thing it does it to in the first list.
5. Run `flutter test test/icon_sheets_test.dart` and look at `build/icon_sheets`, the `zoom_16` sheets first. `zoom_25` and
   `zoom_30` are a 20 icon at 125% and 150%.
   `test/app_glyph_test.dart` checks that every glyph draws, fits, is centered and differs from all others.

## Which glyph replaces which icon

### Commands

`splitView` and `openOtherPane` are drawn by us in every layout, also where the rest is an icon font: its two columns read
as "columns" or "details".

| Command | Fluent icon (Explorer layout) | Material icon (other layouts) | Glyph |
| :--- | :--- | :--- | :--- |
| `new` | `add_20_regular` | `add` | `add` |
| `newFolder` | `folder_20_regular` | `create_new_folder_outlined` | `newFolder` |
| `uploadFile` | `arrow_upload_20_regular` | `upload_file_outlined` | `upload` |
| `uploadUrl` | `cloud_arrow_up_20_regular` | `cloud_download_outlined` | `cloudUpload` |
| `addRemote` | `cloud_add_20_regular` | `add_link` | `addRemote` |
| `encryptRemote` | `lock_closed_20_regular` | `enhanced_encryption_outlined` | `encrypt` |
| `addLocation` | `folder_add_20_regular` | `playlist_add` | `addToSidebar` |
| `cut` | `cut_20_regular` | `content_cut` | `cut` |
| `copy` | `copy_20_regular` | `copy_outlined` | `copy` |
| `paste` | `clipboard_paste_20_regular` | `content_paste` | `paste` |
| `pasteInto` | `clipboard_paste_20_regular` | - | `pasteInto` |
| `rename` | `rename_20_regular` | `drive_file_rename_outline` | `rename` |
| `share` | `share_20_regular` | `share_outlined` | `share` |
| `delete` | `delete_20_regular` | `delete_outline` | `delete` |
| `selectAll` | `select_all_on_20_regular` | `select_all` | `selectAll` |
| `selectNone` | `select_all_off_20_regular` | `deselect` | `selectNone` |
| `invertSelection` | `arrow_swap_20_regular` | `flip` | `invertSelection` |
| `open` | `folder_open_20_regular` | `folder_open_outlined` | `folderOpen` |
| `preview` | `eye_20_regular` | `visibility_outlined` | `preview` |
| `openWith` | `open_20_regular` | `open_in_new_outlined` | `openWith` |
| `openExternal` | `open_20_regular` | `open_in_new` | `openExternal` |
| `openNewTab` | `tab_add_20_regular` | `tab` | `newTab` |
| `openOtherPane` | `openInOtherPane` | `openInOtherPane` | `openInOtherPane` |
| `showInFolder` | `folder_arrow_up_20_regular` | `drive_folder_upload_outlined` | `showInFolder` |
| `reveal` | `folder_open_20_regular` | `folder_open_outlined` | `folderOpen` |
| `copyPath` | `link_20_regular` | `content_copy_outlined` | `link` |
| `publicLink` | `globe_arrow_up_20_regular` | `link_outlined` | `globe` |
| `checksums` | `number_symbol_20_regular` | `tag_outlined` | `checksum` |
| `showThumbnail` | `image_20_regular` | `cloud_download_outlined` | `image` |
| `properties` | `info_20_regular` | `info_outline` | `info` |
| `pin` | `pin_20_regular` | `push_pin` / `push_pin_outlined` | `pin` |
| `back` | `arrow_left_20_regular` | `arrow_back` | `arrowLeft` |
| `forward` | `arrow_right_20_regular` | `arrow_forward` | `arrowRight` |
| `up` | `arrow_up_20_regular` | `arrow_upward` | `arrowUp` |
| `refresh` | `arrow_clockwise_20_regular` | `refresh` | `refresh` |
| `editAddress` | `edit_20_regular` | `edit_outlined` | `edit` |
| `search` | `search_20_regular` | `search` | `search` |
| `searchSubfolders` | `document_search_20_regular` | `manage_search` | `searchFolder` |
| `testRemote` | `plug_connected_20_regular` | `wifi_tethering` | `testConnection` |
| `editRemote` | `settings_20_regular` | `tune` | `options` |
| `signInAgain` | `person_key_20_regular` | `login` | `signIn` |
| `duplicateRemote` | `document_copy_20_regular` | `copy_all_outlined` | `duplicate` |
| `deleteRemote` | `delete_20_regular` | `delete_outline` | `delete` |
| `removeLocation` | `subtract_circle_20_regular` | `playlist_remove` | `removeCircle` |
| `sort` | `arrow_sort_20_regular` | `swap_vert` | `sort` |
| `view` | `grid_20_regular` | `grid_view` | `viewIcons` |
| `view.icons168` | `square_20_regular` | `crop_square` | `viewHuge` |
| `view.icons128` | `image_20_regular` | `image_outlined` | `viewLarge` |
| `view.icons96` | `grid_20_regular` | `grid_view` | `viewIcons` |
| `view.icons72` | `grid_dots_20_regular` | `grid_on` | `viewSmall` |
| `view.columns` | `text_bullet_list_square_20_regular` | `view_list_outlined` | `viewShortList` |
| `view.list` | `apps_list_20_regular` | `view_headline` | `viewDetails` |
| `view.tiles` | `apps_list_detail_20_regular` | `view_module_outlined` | `viewTiles` |
| `view.media` | `image_multiple_20_regular` | `photo_library_outlined` | `photos` |
| `view.tree` | `text_bullet_list_tree_20_regular` | `account_tree_outlined` | `viewTree` |
| `thumbnails` | `image_20_regular` | `photo_outlined` | `image` |
| `showThumbnails` | `image_20_regular` | `photo_outlined` | `image` |
| `reloadThumbnails` | `arrow_clockwise_20_regular` | `refresh` | `refresh` |
| `loadAllThumbnails` | `arrow_download_20_regular` | `download_for_offline_outlined` | `download` |
| `rebuildThumbnails` | `broom_20_regular` | `delete_sweep_outlined` | `cleanUp` |
| `show` | `eye_20_regular` | `visibility_outlined` | `preview` |
| `navPane` | `panel_left_20_regular` | `vertical_split_outlined` | `sidebar` |
| `details` | `panel_right_20_regular` | `view_sidebar_outlined` | `detailsPane` |
| `splitView` | `splitView` | `splitView` | `splitView` |
| `transfer` | `arrow_swap_20_regular` | `swap_horiz` | `transfer` |
| `copyTo` | `copy_20_regular` | `copy_outlined` | `copyTo` |
| `moveTo` | `folder_arrow_right_20_regular` | `drive_file_move_outline` | `moveTo` |
| `copyToOther` | `copy_20_regular` | `copy_all` | `copyTo` |
| `moveToOther` | `folder_arrow_right_20_regular` | `drive_file_move_outline` | `moveTo` |
| `sync` | `arrow_sync_20_regular` | `sync` | `sync` |
| `setSyncSource` | `target_20_regular` | `my_location_outlined` | `target` |
| `syncToHere` | `folder_sync_20_regular` | `sync_outlined` | `folderSync` |
| `compare` | `branch_compare_20_regular` | `compare_arrows` | `compare` |
| `download` | `arrow_download_20_regular` | `download_outlined` | `download` |
| `compress` | `folder_zip_20_regular` | `folder_zip_outlined` | `compress` |
| `extractHere` | `archive_20_regular` | `unarchive_outlined` | `extractHere` |
| `extractTo` | `arrow_export_20_regular` | `drive_folder_upload_outlined` | `extractTo` |
| `listArchive` | `text_bullet_list_square_20_regular` | `list_alt_outlined` | `listArchive` |
| `folderSize` | `ruler_20_regular` | `straighten` | `folderSize` |
| `storageBreakdown` | `data_pie_20_regular` | `donut_small` | `storage` |
| `findDuplicates` | `document_multiple_20_regular` | `content_copy_outlined` | `findDuplicates` |
| `emptyTrash` | `bin_recycle_20_regular` | `delete_sweep_outlined` | `emptyTrash` |
| `networkStream` | `live_20_regular` | `sensors` | `stream` |
| `console`, `consoleTab` | `window_console_20_regular` | `terminal` | `console` |
| `mount` | `hard_drive_20_regular` | `usb` | `mount` |
| `serve` | `cast_20_regular` | `cast_connected` | `serve` |
| `savedTasks` | `clipboard_task_20_regular` | `checklist_rounded` | `tasks` |
| `backupWizard` | `cloud_sync_20_regular` | `backup_outlined` | `backup` |
| `bandwidth` | `top_speed_20_regular` | `speed` | `bandwidth` |
| `transfersPanel` | `arrow_bidirectional_left_right_20_regular` | `list_alt` | `transfers` |
| `palette` | `apps_list_20_regular` | `keyboard_command_key` | `palette` |
| `keyboardHelp` | `keyboard_20_regular` | `keyboard_outlined` | `keyboard` |
| `settings` | `settings_20_regular` | `settings_outlined` | `settings` |
| `newTab` | `tab_add_20_regular` | `add` | `newTab` |
| `duplicateTab` | `tab_desktop_multiple_20_regular` | `copy_all_outlined` | `duplicateTab` |
| `closeTab` | `dismiss_20_regular` | `close` | `close` |
| `reopenTab` | `history_20_regular` | `history` | `history` |

### Everywhere else in the Explorer layout

| Fluent icon | Where | Glyph |
| :--- | :--- | :--- |
| `add_16_regular`, `add_20_regular` | New tab, "Add a remote", drag label for a copy | `add` |
| `add_circle_32_regular` | Empty tile on the start page | `addCircle` |
| `apps_list_20_regular` | Status bar: details view | `viewDetails` |
| `arrow_clockwise_20_regular`, `arrow_clockwise_24_regular` | Refresh and retry | `refresh` |
| `arrow_left_16_regular`, `arrow_left_20_regular` | Back, and the arrow on a button | `arrowLeft` |
| `arrow_right_16_regular`, `arrow_right_20_regular` | Forward, the arrow on a button, drag label for a move | `arrowRight` |
| `arrow_up_20_regular` | Up | `arrowUp` |
| `arrow_swap_20_regular` | The Transfer menu | `transfer` |
| `checkbox_checked_20_regular` | Select mode | `select` |
| `checkmark_16_regular` | The choice that is on, in a menu | `check` |
| `checkmark_circle_20_regular` | Transfer done | `success` |
| `chevron_down_12_regular`, `chevron_down_20_regular` | Open a list, folded out, sorted down | `chevronDown` |
| `chevron_up_12_regular`, `chevron_up_20_regular` | Fold in, sorted up | `chevronUp` |
| `chevron_left_12_regular` | Scroll the tabs | `chevronLeft` |
| `chevron_right_12_regular` | Between crumbs, folded in, submenu | `chevronRight` |
| `cloud_16_regular`, `cloud_20_regular` | A remote | `cloud` |
| `cloud_20_filled` | A remote on a tab or in the path menu | `cloudFilled` |
| `cloud_dismiss_20_regular` | The remote cannot be reached | `cloudOff` |
| `desktop_20_regular`, `desktop_32_regular`; `phone_`, `tablet_`, `tv_` alike | The start page, by device (`ExplorerHomeIcon`) | `computer`, `phone` |
| `dismiss_12_regular`, `dismiss_16_regular`, `dismiss_20_regular` | Close, clear, stop | `close` |
| `dismiss_circle_20_regular` | Transfer canceled | `canceled` |
| `error_circle_20_regular` | Something failed | `error` |
| `folder_20_regular` | Search this folder | `folder` |
| `folder_20_filled` | A folder on a tab or in the path menu | `folderFilled` |
| `folder_open_20_regular` | Search the folders below | `folderOpen` |
| `folder_prohibited_20_regular` | No access to the folder | `folderBlocked` |
| `folder_arrow_left_20_regular` | `moveToOther` when the other side is on the left | `moveToLeft` |
| `arrow_up_16_regular`, `arrow_down_16_regular` | The arrow on a button when the other side is above or below | `moveUp`, `moveDown` for `moveToOther` |
| `hard_drive_20_regular` | A local disk | `drive` |
| `image_20_regular` | Status bar: large icons | `viewLarge` |
| `more_horizontal_20_regular` | What did not fit | `more` |
| `pause_20_regular` | Pause, paused | `pause` |
| `play_20_regular` | Resume | `play` |
| `pin_off_20_regular` | `pin` when it is pinned | `unpin` |
| `search_20_regular` | Search box | `search` |
| `warning_16_regular` | A note in the navigation pane | `warning` |
| `warning_20_filled` | Failed transfers | `warningFilled` |
| `window_console_20_regular` | The console, a console tab, a command in the address bar | `console` |

### Places under Copy to and Move to, and the pin

| Material icon | Glyph |
| :--- | :--- |
| `folder_open_outlined` | `folderOpen` |
| `push_pin_outlined` | `pin` |
| `push_pin` | `unpin` |
| `folder_outlined` | `folder` |
| `computer` | `drive` |
| `cloud_outlined` | `cloud` |

### Colored pictures

| `explorer_icons.dart` | Art |
| :--- | :--- |
| `folder`, `image`, `video`, `audio`, `archive`, `code`, `app`, `server`, `cloud`, `home`, `downloads` | the same name |
| `document` | `document`, or `sheet` for a spreadsheet; `tint` and `mark` as today |
| `blank` | `unknown` |
| `drive` | `drive`, or `systemDrive` for the one the computer starts from |
| `desktop` | `computer` |
| new | `folderOpen`, `folderPeek`, `removableDrive`, `network`, `phone` |

### What the Mac-style layout needs

| For | Glyph |
| :--- | :--- |
| Icon, list, column and gallery view | `viewIcons`, `viewList`, `viewColumns`, `viewGallery` |
| Group by | `group` |
| Share | `share` |
| Get Info | `info` |
| Quick Look | `preview` |
| Sidebar, preview pane | `sidebar`, `detailsPane` |
| Path bar, status bar | `pathBar`, `statusBar` |
| Eject | `eject` |
| Transfers | `transfers` |
| More, and the drawer button | `more`, `menu` |
| Unfold a row | `triangleRight`, `triangleDown` |
| Duplicate, new folder, view options | `duplicate`, `newFolder`, `options` |
| Favorites: home, desktop, documents, downloads, recents | `home`, `desktop`, `document`, `download`, `clock` |
| Favorites: pictures, videos, music | `image`, `video`, `audio` |
| Locations | `computer`, `drive`, `removableDrive`, `network`, `server`, `phone` |
| Cloud | `cloud` |
| Window buttons, where the app draws them | `windowMinimize`, `windowMaximize`, `windowRestore`, `close` |
