/// Everything the user can do in a window, in one list. The command bar, its
/// "See more" menu, the right-click menus and the keyboard all read it.
library;

import '../../state/display_name.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config_import_dialog.dart';
import '../quick_connect_dialog.dart';
import '../../state/quick/quick_connections.dart';
import '../../rclone/models/job.dart';
import '../../rclone/models/remote.dart';
import '../../state/android_native.dart';
import '../../state/bookmarks_controller.dart';
import '../../state/browser_controller.dart';
import '../../state/bucket_folders.dart' show kChooseBucketFirst;
import '../../state/build_flavor.dart';
import '../../state/clipboard_controller.dart';
import '../../state/device_form.dart';
import '../../state/file_undo.dart';
import '../../state/folder_sizes.dart';
import '../folder_size_cell.dart';
import '../undo_action.dart';
import '../../state/explorer_view.dart';
import '../../state/archive_command.dart';
import '../../state/host_platform.dart';
import '../../state/in_browser.dart';
import '../../state/layout_options.dart';
import '../../state/local_locations.dart';
import '../../state/mount_policy.dart';
import '../../state/open_external.dart';
import '../../state/open_terminal.dart';
import '../../state/pane_layout.dart';
import '../../state/reconnect.dart';
import '../../state/remotes_provider.dart';
import '../../state/serve_policy.dart';
import '../../state/shell_layout.dart';
import '../../state/sync_source.dart';
import '../../state/transfers_list.dart';
import '../../state/window_tabs.dart';
import '../add_remote_dialog.dart';
import '../archive_dialogs.dart';
import '../backup_wizard.dart';
import '../bandwidth_control.dart';
import '../browser_transfer_actions.dart';
import '../column_header.dart' show SortKey;
import '../encrypt_remote_dialog.dart';
import '../folder_tools.dart';
import '../go_to_folder_dialog.dart';
import '../icons/glyphs.dart' show Glyph;
import '../layouts/layout_spec.dart';
import '../mount_panel.dart';
import '../network_stream_dialog.dart';
import '../new_folder_action.dart';
import '../open_external_action.dart';
import '../pane_drag.dart' show joinPath;
import '../paste_action.dart';
import '../serve_panel.dart';
import '../settings_screen.dart';
import '../shell/remote_actions.dart';
import '../shell/remote_actions.dart' as remotes show duplicateRemote;
import '../shell/sidebar_actions.dart';
import '../shortcuts_dialog.dart';
import '../storage_breakdown.dart';
import '../sync_here_action.dart';
import '../tasks_panel.dart';
import '../theme/tokens.dart';
import '../touch.dart' show textEditingHasFocus;
import '../layout_kit/places.dart' show orderedBookmarksProvider, placeKey;
import '../layout_kit/side_order.dart' as side_order show removeLocation;
import 'archive_actions.dart';
import 'command.dart';
import 'console_commands.dart';
import 'entry_target.dart';
import 'home_folder.dart';
import 'file_actions.dart';
import 'more_commands.dart';
import 'open_terminal_action.dart';
import 'primary_key.dart';
import 'file_actions.dart'
    as actions
    show findDuplicates, pasteInto, showInFolder;
import 'side_panes.dart';
import 'split_commands.dart';
import 'thumbnail_commands.dart';

export 'command.dart';
export 'more_commands.dart' show MoreCommands;

abstract final class AppCommands {
  // -- Making things ----------------------------------------------------------

  static final newFolder = AppCommand(
    id: 'newFolder',
    label: (_) => 'Folder',
    icon: (_) => Icons.create_new_folder_outlined,
    blocked: _noFolder,
    run: (s) => s.spec.newFolder != null
        ? s.spec.newFolder!(s)
        : createFolderIn(s.context, s.ref, s.pane),
  );

  static final uploadFile = AppCommand(
    id: 'uploadFile',
    label: (_) => 'Upload file…',
    icon: (_) => Icons.upload_file_outlined,
    // Elsewhere the computer's own files are places like any other.
    applies: (_) => HostPlatform.isWeb,
    blocked: _noFolder,
    run: (s) =>
        uploadFromBrowser(s.context, s.ref, s.remote!, s.state.openFolder),
  );

  static final uploadUrl = AppCommand(
    id: 'uploadUrl',
    label: (_) => 'Upload from URL…',
    icon: (_) => Icons.cloud_download_outlined,
    blocked: _noFolder,
    run: (s) => showCopyUrlDialog(s.context, s.ref, s.pane),
  );

  static final addRemote = AppCommand(
    id: 'addRemote',
    label: (_) => 'Add a remote…',
    icon: (_) => Icons.add_link,
    run: (s) => showAddRemoteDialog(s.context),
  );

  /// Opens a server without saving it.
  static final quickConnect = AppCommand(
    id: 'quickConnect',
    label: (_) => 'Quick Connect…',
    icon: (_) => Icons.bolt,
    applies: (s) => s.ref.read(quickConnectAllowedProvider),
    run: (s) => showQuickConnect(s.context),
  );

  /// From a config of rclone, or from FileZilla, WinSCP or Cyberduck.
  static final importRemotes = AppCommand(
    id: 'importRemotes',
    label: (_) => 'Import remotes…',
    icon: (_) => Icons.file_download_outlined,
    // An import needs a backup first, which the Web UI cannot make.
    applies: (s) => !s.ref.read(inBrowserProvider),
    run: (s) => showConfigImportDialog(s.context),
  );

  static final encryptRemote = AppCommand(
    id: 'encryptRemote',
    label: (_) => 'Encrypt a remote…',
    icon: (_) => Icons.enhanced_encryption_outlined,
    run: (s) => showEncryptRemoteDialog(s.context),
  );

  static final addLocation = AppCommand(
    id: 'addLocation',
    label: (s) => 'Add a folder to the ${s.spec.sidebarName.toLowerCase()}…',
    icon: (_) => Icons.playlist_add,
    // Neither has a picker that can grant a folder of the device.
    applies: (_) => !HostPlatform.isIOS && !HostPlatform.isWeb,
    run: (s) => addFolderViaPicker(s.ref),
  );

  static final newMenu = AppCommand(
    id: 'new',
    label: (_) => 'New',
    icon: (_) => Icons.add,
    children: (_) => [
      [newFolder],
      [uploadFile, uploadUrl],
      [addRemote, quickConnect, importRemotes, encryptRemote, addLocation],
    ],
  );

  // -- The clipboard and the selection ----------------------------------------

  static final cut = AppCommand(
    id: 'cut',
    label: (_) => 'Cut',
    icon: (_) => Icons.content_cut,
    blocked: (s) => _nothing(s, 'cut'),
    run: (s) => stageGroups(
      s.context,
      s.ref,
      s.remote!,
      s.groups,
      s.clicked,
      cut: true,
    ),
  );

  static final copy = AppCommand(
    id: 'copy',
    label: (_) => 'Copy',
    icon: (_) => Icons.copy_outlined,
    blocked: (s) => _nothing(s, 'copy'),
    run: (s) => stageGroups(
      s.context,
      s.ref,
      s.remote!,
      s.groups,
      s.clicked,
      cut: false,
    ),
  );

  static final undo = AppCommand(
    id: 'undo',
    label: (s) => s.ref.read(undoHistoryProvider).firstOrNull?.label ?? 'Undo',
    icon: (_) => Icons.undo,
    applies: (s) =>
        s.ref.read(undoHistoryProvider).isNotEmpty &&
        !s.ref.read(undoRunningProvider),
    run: (s) => undoFileAction(s.context, s.ref),
  );

  static final paste = AppCommand(
    id: 'paste',
    label: (_) => 'Paste',
    icon: (_) => Icons.content_paste,
    blocked: (s) =>
        _noFolder(s) ??
        _pasteBlocked(s, (remote: s.remote!, path: s.state.openFolder)),
    run: (s) => actions.pasteInto(
      s.context,
      s.ref,
      s.pane,
      s.state,
      s.remote!,
      s.state.openFolder,
    ),
  );

  /// Paste, but the originals go away, however they came on the clipboard.
  static final moveHere = AppCommand(
    id: 'moveHere',
    label: (_) => 'Move here',
    icon: (_) => Icons.drive_file_move_outline,
    applies: (s) => s.ref.read(clipboardControllerProvider).isNotEmpty,
    blocked: (s) =>
        _noFolder(s) ??
        _pasteBlocked(s, (
          remote: s.remote!,
          path: s.state.openFolder,
        ), move: true),
    run: (s) => actions.pasteInto(
      s.context,
      s.ref,
      s.pane,
      s.state,
      s.remote!,
      s.state.openFolder,
      move: true,
    ),
  );

  /// A copy of each beside it, under a name of its own.
  static final duplicate = AppCommand(
    id: 'duplicate',
    label: (_) => 'Duplicate',
    icon: (_) => Icons.control_point_duplicate,
    blocked: (s) => _nothing(s, 'duplicate'),
    run: (s) => duplicateGroups(s.context, s.ref, s.pane, s.remote!, s.groups),
  );

  /// Paste from the menu of a folder or place: into it, not beside it.
  static final pasteInto = AppCommand(
    id: 'pasteInto',
    label: (_) => 'Paste',
    icon: paste.icon,
    applies: (s) =>
        _oneFolder(s) && s.ref.read(clipboardControllerProvider).isNotEmpty,
    blocked: (s) => _pasteBlocked(s, s.folder!),
    run: (s) {
      final to = s.folder!;
      // A place can be on another remote than the pane, whose listing then
      // says nothing about the names already there.
      return s.place == null
          ? actions.pasteInto(
              s.context,
              s.ref,
              s.pane,
              s.state,
              to.remote,
              to.path,
            )
          : pasteClipboardIntoFolder(
              s.context,
              s.ref,
              destRemote: to.remote,
              destPath: to.path,
              refreshPaneIndex: s.pane,
            );
    },
  );

  static final rename = AppCommand(
    id: 'rename',
    label: (_) => 'Rename',
    icon: (_) => Icons.drive_file_rename_outline,
    blocked: (s) => s.one == null ? 'Select one item to rename' : null,
    run: (s) => s.spec.renamesInPlace?.call(s) ?? false
        ? askExplorerFiles(s.ref, s.pane, ExplorerFileAsk.rename)
        : renameEntry(
            s.context,
            s.ref,
            s.pane,
            s.remote!,
            s.one!,
            endOf: s.spec.parts.contains(LayoutPart.extensions)
                ? (f) => hiddenEnd(f, s.ref.read(layoutOptionsProvider))
                : null,
          ),
  );

  /// The one button for passing something on: the share sheet of a phone, and
  /// everywhere else a public link.
  static final share = AppCommand(
    id: 'share',
    label: (_) => 'Share',
    icon: (_) => Icons.share_outlined,
    blocked: (s) {
      if (s.one == null) return 'Select one item to share';
      if (_hasShareSheet && s.oneFile != null) return null;
      if (s.remote!.isLocal) {
        return _hasShareSheet
            ? 'Folders on this device cannot be shared'
            : 'Only items on a remote can be shared';
      }
      final can = s.featuresOf(s.remote!);
      if (can == null) return 'It is not known yet if this remote can share';
      return can['PublicLink'] == true
          ? null
          : 'This remote cannot make public links';
    },
    run: (s) => _hasShareSheet && s.oneFile != null
        ? openFileInAnotherApp(
            s.context,
            s.ref,
            s.remote!,
            s.one!.parentPath,
            s.one!.file,
            mode: ExternalOpenMode.share,
          )
        : publicLinkFor(s.context, s.ref, s.state, s.one!),
  );

  static final delete = AppCommand(
    id: 'delete',
    label: (s) => s.spec.namesBin && s.binName != null
        ? 'Move to ${s.binName}'
        : 'Delete',
    icon: (_) => Icons.delete_outline,
    danger: true,
    blocked: (s) => _nothing(s, 'delete'),
    run: _delete,
  );

  /// Past the bin, and always with the question. Where there is no bin, the same
  /// as [delete].
  static final deleteForGood = AppCommand(
    id: 'deleteForGood',
    label: (_) => 'Delete permanently',
    icon: (_) => Icons.delete_forever_outlined,
    danger: true,
    blocked: (s) => _nothing(s, 'delete'),
    run: (s) => _delete(s, forGood: true),
  );

  static Future<void> _delete(CommandScope s, {bool forGood = false}) =>
      deleteGroups(
        s.context,
        s.ref,
        s.pane,
        s.remote!,
        s.groups,
        listing: (folder) => s.one?.parentPath == folder
            ? s.one!.siblings
            : s.state.childrenOf(folder),
        forGood: forGood,
      );

  static final selectAll = AppCommand(
    id: 'selectAll',
    label: (_) => 'Select all',
    icon: (_) => Icons.select_all,
    blocked: _nothingToSelect,
    run: (s) => s.controller.selectAll(),
  );

  static final selectNone = AppCommand(
    id: 'selectNone',
    label: (_) => 'Select none',
    icon: (_) => Icons.deselect,
    blocked: (s) => s.state.hasSelection ? null : 'Nothing is selected',
    run: (s) => s.controller.clearSelection(),
  );

  static final invertSelection = AppCommand(
    id: 'invertSelection',
    label: (_) => 'Invert selection',
    icon: (_) => Icons.flip,
    blocked: _nothingToSelect,
    run: (s) => s.controller.invertSelection(),
  );

  // -- Opening and looking ----------------------------------------------------

  static final open = AppCommand(
    id: 'open',
    label: (_) => 'Open',
    icon: (_) => Icons.folder_open_outlined,
    applies: (s) => s.place != null || _onlyFolders(s),
    blocked: (s) => s.folders.length == 1 ? null : 'Select one folder to open',
    run: (s) => s.tabs.enabled
        ? s.controller.goTo(s.folder!.remote, s.folder!.path)
        : s.place == null
        ? s.controller.navigateTo(s.folder!.path)
        : s.controller.open(s.folder!.remote, path: s.folder!.path),
  );

  /// What Enter does in most file managers: opens a folder, previews a file.
  /// For the key tables; menus have [open] and [preview].
  static final openItem = AppCommand(
    id: 'openItem',
    label: (_) => 'Open',
    icon: open.icon,
    applies: (s) => open.applies(s) || preview.applies(s),
    blocked: (s) => open.applies(s) ? open.blocked(s) : null,
    run: (s) => open.applies(s)
        ? open.call(s)
        : s.spec.opensArchives && listArchive.applies(s)
        ? listArchive.call(s)
        : preview.call(s),
  );

  /// Opens a file as Windows does, see [openFileEntry]. Where menus have it,
  /// [openWith] says nothing new.
  static final openFile = AppCommand(
    id: 'openFile',
    label: (_) => 'Open',
    icon: (_) => Icons.open_in_new_outlined,
    applies: (s) => s.spec.explorerViews && s.oneFile != null,
    run: (s) => openFileEntry(
      s.context,
      s.state,
      s.oneFile!,
      ref: s.ref,
      index: s.pane,
    ),
  );

  static final preview = AppCommand(
    id: 'preview',
    label: (_) => 'Preview',
    icon: (_) => Icons.visibility_outlined,
    applies: (s) =>
        s.oneFile != null || s.spec.quickLook != null && s.files.isNotEmpty,
    run: (s) => s.spec.quickLook != null
        ? s.spec.quickLook!(s)
        : previewEntry(
            s.context,
            s.state,
            s.oneFile!,
            ref: s.ref,
            index: s.pane,
          ),
  );

  static final openWith = AppCommand(
    id: 'openWith',
    label: (_) => 'Open with default app',
    icon: (_) => Icons.open_in_new_outlined,
    applies: (s) =>
        s.oneFile != null && s.remote!.isLocal && HostPlatform.isDesktop,
    run: (s) => openInDefaultApp(
      s.context,
      s.ref,
      localOsPath(s.remote, s.oneFile!.path)!,
    ),
  );

  static final openExternal = AppCommand(
    id: 'openExternal',
    label: (_) => '$openExternallyLabel…',
    icon: (_) => Icons.open_in_new,
    // A local file on a desktop has [openWith] instead.
    applies: (s) =>
        s.oneFile != null &&
        canOpenExternally &&
        !(s.remote!.isLocal && HostPlatform.isDesktop),
    run: (s) => openFileInAnotherApp(
      s.context,
      s.ref,
      s.remote!,
      s.oneFile!.parentPath,
      s.oneFile!.file,
    ),
  );

  static final openNewTab = AppCommand(
    id: 'openNewTab',
    label: (s) => s.folders.length > 1 ? 'Open in new tabs' : 'Open in new tab',
    icon: (_) => Icons.tab,
    applies: (s) => s.place != null || _onlyFolders(s),
    run: (s) async {
      for (final (i, f) in s.folders.indexed) {
        if (s.tabs.enabled) {
          s.ref
              .read(windowTabsProvider.notifier)
              .openNew(
                remote: f.remote,
                path: f.path,
                background: i > 0 || s.spec.tabsOpenBehind,
              );
        } else {
          s.controller.newTab();
          await s.controller.open(f.remote, path: f.path);
        }
      }
    },
  );

  static final openOtherPane = AppCommand(
    id: 'openOtherPane',
    label: (_) => 'Open on the other side',
    glyph: Glyph.openInOtherPane,
    applies: (s) => s.place != null || _onlyFolders(s),
    blocked: (s) {
      if (s.folders.length > 1) return 'Select one folder';
      return s.split ? null : splitBlocked(s);
    },
    run: (s) => openOnOtherSide(
      s.context,
      s.ref,
      s.pane,
      s.folder!.remote,
      s.folder!.path,
    ),
  );

  static final showInFolder = AppCommand(
    id: 'showInFolder',
    label: (_) => 'Show in folder',
    icon: (_) => Icons.drive_folder_upload_outlined,
    applies: (s) => s.state.search.inSubfolders && s.one != null,
    run: (s) => actions.showInFolder(
      s.context,
      s.ref,
      s.pane,
      s.one!,
      rowHeight: AircloneTheme.rowHeightOf(s.context),
    ),
  );

  static final reveal = AppCommand(
    id: 'reveal',
    label: (_) => revealLabel(defaultTargetPlatform),
    icon: (_) => Icons.folder_open_outlined,
    applies: (s) =>
        s.one != null &&
        s.remote!.isLocal &&
        HostPlatform.isDesktop &&
        subprocessAllowedHere,
    run: (s) =>
        revealInFiles(s.context, s.ref, localOsPath(s.remote, s.one!.path)!),
  );

  /// In the one folder that is meant.
  static final openTerminal = AppCommand(
    id: 'openTerminal',
    label: (_) => 'Open in Terminal',
    icon: (_) => Icons.terminal,
    applies: (s) => _terminalIn(s, s.folder),
    blocked: (s) => s.ref.read(openTerminalBlockedProvider),
    run: (s) => openTerminalAt(s.context, s.ref, s.folder!),
  );

  /// In the open folder, whatever is selected in it. For the menus of the window.
  static final openTerminalHere = AppCommand(
    id: 'openTerminalHere',
    label: openTerminal.label,
    icon: openTerminal.icon,
    applies: (s) => _terminalIn(s, _openFolder(s)),
    blocked: openTerminal.blocked,
    run: (s) => openTerminalAt(s.context, s.ref, _openFolder(s)!),
  );

  static final copyPath = AppCommand(
    id: 'copyPath',
    label: (_) => 'Copy as path',
    icon: (_) => Icons.content_copy_outlined,
    blocked: (s) => s.groups.isEmpty && s.place == null ? _noFolder(s) : null,
    run: (s) {
      final at = s.place?.remote ?? s.remote!;
      return copyPaths(s.ref, at, [
        for (final g in s.groups)
          for (final f in g.files) joinPath(g.parentPath, f.name),
        if (s.groups.isEmpty) s.folder!.path,
      ]);
    },
  );

  static final publicLink = AppCommand(
    id: 'publicLink',
    label: (_) => 'Get public link',
    icon: (_) => Icons.link_outlined,
    applies: (s) =>
        s.one != null && s.featuresOf(s.remote!)?['PublicLink'] == true,
    run: (s) => publicLinkFor(s.context, s.ref, s.state, s.one!),
  );

  static final checksums = AppCommand(
    id: 'checksums',
    label: (_) => 'Checksums…',
    icon: (_) => Icons.tag_outlined,
    applies: (s) => s.oneFile != null,
    run: (s) => checksumsOf(s.context, s.ref, s.state, s.oneFile!),
  );

  static final showThumbnail = ThumbnailCommands.showOne;

  /// The details pane is where the app shows them; there is no dialog.
  static final properties = AppCommand(
    id: 'properties',
    label: (_) => 'Properties',
    icon: (_) => Icons.info_outline,
    whileTyping: true,
    blocked: (s) => s.groups.isEmpty ? _noFolder(s) : null,
    run: (s) => _sidePanes(s).show(SidePane.details, true),
  );

  static final getInfo = AppCommand(
    id: 'getInfo',
    label: (s) => s.spec.infoName,
    icon: (_) => Icons.info_outline,
    whileTyping: true,
    blocked: properties.blocked,
    run: (s) =>
        s.spec.showInfo == null ? properties.call(s) : s.spec.showInfo!(s),
  );

  static final AppCommand pin = AppCommand(
    id: 'pin',
    label: (s) => _pinned(s)
        ? 'Unpin from ${s.spec.favoritesName}'
        : 'Pin to ${s.spec.favoritesName}',
    icon: (s) => _pinned(s) ? Icons.push_pin : Icons.push_pin_outlined,
    applies: (s) => s.folder != null && (_pinned(s) || !_isKnownFolder(s)),
    blocked: (s) =>
        s.folder!.remote.temporary ? 'Save this connection first' : null,
    run: (s) => toggleFavorite(s.ref, s.folder!.remote, s.folder!.path),
    // The open folder, whatever is selected in it. A second press leaves it.
    byKey: (s) {
      final at = CommandScope(s.context, s.ref, pane: s.pane, background: true);
      if (at.folder != null && !at.folder!.remote.temporary && !_pinned(at)) {
        pin.call(at);
      }
    },
  );

  // -- Getting around ---------------------------------------------------------

  static final back = AppCommand(
    id: 'back',
    label: (_) => 'Back',
    icon: (_) => Icons.arrow_back,
    whileTyping: true,
    blocked: (s) =>
        s.controller.canBack ? null : 'There is nothing to go back to',
    run: (s) => s.controller.back(),
  );

  static final forward = AppCommand(
    id: 'forward',
    label: (_) => 'Forward',
    icon: (_) => Icons.arrow_forward,
    whileTyping: true,
    blocked: (s) =>
        s.controller.canForward ? null : 'There is nothing to go forward to',
    run: (s) => s.controller.forward(),
  );

  static final up = AppCommand(
    id: 'up',
    label: (_) => 'Up',
    icon: (_) => Icons.arrow_upward,
    whileTyping: true,
    blocked: (s) =>
        (s.tabs.enabled ? s.remote == null : s.state.segments.isEmpty)
        ? 'This is already the top folder'
        : null,
    run: (s) {
      if (!s.tabs.enabled) return s.controller.up();
      return switch (folderAround(s.ref, s.state)) {
        (final remote, final path) => s.controller.goTo(remote, path),
        null => s.controller.upOrHome(),
      };
    },
  );

  static final refresh = AppCommand(
    id: 'refresh',
    label: (_) => 'Refresh',
    icon: (_) => Icons.refresh,
    whileTyping: true,
    // The start page shows disks, which come and go.
    blocked: (s) => s.state.activeIsConsole ? _noFolder(s) : null,
    run: (s) => refreshPane(s.ref, s.pane),
  );

  static final editAddress = AppCommand(
    id: 'editAddress',
    label: (_) => 'Edit address',
    icon: (_) => Icons.edit_outlined,
    whileTyping: true,
    // This PC has an address too, where a path can be typed.
    blocked: (s) => s.tabs.enabled ? null : _noFolder(s),
    run: (s) => s.ref.read(pathEditRequestProvider(s.pane).notifier).state++,
  );

  static final goToFolder = AppCommand(
    id: 'goToFolder',
    label: (_) => 'Go to folder…',
    icon: (_) => Icons.drive_file_move_rtl_outlined,
    whileTyping: true,
    run: (s) => s.spec.goToFolder == null
        ? showGoToFolderDialog(s.context, s.ref, s.pane)
        : s.spec.goToFolder!(s),
  );

  static final search = AppCommand(
    id: 'search',
    label: (_) => 'Search this folder',
    icon: (_) => Icons.search,
    whileTyping: true,
    run: (s) => s.ref.read(paneFilterFocusProvider(s.pane)).requestFocus(),
  );

  static final searchSubfolders = AppCommand(
    id: 'searchSubfolders',
    label: (_) => 'Search here and in subfolders',
    icon: (_) => Icons.manage_search,
    whileTyping: true,
    blocked: _noFolder,
    run: (s) {
      s.controller.setSearchScope(SearchScope.subfolders);
      s.ref.read(paneFilterFocusProvider(s.pane)).requestFocus();
    },
  );

  static AppCommand _region(String id, String label, {required bool back}) =>
      AppCommand(
        id: id,
        label: (_) => label,
        whileTyping: true,
        part: LayoutPart.regions,
        applies: (s) => s.spec.goToRegion != null,
        run: (s) => s.spec.goToRegion!(s, back: back),
      );

  static final nextRegion = _region(
    'nextRegion',
    'Next part of the window',
    back: false,
  );
  static final previousRegion = _region(
    'previousRegion',
    'Previous part of the window',
    back: true,
  );

  // -- Remotes and locations --------------------------------------------------

  static final testRemote = AppCommand(
    id: 'testRemote',
    label: (_) => 'Test connection',
    icon: (_) => Icons.wifi_tethering,
    applies: _onCloud,
    run: (s) => runConnectionTest(s.context, s.ref, s.place!.remote),
  );

  static final saveQuick = AppCommand(
    id: 'saveQuick',
    label: (_) => 'Save this connection…',
    icon: (_) => Icons.bookmark_add_outlined,
    applies: (s) => _quick(s) != null,
    run: (s) => saveQuickConnection(s.context, s.ref, _quick(s)!),
  );

  static final disconnectQuick = AppCommand(
    id: 'disconnectQuick',
    label: (_) => 'Disconnect',
    icon: (_) => Icons.eject_outlined,
    applies: (s) => _quick(s) != null,
    run: (s) => askDisconnectQuick(s.context, s.ref, _quick(s)!),
  );

  static final editRemote = AppCommand(
    id: 'editRemote',
    label: (_) => 'Edit connection…',
    icon: (_) => Icons.tune,
    applies: _onSaved,
    run: (s) => showEditRemoteDialog(s.context, s.place!.remote),
  );

  static final signInAgain = AppCommand(
    id: 'signInAgain',
    label: (_) => 'Sign in again…',
    icon: (_) => Icons.login,
    applies: (s) =>
        _onSaved(s) &&
        s.ref.read(remoteUsesSignInProvider(s.place!.remote.type)),
    run: (s) => showReconnectRemoteDialog(s.context, s.place!.remote),
  );

  static final duplicateRemote = AppCommand(
    id: 'duplicateRemote',
    label: (_) => 'Duplicate remote…',
    icon: (_) => Icons.copy_all_outlined,
    applies: _onSaved,
    run: (s) => remotes.duplicateRemote(s.context, s.ref, s.place!.remote),
  );

  static final deleteRemote = AppCommand(
    id: 'deleteRemote',
    label: (_) => 'Delete remote',
    icon: (_) => Icons.delete_outline,
    danger: true,
    applies: _onSaved,
    run: (s) => confirmDeleteRemote(s.context, s.ref, s.place!.remote),
  );

  static final removeLocation = AppCommand(
    id: 'removeLocation',
    label: (s) => 'Remove from ${s.spec.sidebarName.toLowerCase()}',
    icon: (_) => Icons.playlist_remove,
    applies: (s) => s.place?.kind == PlaceKind.location,
    run: (s) => side_order.removeLocation(s.ref, s.place!.remote.fs),
  );

  // -- Sort and view ----------------------------------------------------------

  static HitColumn? _hitColumn(SortKey? key) => switch (key) {
    SortKey.name => HitColumn.name,
    SortKey.size => HitColumn.size,
    SortKey.type || null => HitColumn.type,
    SortKey.modified => null,
  };

  /// Without a [key], by type, which not every layout can do.
  static AppCommand _sortBy(SortKey? key, String id, String label) =>
      AppCommand(
        id: id,
        label: (_) => label,
        mark: CommandMark.radio,
        applies: (s) =>
            key != null || s.spec.explorerViews || s.spec.sortsByType,
        blocked: (s) => key == SortKey.modified && s.state.search.inSubfolders
            ? 'A search does not read the dates'
            : null,
        isOn: (s) => s.state.search.inSubfolders
            ? s.state.search.order?.by == _hitColumn(key)
            : _sortedBy(s) == key,
        run: (s) {
          if (s.state.search case PaneSearch(
            inSubfolders: true,
            :final order,
          )) {
            if (_hitColumn(key) case final by?) {
              s.controller.sortSearch(
                by,
                up: s.spec.explorerViews && order?.by != by
                    ? null
                    : order?.up ?? true,
              );
            }
            return;
          }
          if (_sortedBy(s) == key) return;
          if (s.spec.explorerViews) {
            s.ref.read(explorerViewProvider.notifier).sortBy(s.pane, key);
            return;
          }
          s.controller.setSort(
            key ?? SortKey.type,
            ascending: s.spec.newestFirst
                ? key == SortKey.name || key == null
                : s.state.ascending,
          );
        },
      );

  static AppCommand _direction(bool up) => AppCommand(
    id: up ? 'sortAscending' : 'sortDescending',
    label: (_) => up ? 'Ascending' : 'Descending',
    mark: CommandMark.radio,
    isOn: (s) => s.state.search.inSubfolders
        ? s.state.search.order?.up == up
        : _sortsUp(s) == up,
    run: (s) {
      if (s.state.search case PaneSearch(inSubfolders: true, :final order)) {
        s.controller.sortSearch(order?.by ?? HitColumn.name, up: up);
        return;
      }
      if (_sortsUp(s) == up) return;
      s.spec.explorerViews
          ? s.ref
                .read(explorerViewProvider.notifier)
                .sortBy(s.pane, _sortedBy(s))
          : s.controller.setSort(s.state.sortKey);
    },
  );

  static final sortName = _sortBy(SortKey.name, 'sortName', 'Name');
  static final sortModified = _sortBy(
    SortKey.modified,
    'sortModified',
    'Date modified',
  );
  static final sortType = _sortBy(null, 'sortType', 'Type');
  static final sortSize = _sortBy(SortKey.size, 'sortSize', 'Size');
  static final sortAscending = _direction(true);
  static final sortDescending = _direction(false);

  static final sort = AppCommand(
    id: 'sort',
    label: (s) => s.background ? 'Sort by' : 'Sort',
    icon: (_) => Icons.swap_vert,
    blocked: (s) => s.remote == null ? 'Open a folder to sort it' : null,
    children: (s) => [
      [sortName, sortModified, sortType, sortSize],
      [sortAscending, sortDescending],
      // The menu of the folder has it beside this one.
      if (s.spec.explorerViews && !s.background) [groupBy],
    ],
  );

  static final AppCommand groupBy = AppCommand(
    id: 'groupBy',
    label: (_) => 'Group by',
    icon: (_) => Icons.segment,
    applies: (s) => s.spec.explorerViews,
    blocked: (s) {
      if (s.remote == null) return 'Open a folder to group it';
      final view = s.ref.read(explorerViewProvider.notifier).viewOf(s.state);
      return s.state.search.inSubfolders ||
              view != ExplorerView.details && view != ExplorerView.content
          ? 'Groups work in Details and Content'
          : null;
    },
    children: (_) => [groupings],
  );

  static final List<AppCommand> groupings = [
    for (final by in ExplorerGroupBy.values)
      AppCommand(
        id: 'group.${by.name}',
        label: (_) => by.label,
        mark: CommandMark.radio,
        applies: (s) => s.spec.explorerViews,
        isOn: (s) =>
            s.ref.read(explorerViewProvider.notifier).groupByIn(s.state) == by,
        blocked: (s) => groupBy.blocked(s),
        run: (s) =>
            s.ref.read(explorerViewProvider.notifier).groupBy(s.pane, by),
      ),
  ];

  static AppCommand _view(ViewMode mode, ExplorerView own, IconData icon) =>
      AppCommand(
        id: 'view.${mode.name}',
        label: (_) => own.label,
        icon: (_) => icon,
        mark: CommandMark.radio,
        // Where the list folds it is [viewFolders] that is both.
        applies: (s) =>
            mode == ViewMode.media ||
            !s.spec.parts.contains(LayoutPart.foldingList),
        isOn: (s) => _shows(s, own) ?? s.state.viewMode == mode,
        blocked: _noFolderToView,
        run: (s) => _show(s, own, () => s.controller.setViewMode(mode)),
      );

  /// A view that only the Explorer layout has.
  static AppCommand _explorerView(ExplorerView own, String id, IconData icon) =>
      AppCommand(
        id: 'view.$id',
        label: (_) => own.label,
        icon: (_) => icon,
        mark: CommandMark.radio,
        applies: (s) => s.spec.explorerViews,
        isOn: (s) => _shows(s, own) ?? false,
        blocked: _noFolderToView,
        run: (s) => _show(s, own, () {}),
      );

  static final _iconViews = [
    for (final ((label, size), own, icon) in [
      (kIconSizePresets[0], ExplorerView.extraLarge, Icons.crop_square),
      (kIconSizePresets[1], ExplorerView.large, Icons.image_outlined),
      (kIconSizePresets[2], ExplorerView.medium, Icons.grid_view),
      (kIconSizePresets[3], ExplorerView.small, Icons.grid_on),
    ])
      AppCommand(
        id: 'view.icons${size.round()}',
        label: (_) => label,
        icon: (_) => icon,
        mark: CommandMark.radio,
        isOn: (s) =>
            _shows(s, own) ??
            s.state.viewMode == ViewMode.grid &&
                nearestIconSize(s.state.gridSize) == size,
        blocked: _noFolderToView,
        run: (s) => _show(
          s,
          own,
          () => s.controller
            ..setViewMode(ViewMode.grid)
            ..setGridSize(size),
        ),
      ),
  ];

  static final viewDetails = _view(
    ViewMode.list,
    ExplorerView.details,
    Icons.view_headline,
  );
  static final viewGallery = _view(
    ViewMode.media,
    ExplorerView.gallery,
    Icons.photo_library_outlined,
  );
  static final viewTree = _view(
    ViewMode.tree,
    ExplorerView.tree,
    Icons.account_tree_outlined,
  );
  static final viewList = _explorerView(
    ExplorerView.list,
    'columns',
    Icons.view_list_outlined,
  );
  static final viewTiles = _explorerView(
    ExplorerView.tiles,
    'tiles',
    Icons.view_module_outlined,
  );
  static final viewContent = _explorerView(
    ExplorerView.content,
    'content',
    Icons.view_agenda_outlined,
  );

  /// Views of the layouts that have them, on the pane's own view modes.
  static AppCommand _partView(
    ViewMode mode,
    String id,
    String label,
    IconData icon,
    LayoutPart part,
  ) => AppCommand(
    id: 'view.$id',
    label: (_) => label,
    icon: (_) => icon,
    mark: CommandMark.radio,
    part: part,
    applies: (s) => s.spec.parts.contains(part),
    isOn: (s) =>
        s.state.viewMode == mode ||
        mode == ViewMode.list && s.state.viewMode == ViewMode.tree,
    blocked: _noFolderToView,
    run: (s) => s.controller.setViewMode(mode),
  );

  static final viewIcons = _partView(
    ViewMode.grid,
    'grid',
    'Icons',
    Icons.grid_view,
    LayoutPart.iconView,
  );

  /// With a mouse the pane makes a tree of it: see `listFoldsIn`.
  static final viewFolders = _partView(
    ViewMode.list,
    'folders',
    'List',
    Icons.view_list_outlined,
    LayoutPart.foldingList,
  );
  static final viewColumns = _partView(
    ViewMode.columns,
    'columnView',
    'Columns',
    Icons.view_column_outlined,
    LayoutPart.columnView,
  );
  static final viewOneLarge = _partView(
    ViewMode.gallery,
    'gallery',
    'Gallery',
    Icons.view_carousel_outlined,
    LayoutPart.galleryView,
  );

  static List<AppCommand> get views => [
    ..._iconViews,
    viewList,
    viewDetails,
    viewTiles,
    viewContent,
    viewGallery,
    viewTree,
    viewIcons,
    viewFolders,
    viewColumns,
    viewOneLarge,
  ];

  static final view = AppCommand(
    id: 'view',
    label: (_) => 'View',
    icon: (s) =>
        views.where((v) => v.isIn(s.spec) && v.isOn!(s)).firstOrNull?.icon!(
          s,
        ) ??
        Icons.grid_view,
    children: (s) => [
      views,
      if (s.spec.explorerViews) [details, previewPane],
      [thumbnails, show, splitView],
    ],
  );

  static final thumbnails = ThumbnailCommands.menu;

  static final show = AppCommand(
    id: 'show',
    label: (_) => 'Show',
    icon: (_) => Icons.visibility_outlined,
    children: (s) => [
      if (s.spec.explorerViews)
        [navPane]
      else
        [navPane, details, previewPane, transfersPanel],
      [pathBar, statusBar],
      [compactView, checkBoxes, extensions, hiddenItems],
      if (s.spec.explorerViews) [transfersPanel],
      [ThumbnailCommands.never],
    ],
  );

  /// A switch of `state/layout_options.dart`. [mouse]: only for one.
  static AppCommand _option(
    String id,
    String label,
    IconData icon,
    LayoutPart part, {
    bool mouse = false,
    required bool Function(LayoutOptions now) isOn,
    required LayoutOptions Function(LayoutOptions now, bool on) turn,
  }) => AppCommand(
    id: id,
    label: (_) => label,
    icon: (_) => icon,
    mark: CommandMark.check,
    part: part,
    applies: (s) => s.spec.parts.contains(part) && (!mouse || _hasMouse(s)),
    isOn: (s) => isOn(s.ref.read(layoutOptionsProvider)),
    run: (s) => s.ref
        .read(layoutOptionsProvider.notifier)
        .change((now) => turn(now, !isOn(now))),
  );

  static final compactView = _option(
    'compactView',
    'Compact view',
    Icons.density_small,
    LayoutPart.compact,
    mouse: true,
    isOn: (o) => o.compact,
    turn: (o, on) => o.copyWith(compact: on),
  );
  static final checkBoxes = _option(
    'checkBoxes',
    'Item check boxes',
    Icons.check_box_outlined,
    LayoutPart.checkBoxes,
    mouse: true,
    isOn: (o) => o.checkBoxes,
    turn: (o, on) => o.copyWith(checkBoxes: on),
  );
  static final extensions = _option(
    'extensions',
    'File name extensions',
    Icons.short_text,
    LayoutPart.extensions,
    isOn: (o) => o.extensions,
    turn: (o, on) => o.copyWith(extensions: on),
  );
  static final hiddenItems = _option(
    'hiddenItems',
    'Hidden items',
    Icons.visibility_off_outlined,
    LayoutPart.hiddenItems,
    isOn: (o) => o.hiddenItems,
    turn: (o, on) => o.copyWith(hiddenItems: on),
  );

  static final navPane = AppCommand(
    id: 'navPane',
    label: (s) => s.spec.sidebarName,
    icon: (_) => Icons.vertical_split_outlined,
    mark: CommandMark.check,
    isOn: (s) => _sidePanes(s).isShown(SidePane.navigation),
    run: (s) => _sidePanes(s).toggle(SidePane.navigation),
  );

  static final details = AppCommand(
    id: 'details',
    label: (_) => 'Details pane',
    icon: (_) => Icons.view_sidebar_outlined,
    whileTyping: true,
    mark: CommandMark.check,
    isOn: (s) => _sidePanes(s).isShown(SidePane.details),
    run: (s) => _sidePanes(s).toggle(SidePane.details),
  );

  static final previewPane = AppCommand(
    id: 'previewPane',
    label: (_) => 'Preview pane',
    icon: (_) => Icons.preview_outlined,
    whileTyping: true,
    mark: CommandMark.check,
    part: LayoutPart.previewPane,
    applies: (s) =>
        s.spec.parts.contains(LayoutPart.previewPane) &&
        s.ref.read(sidePanesProvider).previews,
    isOn: (s) => _sidePanes(s).isShown(SidePane.preview),
    run: (s) => _sidePanes(s).toggle(SidePane.preview),
  );

  static AppCommand _bar(
    String id,
    String label,
    LayoutPart part,
    StateProvider<bool> shown,
  ) => AppCommand(
    id: id,
    label: (_) => label,
    icon: (_) => Icons.call_to_action_outlined,
    whileTyping: true,
    mark: CommandMark.check,
    part: part,
    applies: (s) => s.spec.parts.contains(part),
    isOn: (s) => s.ref.read(shown),
    run: (s) => s.ref.read(shown.notifier).update((v) => !v),
  );

  static final pathBar = _bar(
    'pathBar',
    'Path bar',
    LayoutPart.pathBar,
    pathBarVisibleProvider,
  );
  static final statusBar = _bar(
    'statusBar',
    'Status bar',
    LayoutPart.statusBar,
    statusBarVisibleProvider,
  );

  static final splitView = AppCommand(
    id: 'splitView',
    label: (_) => SplitButtonLook.label,
    glyph: Glyph.splitView,
    mark: CommandMark.check,
    whileTyping: true,
    isOn: isSplit,
    blocked: splitBlocked,
    // It says why when it cannot.
    byKey: toggleSplit,
    run: toggleSplit,
  );

  static AppCommand _splitOrientation(
    PaneSplitOrientation orientation,
    String id,
    String label,
    IconData icon,
  ) => AppCommand(
    id: id,
    label: (_) => label,
    icon: (_) => icon,
    mark: CommandMark.radio,
    isOn: (s) => s.ref.read(paneSplitOrientationProvider) == orientation,
    run: (s) =>
        s.ref.read(paneSplitOrientationProvider.notifier).set(orientation),
  );

  static final splitAdaptive = _splitOrientation(
    PaneSplitOrientation.adaptive,
    'splitAdaptive',
    'Adaptive',
    Icons.auto_awesome_mosaic_outlined,
  );
  static final splitSideBySide = _splitOrientation(
    PaneSplitOrientation.sideBySide,
    'splitSideBySide',
    'Side by side',
    Icons.view_column_outlined,
  );
  static final splitStacked = _splitOrientation(
    PaneSplitOrientation.stacked,
    'splitStacked',
    'Stacked',
    Icons.view_agenda_outlined,
  );

  static final splitOrientationOptions = [
    splitAdaptive,
    splitSideBySide,
    splitStacked,
  ];

  /// The orientation of a split, chosen from the same list everywhere.
  static final splitOrientation = AppCommand(
    id: 'splitOrientation',
    label: (_) => 'Split orientation',
    icon: (_) => Icons.view_column_outlined,
    children: (_) => [splitOrientationOptions],
  );

  // -- Transfers --------------------------------------------------------------

  static AppCommand _sendTo({required bool move}) => AppCommand(
    id: move ? 'moveTo' : 'copyTo',
    label: (_) => move ? 'Move to…' : 'Copy to…',
    icon: (_) => move ? Icons.drive_file_move_outline : Icons.copy_outlined,
    blocked: (s) => _nothing(s, move ? 'move' : 'copy'),
    children: (s) => _destinations(s, move: move),
  );

  static final copyTo = _sendTo(move: false);
  static final moveTo = _sendTo(move: true);

  static AppCommand _sendToOther({required bool move}) => AppCommand(
    id: move ? 'moveToOther' : 'copyToOther',
    label: (_) => move ? 'Move to the other side' : 'Copy to the other side',
    short: move ? 'Move' : 'Copy',
    detail: (s) {
      final to = s.other.remote;
      if (to == null) return null;
      final path = pathText(to, s.other.openFolder);
      return move && s.movesOnServer(to)
          ? '${displayName(path)} (without downloading)'
          : path;
    },
    icon: (_) => move ? Icons.drive_file_move_outline : Icons.copy_all,
    points: (s) => s.otherIs,
    applies: (s) => s.split,
    blocked: (s) {
      final nothing = _nothing(s, move ? 'move' : 'copy');
      if (nothing != null) return nothing;
      final to = s.other;
      if (to.remote == null) return 'Open a folder on the other side first';
      if (to.remote == s.remote && to.openFolder == s.state.openFolder) {
        return 'Both sides show the same folder';
      }
      final bucket = _bucketRootBlocked(s, to.remote!, to.openFolder);
      if (bucket != null) return bucket;
      return _sendBlocked(s.remote!, s.groups, (
        remote: to.remote!,
        path: to.openFolder,
      ), move: move);
    },
    run: (s) => transferSelectionToOther(
      s.context,
      s.ref,
      s.pane,
      move ? JobType.move : JobType.copy,
      groups: s.groups,
    ),
  );

  static final copyToOther = _sendToOther(move: false);
  static final moveToOther = _sendToOther(move: true);

  /// The dialog with every option: copy, move, sync or two-way, filters and a
  /// dry run.
  static final sync = AppCommand(
    id: 'sync',
    label: (s) => s.groups.isEmpty
        ? 'Copy / Move / Sync this folder…'
        : 'Copy / Move / Sync selection…',
    icon: (_) => Icons.sync,
    blocked: _noFolder,
    run: (s) => runAdvancedTransfer(s.context, s.ref, s.pane, groups: s.groups),
  );

  static final setSyncSource = AppCommand(
    id: 'setSyncSource',
    label: (_) => 'Set as sync source',
    icon: (_) => Icons.my_location_outlined,
    applies: (s) => s.advanced && s.folder != null,
    run: (s) =>
        markSyncSource(s.context, s.ref, s.folder!.remote, s.folder!.path),
  );

  static final syncToHere = AppCommand(
    id: 'syncToHere',
    // Named: the source was marked a while ago and somewhere else.
    label: (s) => 'Sync ${s.ref.read(syncSourceProvider).label} into here…',
    icon: (_) => Icons.sync_outlined,
    danger: true,
    applies: (s) =>
        s.advanced && s.folder != null && s.ref.read(syncSourceProvider).isSet,
    run: (s) => runMarkedSyncInto(
      s.context,
      s.ref,
      destRemote: s.folder!.remote,
      destPath: s.folder!.path,
      paneIndex: s.pane,
    ),
  );

  static final compare = AppCommand(
    id: 'compare',
    label: (_) => 'Compare with the other side',
    icon: (_) => Icons.compare_arrows,
    applies: (s) => s.split,
    blocked: (s) => s.remote == null || s.other.remote == null
        ? 'Open a folder on both sides first'
        : null,
    run: (s) => showCompareDialog(s.context, s.ref),
  );

  static final transfer = AppCommand(
    id: 'transfer',
    label: (_) => 'Transfer',
    icon: (_) => Icons.swap_horiz,
    children: (_) => [
      [showTransfers],
      [copyTo, moveTo],
      [sync, setSyncSource, syncToHere],
      [compare],
    ],
  );

  static final download = AppCommand(
    id: 'download',
    label: (_) => 'Download',
    icon: (_) => Icons.download_outlined,
    // rclone cannot write to the folder Android's picker gives.
    applies: (s) =>
        s.files.isNotEmpty &&
        (HostPlatform.isWeb || !s.remote!.isLocal) &&
        !HostPlatform.isAndroid,
    run: (s) => downloadGroups(s.context, s.ref, s.state, s.groups),
  );

  static final compress = AppCommand(
    id: 'compress',
    label: (_) => 'Compress…',
    icon: (_) => Icons.folder_zip_outlined,
    applies: (s) => _canArchive && s.files.isNotEmpty,
    blocked: (s) =>
        s.groups.length > 1 ? 'Select items from one folder only' : null,
    run: (s) => compressGroup(s.context, s.ref, s.state, s.groups.single),
  );

  static final extractHere = AppCommand(
    id: 'extractHere',
    label: (_) => 'Extract here',
    icon: (_) => Icons.unarchive_outlined,
    applies: _onArchive,
    run: (s) => extractArchiveHere(s.context, s.ref, s.state, s.oneFile!),
  );

  static final extractTo = AppCommand(
    id: 'extractTo',
    label: (_) => 'Extract to…',
    icon: (_) => Icons.drive_folder_upload_outlined,
    applies: _onArchive,
    run: (s) => extractArchiveTo(s.context, s.ref, s.state, s.oneFile!),
  );

  static final listArchive = AppCommand(
    id: 'listArchive',
    label: (_) => 'List contents…',
    icon: (_) => Icons.list_alt_outlined,
    applies: _onArchive,
    run: (s) => showArchiveContentsDialog(
      s.context,
      s.ref,
      archivePath: '${s.remote!.fs}${s.oneFile!.path}',
    ),
  );

  // -- Tools for the open folder ----------------------------------------------

  static final folderSize = AppCommand(
    id: 'folderSize',
    label: (_) => 'Folder size',
    icon: (_) => Icons.straighten,
    blocked: _noFolder,
    run: (s) => showFolderSizeDialog(s.context, s.ref, s.pane),
  );

  static final calculateFolder = AppCommand(
    id: 'calculateFolder',
    label: (s) {
      final at = (remote: s.remote, path: s.one?.path);
      return s.ref.read(folderSizeBusyProvider).contains(at)
          ? 'Stop calculating size'
          : 'Calculate size';
    },
    icon: (_) => Icons.straighten,
    applies: (s) => s.remote != null && s.one?.file.isDir == true,
    run: (s) => s.ref.read(folderSizesProvider.notifier).calculate((
      remote: s.remote!,
      path: s.one!.path,
    )),
  );

  static final calculateFolderSizes = AppCommand(
    id: 'calculateFolderSizes',
    label: (s) =>
        s.ref.read(folderSizeBatchesProvider).containsKey((
          remote: s.remote,
          path: s.state.openFolder,
        ))
        ? 'Stop calculating folder sizes'
        : 'Calculate sizes in this folder',
    icon: (_) => Icons.straighten,
    applies: (s) =>
        s.remote != null &&
        !s.state.search.inSubfolders &&
        shownFolders(s.state).isNotEmpty,
    run: (s) => s.ref.read(folderSizesProvider.notifier).calculateAll((
      remote: s.remote!,
      path: s.state.openFolder,
    ), shownFolders(s.state)),
  );

  static final storageBreakdown = AppCommand(
    id: 'storageBreakdown',
    label: (_) => 'Storage breakdown…',
    icon: (_) => Icons.donut_small,
    blocked: _noFolder,
    run: (s) => showStorageBreakdown(s.context, s.ref, s.pane),
  );

  static final findDuplicates = AppCommand(
    id: 'findDuplicates',
    label: (_) => 'Find duplicate files…',
    icon: (_) => Icons.content_copy_outlined,
    blocked: _noFolder,
    run: (s) => actions.findDuplicates(s.context, s.ref, s.pane),
  );

  static final emptyTrash = AppCommand(
    id: 'emptyTrash',
    label: (_) => 'Empty trash…',
    icon: (_) => Icons.delete_sweep_outlined,
    danger: true,
    // Of the remote that was right-clicked, which need not be the open one.
    applies: (s) => s.place == null || _onCloud(s),
    blocked: (s) {
      final remote = s.place?.remote ?? s.remote;
      if (remote == null) return _noFolder(s);
      final can = s.featuresOf(remote);
      return can != null && can['CleanUp'] != true
          ? 'This remote has no trash to empty'
          : null;
    },
    run: (s) =>
        confirmEmptyTrash(s.context, s.ref, s.pane, of: s.place?.remote),
  );

  // -- The app ----------------------------------------------------------------

  static final networkStream = AppCommand(
    id: 'networkStream',
    label: (_) => 'Open network stream…',
    icon: (_) => Icons.sensors,
    run: (s) => showNetworkStreamDialog(s.context),
  );

  /// The console below the files. A television has no room for it there.
  static final console = AppCommand(
    id: 'console',
    label: (_) => 'Console',
    icon: (_) => Icons.terminal,
    whileTyping: true,
    mark: CommandMark.check,
    applies: (s) =>
        s.advanced && s.ref.read(deviceFormProvider) != DeviceForm.tv,
    isOn: (s) => s.state.consolePanel != null,
    blocked: (s) => s.state.activeIsConsole ? 'This tab is a console' : null,
    detail: consoleDetail,
    run: toggleConsole,
  );

  /// The console with a tab to itself.
  static final consoleTab = AppCommand(
    id: 'consoleTab',
    label: (_) => 'Console in a new tab',
    icon: (_) => Icons.terminal,
    applies: (s) => s.advanced,
    run: (s) => s.controller.newConsoleTab(),
  );

  static final mount = AppCommand(
    id: 'mount',
    label: (_) => 'Mount as drive…',
    icon: (_) => Icons.usb,
    // In a Flatpak it stays, and says which package can.
    applies: (s) =>
        s.advanced &&
        (s.place == null || _onSaved(s)) &&
        (s.ref.read(mountEnabledProvider) || kRunningInFlatpak),
    run: (s) => s.ref.read(mountEnabledProvider)
        ? showMountDialog(s.context, remote: s.place?.remote.name)
        : showMountUnavailableInFlatpakDialog(s.context),
  );

  static final serve = AppCommand(
    id: 'serve',
    label: (_) => 'Serve on network…',
    icon: (_) => Icons.cast_connected,
    applies: (s) =>
        s.advanced && s.ref.read(serveEnabledProvider) && _quick(s) == null,
    run: (s) => showServeDialog(s.context),
  );

  static final savedTasks = AppCommand(
    id: 'savedTasks',
    label: (_) => 'Saved tasks',
    icon: (_) => Icons.checklist_rounded,
    applies: (s) => s.advanced,
    run: (s) => showTasksDialog(s.context),
  );

  static final backupWizard = AppCommand(
    id: 'backupWizard',
    label: (_) => 'Back up a folder…',
    icon: (_) => Icons.backup_outlined,
    run: (s) => showBackupWizard(s.context),
  );

  static final bandwidth = AppCommand(
    id: 'bandwidth',
    label: (_) => 'Bandwidth schedule…',
    icon: (_) => Icons.speed,
    run: (s) => showBwScheduleDialog(s.context),
  );

  static final transfersPanel = AppCommand(
    id: 'transfersPanel',
    label: (_) => 'Transfers',
    icon: (_) => Icons.list_alt,
    mark: CommandMark.check,
    isOn: (s) => s.ref.read(jobsDockExpandedProvider),
    run: (s) => s.ref.read(jobsDockExpandedProvider.notifier).update((v) => !v),
  );

  /// The list of what is on its way, where the layout has it.
  static final showTransfers = AppCommand(
    id: 'showTransfers',
    label: (_) => 'Show transfers',
    icon: (_) => Icons.swap_vert,
    run: (s) => s.ref.read(transfersListProvider.notifier).open(),
  );

  static final palette = AppCommand(
    id: 'palette',
    label: (_) => 'Command palette',
    icon: (_) => Icons.keyboard_command_key,
    whileTyping: true,
    run: (s) => s.ref.read(paletteRequestProvider.notifier).state++,
  );

  static final keyboardHelp = AppCommand(
    id: 'keyboardHelp',
    label: (_) => 'Keyboard shortcuts',
    icon: (_) => Icons.keyboard_outlined,
    whileTyping: true,
    run: (s) => showShortcutsDialog(s.context),
  );

  static final settings = AppCommand(
    id: 'settings',
    label: (_) => 'Settings',
    icon: (_) => Icons.settings_outlined,
    run: (s) => showSettingsDialog(s.context),
  );

  // -- Tabs -------------------------------------------------------------------

  static final newTab = AppCommand(
    id: 'newTab',
    label: (_) => 'New tab',
    icon: (_) => Icons.add,
    whileTyping: true,
    run: (s) {
      if (!s.tabs.enabled) return s.controller.newTab();
      final tabs = s.ref.read(windowTabsProvider.notifier);
      s.spec.newTabShowsFolder ? tabs.openSame() : tabs.openNew();
      // It has no split, and the keyboard is on what is in it.
      askExplorerFiles(s.ref, 0, ExplorerFileAsk.focus);
    },
  );

  static AppCommand _step(String id, String label, {required bool next}) =>
      AppCommand(
        id: id,
        label: (_) => label,
        whileTyping: true,
        applies: _windowTabs,
        blocked: _onlyTab,
        run: (s) {
          final tabs = s.ref.read(windowTabsProvider.notifier);
          next ? tabs.next() : tabs.previous();
        },
      );

  static final nextTab = _step('nextTab', 'Next tab', next: true);
  static final previousTab = _step('previousTab', 'Previous tab', next: false);

  static final duplicateTab = AppCommand(
    id: 'duplicateTab',
    label: (_) => 'Duplicate tab',
    icon: (_) => Icons.copy_all_outlined,
    applies: _windowTabs,
    blocked: (s) => s.tabs.tabs[s.tabIndex].kind == PaneKind.console
        ? 'A console cannot be duplicated'
        : null,
    run: (s) => s.ref.read(windowTabsProvider.notifier).duplicate(s.tabId),
  );

  static final closeTab = AppCommand(
    id: 'closeTab',
    label: (_) => 'Close tab',
    icon: (_) => Icons.close,
    whileTyping: true,
    // With window tabs, closing the last one leaves an empty one.
    blocked: (s) =>
        s.tabs.enabled && s.tabs.tabs[s.tabIndex].sides.any((x) => !x.isHome)
        ? null
        : _onlyTab(s),
    run: (s) => s.tabs.enabled
        ? s.ref.read(windowTabsProvider.notifier).close(s.tabId)
        : s.controller.closeTab(s.tabIndex),
  );

  static final closeOtherTabs = AppCommand(
    id: 'closeOtherTabs',
    label: (_) => 'Close other tabs',
    applies: _windowTabs,
    blocked: _onlyTab,
    run: (s) => s.ref.read(windowTabsProvider.notifier).closeOthers(s.tabId),
  );

  static final closeTabsRight = AppCommand(
    id: 'closeTabsRight',
    label: (_) => 'Close tabs to the right',
    applies: _windowTabs,
    blocked: (s) => s.tabIndex >= s.tabs.tabs.length - 1
        ? 'There are no tabs to the right'
        : null,
    run: (s) => s.ref.read(windowTabsProvider.notifier).closeToRight(s.tabId),
  );

  static final reopenTab = AppCommand(
    id: 'reopenTab',
    label: (_) => 'Reopen closed tab',
    icon: (_) => Icons.history,
    whileTyping: true,
    applies: _windowTabs,
    blocked: (s) => s.tabs.canReopen ? null : 'No tab was closed yet',
    run: (s) {
      final r = s.ref.read(windowTabsProvider.notifier).reopenClosed();
      if (r.missing.isEmpty) return;
      ScaffoldMessenger.maybeOf(s.context)?.showSnackBar(
        SnackBar(
          content: Text(
            'Not reopened, because it is no longer set up: '
            '${r.missing.join(', ')}',
          ),
        ),
      );
    },
  );

  static final all = <AppCommand>[
    ...[newMenu, newFolder, uploadFile, uploadUrl],
    ...[addRemote, quickConnect, importRemotes, encryptRemote, addLocation],
    ...[cut, copy, paste, moveHere, pasteInto, undo],
    ...[duplicate, rename, share, delete, deleteForGood],
    ...[selectAll, selectNone, invertSelection],
    ...[
      open,
      openItem,
      openFile,
      preview,
      openWith,
      openExternal,
      openNewTab,
      openOtherPane,
    ],
    ...[showInFolder, reveal, openTerminal, openTerminalHere],
    ...[copyPath, publicLink, checksums],
    ...[properties, getInfo, pin],
    ...[back, forward, up, refresh, editAddress, goToFolder],
    ...[search, searchSubfolders, nextRegion, previousRegion],
    ...[saveQuick, disconnectQuick],
    ...[testRemote, editRemote, signInAgain, duplicateRemote, deleteRemote],
    removeLocation,
    ...[sort, sortName, sortModified, sortType, sortSize],
    ...[sortAscending, sortDescending, groupBy, ...groupings],
    ...[view, ...views, ...ThumbnailCommands.all],
    ...[
      show,
      navPane,
      details,
      previewPane,
      pathBar,
      statusBar,
      splitView,
      splitOrientation,
      ...splitOrientationOptions,
    ],
    ...[compactView, checkBoxes, extensions, hiddenItems],
    ...[transfer, copyTo, moveTo, copyToOther, moveToOther],
    ...[sync, setSyncSource, syncToHere, compare, download],
    ...[compress, extractHere, extractTo, listArchive],
    ...[
      folderSize,
      calculateFolder,
      calculateFolderSizes,
      storageBreakdown,
      findDuplicates,
      emptyTrash,
    ],
    ...[networkStream, console, consoleTab],
    ...[mount, serve, savedTasks, backupWizard],
    ...[bandwidth, showTransfers, transfersPanel],
    ...[palette, keyboardHelp, settings],
    ...[newTab, duplicateTab, closeTab, closeOtherTabs, closeTabsRight],
    ...[reopenTab, nextTab, previousTab],
    ...MoreCommands.all,
  ];
}

/// The keyboard, from the same list: for a `Focus.onKeyEvent` around a shell, so
/// it only gets keys nothing inside has used. While something is typed only
/// [AppCommand.whileTyping] commands listen, and never to a key that edits the
/// text, such as Backspace. The keys of [except] do nothing.
KeyEventResult runCommandKey(
  KeyEvent event,
  CommandScope Function() scope, {
  Set<AppCommand> except = const {},
}) {
  if (event is! KeyDownEvent) return KeyEventResult.ignored;
  final typing = textEditingHasFocus();
  CommandScope? made;
  for (final c in AppCommands.all) {
    if (typing && !c.whileTyping || except.contains(c)) continue;
    final keys = (made ??= scope()).spec.keys;
    for (final k in keys.of(c.id)) {
      if (typing && _edits(k)) continue;
      if (!k.accepts(event, HardwareKeyboard.instance, ctrlToo: keys.ctrlToo)) {
        continue;
      }
      if (k.isBare && _isForControl(k.trigger)) continue;
      final s = made;
      if (c.byKey case final run?) {
        if (c.blockedBeforeEngine(s) == null) run(s);
        return KeyEventResult.handled;
      }
      if (!c.applies(s)) continue;
      if (c == AppCommands.paste) sayWhyNotPasted(s, c);
      c.call(s);
      return KeyEventResult.handled;
    }
  }
  return KeyEventResult.ignored;
}

/// Whether a text field does something of its own with [k]. Option and Command
/// with an arrow move through the text on an Apple keyboard. A sign such as "/"
/// is typed, and so are those of Option.
bool _edits(CommandKey k) =>
    k.trigger == LogicalKeyboardKey.backspace ||
    k.isArrow && (isAppleKeys || k.primary) ||
    !k.primary &&
        !k.control &&
        (!k.alt || isAppleKeys) &&
        k.trigger.keyLabel.length == 1;

/// Enter and Space press the button or open the place that has the keyboard.
/// Only on the files are they keys of the layout.
bool _isForControl(LogicalKeyboardKey key) {
  if (key != LogicalKeyboardKey.enter && key != LogicalKeyboardKey.space) {
    return false;
  }
  final focused = FocusManager.instance.primaryFocus?.context;
  return focused != null && Actions.maybeFind<ActivateIntent>(focused) != null;
}

/// A menu shows why it cannot paste. The keys have to say it, unless there is
/// nothing to paste at all.
void sayWhyNotPasted(CommandScope s, AppCommand paste) {
  final why = paste.blocked(s);
  if (why == null || s.ref.read(clipboardControllerProvider).isEmpty) return;
  ScaffoldMessenger.maybeOf(s.context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('$why.')));
}

// -- What the rules above are made of -----------------------------------------

// Explorer has more views and orders than a pane knows.

/// The column sorted by; null is Type.
SortKey? _sortedBy(CommandScope s) =>
    s.spec.explorerViews && _byType(s) != null ? null : s.state.sortKey;

bool _sortsUp(CommandScope s) =>
    (s.spec.explorerViews ? _byType(s) : null) ?? s.state.ascending;

bool? _byType(CommandScope s) =>
    s.ref.read(explorerViewProvider.notifier).byTypeIn(s.state);

/// Whether the side bar has the folder anyway, as Documents: a pin would only
/// take its icon and its place away.
bool _isKnownFolder(CommandScope s) {
  final at = placeKey(s.folder!.remote, s.folder!.path);
  return s.ref
      .read(userLocationsProvider)
      .any((l) => placeKey(l.remote, '') == at);
}

/// Whether [view] is the one on screen, or null where there are no such views.
bool? _shows(CommandScope s, ExplorerView view) => s.spec.explorerViews
    ? s.ref.read(explorerViewProvider.notifier).viewOf(s.state) == view
    : null;

void _show(CommandScope s, ExplorerView view, VoidCallback elsewhere) =>
    s.spec.explorerViews
    ? s.ref.read(explorerViewProvider.notifier).choose(s.pane, view)
    : elsewhere();

/// Whether Explorer's file area can edit the name where it is. It edits the
/// selected entry, so not for one that was only clicked.
bool explorerRenamesInPlace(CommandScope s) =>
    !s.state.search.inSubfolders &&
    s.ref.read(explorerViewProvider.notifier).viewOf(s.state).isFlat &&
    s.state.selected.length == 1 &&
    s.state.selected.single == s.one?.file.name;

SidePanes _sidePanes(CommandScope s) => s.ref.read(sidePanesProvider.notifier);

/// What the program of the system for files is called there.
String revealLabel(TargetPlatform system) => switch (system) {
  TargetPlatform.macOS => 'Show in Finder',
  TargetPlatform.linux => 'Show in file manager',
  _ => 'Show in File Explorer',
};

/// Whether there is, or can be, a mouse.
bool _hasMouse(CommandScope s) => switch (s.ref.read(deviceFormProvider)) {
  DeviceForm.desktop || DeviceForm.web => true,
  DeviceForm.phone ||
  DeviceForm.tablet => RendererBinding.instance.mouseTracker.mouseIsConnected,
  DeviceForm.tv => false,
};

/// A television has nothing to share to, and a desktop has no share sheet.
bool get _hasShareSheet =>
    HostPlatform.isIOS || (HostPlatform.isAndroid && !androidIsTelevision);

/// Archives go through the rclone command line, which a store build may not
/// start and a browser has not got.
bool get _canArchive => subprocessAllowedHere && !HostPlatform.isWeb;

bool _onArchive(CommandScope s) =>
    _canArchive && s.oneFile != null && looksLikeArchive(s.oneFile!.file.name);

bool _onlyFolders(CommandScope s) =>
    s.folders.isNotEmpty && s.folders.length == s.files.length;

bool _oneFolder(CommandScope s) =>
    s.folder != null && (s.place != null || s.groups.isNotEmpty);

FolderRef? _openFolder(CommandScope s) =>
    s.remote == null ? null : (remote: s.remote!, path: s.state.openFolder);

bool _terminalIn(CommandScope s, FolderRef? folder) =>
    folder != null && canOpenTerminal(s.ref, folder);

bool _onCloud(CommandScope s) => s.place?.kind == PlaceKind.cloud;

/// Not one of Quick Connect, which is in no config.
bool _onSaved(CommandScope s) => _onCloud(s) && !s.place!.remote.temporary;

QuickConnection? _quick(CommandScope s) =>
    s.ref.read(quickActionsProvider).of(s.place?.remote);

bool _windowTabs(CommandScope s) => s.tabs.enabled;

bool _pinned(CommandScope s) {
  final f = s.folder;
  if (f == null) return false;
  final key = '${f.remote.fs}|${f.path}';
  return s.ref.read(bookmarksProvider).any((b) => b.key == key);
}

String? _noFolder(CommandScope s) =>
    s.remote == null ? 'Open a folder first' : null;

String? _noFolderToView(CommandScope s) =>
    s.remote == null ? 'Open a folder to change its view' : null;

String? _nothing(CommandScope s, String verb) =>
    s.files.isEmpty ? 'Select something to $verb' : null;

String? _nothingToSelect(CommandScope s) {
  if (s.state.search.inSubfolders) return 'Not available in search results';
  final st = s.state;
  final none = st.viewMode == ViewMode.columns
      ? !st
            .shownIn(
              st.selectionFolder,
              st.childrenOf(st.selectionFolder) ?? const [],
            )
            .any((f) => matchesName(f.name, st.filter))
      : st.visibleEntries.isEmpty;
  return none ? 'There is nothing here to select' : null;
}

String? _onlyTab(CommandScope s) =>
    (s.tabs.enabled ? s.tabs.tabs.length : s.state.tabs.length) < 2
    ? 'This is the only tab'
    : null;

/// Why nothing can go to the top level of a bucket-only storage, or null when
/// it can take files.
String? _bucketRootBlocked(CommandScope s, Remote remote, String path) =>
    s.holdsOnlyBuckets(remote, path) ? kChooseBucketFirst : null;

/// Why [groups] on [from] cannot go to [to], or null when they can.
String? _sendBlocked(
  Remote from,
  List<EntryGroup> groups,
  FolderRef to, {
  required bool move,
}) {
  if (from != to.remote) return null;
  for (final g in groups) {
    if (move && g.parentPath == to.path) return 'It is already in this folder';
    for (final f in g.files) {
      final path = joinPath(g.parentPath, f.name);
      if (f.isDir && (to.path == path || to.path.startsWith('$path/'))) {
        return 'A folder cannot be put inside itself';
      }
    }
  }
  return null;
}

String? _pasteBlocked(CommandScope s, FolderRef to, {bool move = false}) {
  final clip = s.ref.read(clipboardControllerProvider);
  if (clip.isEmpty || clip.remote == null) return 'Cut or copy something first';
  final bucket = _bucketRootBlocked(s, to.remote, to.path);
  if (bucket != null) return bucket;
  // What is there already does not keep the rest from coming.
  String? why;
  for (final g in clip.folders) {
    why = _sendBlocked(
      clip.remote!,
      [EntryGroup(g.parentPath, g.files)],
      to,
      move: move || clip.isCut,
    );
    if (why == null) return null;
  }
  return why;
}

/// Where the selection can go: any folder, the other pane, then pins, places on
/// this computer and remotes.
List<List<AppCommand>> _destinations(CommandScope s, {required bool move}) {
  final from = s.remote;
  // A menu may build its submenus before it asks whether they are blocked.
  if (from == null) return const [];
  final verb = move ? 'moveTo' : 'copyTo';
  final seen = <(Remote, String)>{(from, s.state.openFolder)};
  AppCommand? to(
    String label,
    IconData? icon,
    Remote remote,
    String path, {
    Glyph? glyph,
  }) {
    if (!seen.add((remote, path))) return null;
    return AppCommand(
      id: '$verb:${remote.fs}$path',
      label: (_) => label,
      icon: icon == null ? null : (_) => icon,
      glyph: glyph,
      detail: (_) => pathText(remote, path),
      blocked: (s) =>
          _bucketRootBlocked(s, remote, path) ??
          _sendBlocked(s.remote!, s.groups, (
            remote: remote,
            path: path,
          ), move: move),
      run: (s) => sendGroupsTo(
        s.context,
        s.ref,
        s.pane,
        srcRemote: s.remote!,
        groups: s.groups,
        destRemote: remote,
        destPath: path,
        move: move,
      ),
    );
  }

  final other = s.other;
  return [
    [
      AppCommand(
        id: '$verb:pick',
        label: (_) => 'Choose a folder…',
        icon: (_) => Icons.folder_open_outlined,
        run: (s) => sendGroupsToPicked(
          s.context,
          s.ref,
          s.pane,
          srcRemote: s.remote!,
          groups: s.groups,
          move: move,
        ),
      ),
      if (s.split && other.remote != null)
        ?to(
          'Other side: ${displayName(other.openFolder.isEmpty ? other.remote!.name : leafOf(other.openFolder))}',
          null,
          other.remote!,
          other.openFolder,
          glyph: Glyph.splitView,
        ),
    ],
    [
      for (final b in s.ref.read(orderedBookmarksProvider))
        ?to(b.label, Icons.push_pin_outlined, b.remote, b.path),
    ],
    [
      for (final l in s.ref.read(userLocationsProvider))
        ?to(l.remote.name, Icons.folder_outlined, l.remote, ''),
      for (final l in s.ref.read(drivesProvider))
        ?to(l.remote.name, Icons.computer, l.remote, ''),
    ],
    [
      for (final r
          in s.ref.read(remotesProvider).valueOrNull ?? const <Remote>[])
        ?to(r.name, Icons.cloud_outlined, r, ''),
    ],
  ];
}
