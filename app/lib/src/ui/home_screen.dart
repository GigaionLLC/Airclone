import 'dart:async';

import '../state/display_name.dart';
import 'package:airclone_rc/startup_trace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/beta_engine.dart';
import '../rclone/models/remote.dart';
import '../state/advanced_mode.dart';
import '../state/android_native.dart';
import '../state/android_transfer_service.dart';
import '../state/android_work_registration.dart';
import '../state/app_layout.dart';
import '../state/bookmarks_controller.dart';
import '../state/browser_controller.dart';
import '../state/build_flavor.dart';
import '../state/bw_schedule_controller.dart';
import '../state/clipboard_controller.dart';
import '../state/device_form.dart';
import '../state/engine_controller.dart';
import '../state/file_undo.dart';
import '../state/folder_sizes.dart';
import 'undo_action.dart';
import '../state/external_config_backup.dart';
import '../state/file_ops.dart';
import '../state/host_platform.dart';
import '../state/ios_background.dart';
import '../state/jobs_controller.dart';
import '../state/look_intro.dart';
import '../state/look_preview.dart';
import '../state/mount_policy.dart';
import '../state/pane_layout.dart';
import '../state/recent_locations.dart';
import '../state/remote_about.dart';
import '../state/remotes_provider.dart';
import '../state/scheduler_controller.dart';
import '../state/serve_policy.dart';
import '../state/settings_file.dart';
import '../state/startup_browsing.dart';
import '../state/transfer_defaults.dart';
import '../state/window_tabs.dart';
import '../state/windows_disks.dart';
import 'add_remote_dialog.dart';
import 'beta_engine_section.dart' show betaGivenUpText;
import 'command_palette.dart';
import 'commands/app_commands.dart';
import 'commands/file_actions.dart' show findDuplicates, toggleFavorite;
import 'commands/palette_commands.dart';
import 'commands/side_panes.dart';
import 'commands/split_commands.dart';
import 'commands/thumbnail_commands.dart' show refreshPane;
import 'commands/primary_key.dart';
import 'engine_gate.dart';
import 'external_backup_dialogs.dart';
import 'file_op_dialogs.dart';
import 'icons/glyphs.dart' show Glyph;
import 'inspector_panel.dart';
import 'keys_on_top.dart';
import 'layout_kit/places.dart' show orderedBookmarksProvider;
import 'layout_kit/service_name.dart';
import 'layouts/layout_session.dart';
import 'layouts/layout_spec.dart';
import 'mobile_home.dart';
import 'mount_panel.dart';
import 'op_failure.dart';
import 'paste_action.dart';
import 'quick_look.dart';
import 'reveal_row.dart';
import 'selection_actions.dart';
import 'serve_panel.dart';
import 'settings_notice.dart';
import 'settings_screen.dart';
import 'shortcuts_dialog.dart';
import 'tasks_panel.dart';
import 'touch.dart';
import 'shell/classic_shell.dart';
import 'shell/remote_actions.dart';
import 'theme/tokens.dart';

export '../state/pane_layout.dart' show singlePaneProvider;
export '../state/shell_layout.dart';

/// The home of the app: starts the engine, listens for what every shell needs,
/// owns the shortcuts and the command palette, and picks the shell to show.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  // Type-to-navigate: accumulate typed chars briefly, then jump to the match.
  String _typeBuffer = '';
  Timer? _typeTimer;

  Timer? _engineTimer;
  bool _slowEngine = false;

  void _trackEngine(bool starting) {
    if (starting) {
      _engineTimer ??= Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _slowEngine = true);
      });
    } else {
      _engineTimer?.cancel();
      _engineTimer = null;
      if (_slowEngine && mounted) setState(() => _slowEngine = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!HostPlatform.isWeb) {
        _trackEngine(ref.read(engineControllerProvider).starting);
      }
      ref.read(engineControllerProvider.notifier).bootstrap();
      // Arm the lazy timer-owning providers (scheduled tasks + bandwidth
      // schedule) so they tick while the app is open.
      ref.read(schedulerProvider);
      ref.read(bwScheduleControllerProvider);
      // Load persisted favorites so the command palette has them ready.
      ref.read(bookmarksProvider);
      // Load the remembered transfer default once so new windows start from it.
      ref.read(keepFileDetailsDefaultProvider);
      // Android: foreground service keeps transfers alive when backgrounded.
      ref.read(transferForegroundServiceProvider);
      // Android: keep WorkManager's periodic "run due tasks" wake in step with
      // the saved tasks and the Wi-Fi/charging settings. No-op elsewhere.
      ref.read(androidWorkReconcilerProvider);
      // iOS: background time for running transfers, screen-on, and the
      // BGTaskScheduler request for scheduled tasks (#52). No-op elsewhere.
      ref.read(iosTransferKeepAliveProvider);
      ref.read(iosBackgroundReconcilerProvider);
      // Android: arm the outside-the-sandbox backup so it tracks config changes.
      // The restore OFFER is driven reactively from build(), not from here.
      ref.read(externalBackupProvider.notifier).ensureLoaded();
      unawaited(_settingsNotice);
    });
  }

  /// What happened to the settings, when they could not be read at the start.
  late final Future<void> _settingsNotice = _tellAboutSettings();

  Future<void> _tellAboutSettings() async {
    final start = ref.read(settingsStartProvider);
    if (start.trouble == null) return;
    // Before the question how Airclone should look, which waits for this to be
    // closed: without the news it would seem to be a new installation.
    final look = await showSettingsNotice(context, start);
    await settingsTroubleTold();
    if (look && mounted) await showTasksDialog(context);
  }

  /// Airclone stopped using a beta of rclone by itself, now or in a run that
  /// nobody watched. Said once; Settings goes on showing it.
  void _tellAboutBeta(BetaChoice choice) {
    if (choice.left == null || choice.told || _toldAbout == choice.left) return;
    _toldAbout = choice.left;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 20),
        content: Text(betaGivenUpText(choice)),
        action: SnackBarAction(
          label: 'Settings',
          onPressed: () => showSettingsDialog(context),
        ),
      ),
    );
    unawaited(
      BetaEngines.here().then((it) => it?.markTold()).catchError((_) {}),
    );
  }

  String? _toldAbout;

  /// Offers a restore when this looks like a fresh install after an uninstall:
  /// no cloud remotes configured, and a backup sitting in shared storage.
  /// Shown at most once per run.
  Future<void> _offerBackupRestore(FoundBackup found) async {
    if (_offeredRestore || !mounted) return;
    _offeredRestore = true;
    // One question at a time.
    await ref.read(lookIntroProvider.notifier).done;
    await _settingsNotice;
    if (!mounted) return;
    await showRestoreBackupOffer(context, found);
  }

  bool _offeredRestore = false;

  @override
  void dispose() {
    _typeTimer?.cancel();
    _engineTimer?.cancel();
    super.dispose();
  }

  /// Shell keys that COLLIDE with text editing (plain keys + the clipboard
  /// chords), plus type-to-navigate. Handled here — not in CallbackShortcuts —
  /// because a matched CallbackShortcuts binding always consumes the event,
  /// which would make these keys dead inside the filter box / address bar.
  /// Returning `ignored` while a field has focus lets the event bubble on to
  /// the framework's text-editing shortcuts.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    // The user is typing: every key belongs to the text field.
    if (textEditingHasFocus()) return KeyEventResult.ignored;

    if (event.logicalKey == LogicalKeyboardKey.keyZ) {
      return runCommandKey(event, () => CommandScope(context, ref));
    }
    final hk = HardwareKeyboard.instance;
    final ctrl = hk.isControlPressed;
    final noMods =
        !ctrl && !hk.isAltPressed && !hk.isMetaPressed && !hk.isShiftPressed;

    if (ctrl && !hk.isAltPressed && !hk.isMetaPressed && !hk.isShiftPressed) {
      switch (event.logicalKey) {
        case LogicalKeyboardKey.keyA:
          activePaneCtrl().selectAll();
          return KeyEventResult.handled;
        case LogicalKeyboardKey.keyC:
          _clipboardStage(cut: false);
          return KeyEventResult.handled;
        case LogicalKeyboardKey.keyX:
          _clipboardStage(cut: true);
          return KeyEventResult.handled;
        case LogicalKeyboardKey.keyV:
          _pasteIntoActive();
          return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    // Past the bin. The tree view has this key itself.
    if (event.logicalKey == LogicalKeyboardKey.delete &&
        hk.isShiftPressed &&
        !ctrl &&
        !hk.isAltPressed &&
        !hk.isMetaPressed) {
      _deleteActiveSelection(forGood: true);
      return KeyEventResult.handled;
    }

    if (noMods) {
      switch (event.logicalKey) {
        case LogicalKeyboardKey.space:
          _quickLookActive();
          return KeyEventResult.handled;
        case LogicalKeyboardKey.enter:
          _openActiveSelection();
          return KeyEventResult.handled;
        case LogicalKeyboardKey.escape:
          // A selection goes first; then one step out of the search box's
          // state (results, then its text) without needing to focus it.
          final pane = activePaneCtrl();
          if (ref
              .read(paneProvider(ref.read(activePaneProvider)))
              .hasSelection) {
            pane.clearSelection();
          } else {
            pane.stepOutOfSearch();
          }
          return KeyEventResult.handled;
        case LogicalKeyboardKey.delete:
          _deleteActiveSelection();
          return KeyEventResult.handled;
        case LogicalKeyboardKey.backspace:
          // Explorer muscle memory: Backspace goes up one folder.
          activePaneCtrl().up();
          return KeyEventResult.handled;
      }
    }

    if (!noMods) return KeyEventResult.ignored;
    // Search results are not this folder's listing; jumping in them by name
    // would select a row the flat selection cannot hold.
    if (ref
        .read(paneProvider(ref.read(activePaneProvider)))
        .search
        .inSubfolders) {
      return KeyEventResult.ignored;
    }
    // Type-to-navigate: printable keystrokes (not space/control chars)
    // jump-select the first entry starting with the typed prefix.
    final ch = event.character;
    if (ch == null || ch.length != 1 || ch.codeUnitAt(0) <= 0x20) {
      return KeyEventResult.ignored;
    }
    _typeBuffer += ch.toLowerCase();
    _typeTimer?.cancel();
    _typeTimer = Timer(
      const Duration(milliseconds: 800),
      () => _typeBuffer = '',
    );
    _typeaheadJump();
    return KeyEventResult.handled;
  }

  /// The active pane's controller (shared by _onKey's shortcut dispatch).
  BrowserController activePaneCtrl() =>
      ref.read(paneProvider(ref.read(activePaneProvider)).notifier);

  void _typeaheadJump() {
    final idx = ref.read(activePaneProvider);
    final st = ref.read(paneProvider(idx));
    final entries = st.visibleEntries;
    final i = entries.indexWhere(
      (e) => e.name.toLowerCase().startsWith(_typeBuffer),
    );
    if (i < 0) return;
    ref.read(paneProvider(idx).notifier).selectOnly(entries[i].name);
    if (st.viewMode == ViewMode.list) {
      revealRow(
        context,
        ref.read(paneScrollProvider(idx)),
        index: i,
        rowHeight: AircloneTheme.rowHeightOf(context),
      );
    }
  }

  /// Quick Look the active pane's selection (first selected file), navigable
  /// across the listing. No-op when nothing is selected.
  void _quickLookActive() {
    if (ref.read(engineControllerProvider).phase != EnginePhase.ready) return;
    final idx = ref.read(activePaneProvider);
    final st = ref.read(paneProvider(idx));
    final remote = st.remote;
    if (remote == null) return;
    final sel = st.selectedEntries.where((e) => !e.isDir).toList();
    if (sel.isEmpty) return;
    final entries = st.beside(sel.first);
    final start = entries.indexOf(sel.first);
    final ctrl = ref.read(paneProvider(idx).notifier);
    final tab = ctrl.currentTab;
    showQuickLook(
      context,
      remote,
      st.path,
      entries,
      start < 0 ? 0 : start,
      // Unfiltered, for the subtitle files beside a video.
      allSiblings: st.entries,
      parentIncomplete: st.isBigFolderIncomplete,
      onChanged: () => ctrl.refresh(tab: tab),
    );
  }

  /// Enter on the active pane: open the single selected folder, else Quick Look
  /// the selected file(s).
  void _openActiveSelection() {
    final idx = ref.read(activePaneProvider);
    final st = ref.read(paneProvider(idx));
    if (st.remote == null) return;
    final sel = st.selectedEntries;
    if (sel.length == 1 && sel.first.isDir) {
      ref.read(paneProvider(idx).notifier).enterDir(sel.first);
    } else {
      _quickLookActive();
    }
  }

  /// F2 on the active pane: rename the single selected entry.
  Future<void> _renameActiveSelection() async {
    if (ref.read(engineControllerProvider).phase != EnginePhase.ready) return;
    // This key is a binding, which text fields do not keep to themselves.
    if (ownKeysHaveFocus()) return;
    final idx = ref.read(activePaneProvider);
    final st = ref.read(paneProvider(idx));
    if (st.remote == null) return;
    final sel = st.selectedEntries;
    if (sel.length != 1) return; // rename targets exactly one entry
    final f = sel.first;
    final ctrl = ref.read(paneProvider(idx).notifier);
    final tab = ctrl.currentTab;
    final name = await showRenameDialog(
      context,
      f.name,
      isFolder: f.isDir,
      taken: {
        for (final e in st.entries)
          if (e.name != f.name) e.name,
      },
    );
    if (name == null || name == f.name || !mounted) return;
    await runOrReport(
      context,
      "Couldn't rename ${displayName(f.name)}",
      () => ref
          .read(fileOpsProvider)
          .rename(
            st.remote!,
            f.path,
            name,
            isDir: f.isDir,
            recordUndo: true,
            folderPartial: st.isBigFolderIncomplete,
          ),
    );
    // Also after a failure: what was in the way may not be on screen yet.
    await ctrl.refresh(tab: tab);
  }

  /// Ctrl+C / Ctrl+X: stage the active pane's selection on the shared clipboard.
  void _clipboardStage({required bool cut}) {
    if (ref.read(engineControllerProvider).phase != EnginePhase.ready) return;
    final idx = ref.read(activePaneProvider);
    final st = ref.read(paneProvider(idx));
    if (st.remote == null) return;
    final sel = st.selectedEntries;
    if (sel.isEmpty) return;
    final clip = ref.read(clipboardControllerProvider.notifier);
    cut
        ? clip.cut(st.remote!, st.path, sel)
        : clip.copy(st.remote!, st.path, sel);
  }

  /// Ctrl+V: paste the clipboard into the active pane (copy, or move for a cut),
  /// asking how to resolve name collisions. Shared with the per-pane menu.
  Future<void> _pasteIntoActive() async {
    if (ref.read(engineControllerProvider).phase != EnginePhase.ready) return;
    final idx = ref.read(activePaneProvider);
    await pasteClipboardInto(
      context,
      ref,
      dest: ref.read(paneProvider(idx)),
      paneIndex: idx,
    );
  }

  /// Delete on the active pane: every selected entry. (The tree view handles its
  /// own Delete key; its selection spans folders.)
  Future<void> _deleteActiveSelection({bool forGood = false}) async {
    if (ref.read(engineControllerProvider).phase != EnginePhase.ready) return;
    await selectionDelete(
      context,
      ref,
      ref.read(activePaneProvider),
      forGood: forGood,
    );
  }

  /// Ctrl+Shift+F: the active pane's search box, reaching into subfolders.
  /// The text already typed is kept, so a This-folder search that came up
  /// short becomes a Subfolders one without retyping it.
  void _openSearch() {
    if (ref.read(engineControllerProvider).phase != EnginePhase.ready) return;
    final idx = ref.read(activePaneProvider);
    if (ref.read(paneProvider(idx)).remote == null) return;
    ref.read(paneProvider(idx).notifier).setSearchScope(SearchScope.subfolders);
    ref.read(paneFilterFocusProvider(idx)).requestFocus();
  }

  /// Scan the active pane's folder for content-identical duplicate files and
  /// let the user delete redundant copies. Refreshes the pane after deletes.
  void _openDedupe() =>
      findDuplicates(context, ref, ref.read(activePaneProvider));

  /// Ctrl+L / Alt+D: pop the active pane's address bar into edit mode.
  void _editActivePath() {
    final idx = ref.read(activePaneProvider);
    if (ref.read(paneProvider(idx)).remote == null) return;
    ref.read(pathEditRequestProvider(idx).notifier).state++;
  }

  /// Records a pane's arrival at a new remote+folder into the recents list.
  /// Fires on the (fs, path) change (even while still loading) so navigation is
  /// captured immediately; ignores selection/loading-only state changes.
  void _recordNav(BrowserState? prev, BrowserState next) {
    final r = next.remote;
    if (r == startupCloudFolder) return;
    if (r == null) {
      // Back on the page with the disks.
      if (prev?.remote != null) {
        unawaited(ref.read(windowsDisksProvider.notifier).look());
      }
      return;
    }
    final changed =
        prev == null || prev.remote?.fs != r.fs || prev.path != next.path;
    if (!changed) return;
    ref.read(recentLocationsProvider.notifier).record(r, next.path);
  }

  /// The Ctrl+K command-palette catalogue: app actions (gated the same way as
  /// their toolbar buttons) followed by a "Go to" entry per remote.
  List<PaletteAction> _paletteActions(BuildContext context) {
    final idx = ref.read(activePaneProvider);
    BrowserController pane() => ref.read(paneProvider(idx).notifier);
    // With window tabs every place is a step that Back returns from.
    void go(Remote remote, String path) => ref.read(windowTabsProvider).enabled
        ? pane().goTo(remote, path)
        : pane().open(remote, path: path);
    final advanced = ref.read(advancedModeProvider);
    final remotes = ref.read(remotesProvider).valueOrNull ?? const [];
    final active = ref.read(paneProvider(idx));
    final activeRemote = active.remote;
    final bookmarks = ref.read(orderedBookmarksProvider);
    final pinned =
        activeRemote != null &&
        ref
            .read(bookmarksProvider.notifier)
            .isPinned(activeRemote.fs, active.path);
    // Recents, minus the current folder and anything already shown as a favorite.
    final pinnedKeys = bookmarks.map((b) => b.key).toSet();
    final currentKey = activeRemote == null
        ? null
        : '${activeRemote.fs}|${active.path}';
    final recents = ref
        .read(recentLocationsProvider)
        .where((l) => l.key != currentKey && !pinnedKeys.contains(l.key))
        .take(8);

    final scope = CommandScope(context, ref);
    final terminal = AppCommands.openTerminalHere;
    final actions = [
      // The console, below the files or with a tab of its own.
      if (advanced && !active.activeIsConsole)
        PaletteAction(
          label: 'Console',
          icon: Icons.terminal,
          hint: 'Ctrl+J',
          keywords: 'terminal command line cli shell rclone advanced',
          run: () => AppCommands.console.call(CommandScope(context, ref)),
        ),
      if (terminal.applies(scope) && terminal.blocked(scope) == null)
        PaletteAction(
          label: terminal.label(scope),
          icon: Icons.terminal,
          keywords: 'command prompt powershell shell console',
          run: () => terminal.call(scope),
        ),
      if (advanced)
        PaletteAction(
          label: 'Console in a new tab',
          icon: Icons.terminal,
          keywords: 'terminal command line cli shell rclone advanced',
          run: () => pane().newConsoleTab(),
        ),
      if (activeRemote != null)
        PaletteAction(
          label: 'Search here and in subfolders…',
          icon: Icons.search,
          hint: 'Ctrl+Shift+F',
          keywords: 'find recursive subfolders',
          run: _openSearch,
        ),
      if (activeRemote != null)
        PaletteAction(
          label: 'Find duplicate files…',
          icon: Icons.content_copy_outlined,
          keywords: 'dedupe duplicates redundant copies reclaim space',
          run: _openDedupe,
        ),
      if (activeRemote != null && !activeRemote.isLocal)
        PaletteAction(
          label: "Test this remote's connection",
          icon: Icons.wifi_tethering,
          keywords: 'reachable ping check about connectivity',
          run: () => runConnectionTest(context, ref, activeRemote),
        ),
      // Only offer to pin a real subfolder (a remote's root is already one tap
      // away via "Go to <remote>"). Unpin stays available wherever it's pinned.
      if (activeRemote != null && (active.path.isNotEmpty || pinned))
        PaletteAction(
          label: pinned
              ? 'Remove this folder from Favorites'
              : 'Pin this folder to Favorites',
          icon: pinned ? Icons.star : Icons.star_border,
          keywords: 'bookmark favourite pin shortcut',
          run: () => toggleFavorite(ref, activeRemote, active.path),
        ),
      for (final bm in bookmarks)
        PaletteAction(
          label: bm.label,
          icon: Icons.star,
          hint: 'Favorite',
          keywords: 'bookmark favourite pinned ${bm.type}',
          isPlace: true,
          run: () => go(bm.remote, bm.path),
        ),
      for (final loc in recents)
        PaletteAction(
          label: loc.label,
          icon: Icons.history,
          hint: 'Recent',
          keywords: 'recent history visited ${loc.remote.type}',
          isPlace: true,
          run: () => go(loc.remote, loc.path),
        ),
      PaletteAction(
        label: 'Add or encrypt a remote',
        icon: Icons.add,
        keywords: 'new cloud connection account crypt',
        run: () => showAddRemoteDialog(context),
      ),
      PaletteAction(
        label: 'Settings',
        icon: Icons.settings_outlined,
        keywords: 'preferences options layout look theme skin advanced config',
        run: () => showSettingsDialog(context),
      ),
      PaletteAction(
        label: 'Keyboard shortcuts',
        icon: Icons.keyboard_outlined,
        hint: 'F1',
        keywords: 'help keys cheat sheet',
        run: () => showShortcutsDialog(context),
      ),
      PaletteAction(
        label: 'New tab',
        icon: Icons.tab,
        hint: 'Ctrl+T',
        run: () => pane().newTab(),
      ),
      PaletteAction(
        label: 'Toggle details pane',
        icon: Icons.info_outline,
        hint: 'Ctrl+I',
        keywords: 'inspector properties',
        run: () =>
            ref.read(sidePanesProvider.notifier).toggle(SidePane.details),
      ),
      PaletteAction(
        label: 'Toggle sidebar',
        icon: Icons.menu,
        keywords: 'locations remotes show hide',
        run: () =>
            ref.read(sidePanesProvider.notifier).toggle(SidePane.navigation),
      ),
      PaletteAction(
        label: ref.read(singlePaneProvider) ? 'Split' : 'Close the split',
        icon: Icons.chevron_right,
        glyph: Glyph.splitView,
        hint: CommandScope(context, ref).shortcutOf(AppCommands.splitView),
        keywords: kSplitAlsoCalled,
        run: () => toggleSplit(CommandScope(context, ref)),
      ),
      if (advanced)
        PaletteAction(
          label: 'Saved tasks',
          icon: Icons.checklist_rounded,
          keywords: 'schedule jobs recurring',
          run: () => showTasksDialog(context),
        ),
      if (advanced && ref.read(serveEnabledProvider))
        PaletteAction(
          label: 'Serve / Share on LAN',
          icon: Icons.cast_connected,
          keywords: 'http webdav share network',
          run: () => showServeDialog(context),
        ),
      // In a Flatpak the action stays listed but explains itself: hiding it
      // reads as "Airclone cannot do this", when the truth is that this PACKAGE
      // cannot and the AppImage can. See showMountUnavailableInFlatpakDialog.
      if (advanced && (ref.read(mountEnabledProvider) || kRunningInFlatpak))
        PaletteAction(
          label: 'Mount as a drive',
          icon: Icons.usb,
          keywords: 'drive letter winfsp vfs',
          run: () => ref.read(mountEnabledProvider)
              ? showMountDialog(context)
              : showMountUnavailableInFlatpakDialog(context),
        ),
      for (final r in remotes)
        PaletteAction(
          label: 'Go to ${displayName(r.name)}',
          icon: r.isLocal ? Icons.computer : Icons.cloud_outlined,
          hint: serviceName(r.type),
          keywords:
              'open browse remote location ${r.type} ${serviceName(r.type)}',
          isPlace: true,
          run: () => go(r, ''),
        ),
    ];
    return scope.spec.shell == null
        ? actions
        : [...paletteCommands(scope), ...actions.where((a) => a.isPlace)];
  }

  AppLayout? _followed;

  /// Tabs, keys, remembered views and sizes follow the layout. Providers cannot
  /// change during a build, so it happens right after the frame. The first time
  /// it happens before the first frame is drawn: `runApp` builds the tree and
  /// draws it in two steps, and a microtask runs between them. A first frame
  /// without the files would be drawn for nothing, and that takes long.
  void _follow(AppLayout shown) {
    if (shown == _followed) return;
    final first = _followed == null;
    _followed = shown;
    void arrange() {
      if (!mounted) return;
      arrangeWindow(ref, _followed!);
      if (first) startupMark('window arranged');
    }

    first
        ? scheduleMicrotask(arrange)
        : WidgetsBinding.instance.addPostFrameCallback((_) => arrange());
  }

  @override
  Widget build(BuildContext context) {
    // When a transfer job ends, re-list both panes so a just-copied/uploaded
    // file shows up without a manual refresh. (Transfers are async rclone jobs
    // that complete a moment after the drop.) One that failed or was stopped has
    // done a part of it, which has to show as well.
    // Record folder visits (per pane) for the command palette's "Recent" list.
    ref.listen(
      paletteRequestProvider,
      (_, _) => showCommandPalette(context, _paletteActions(context)),
    );
    ref.listen(undoHistoryProvider, (previous, next) {
      final action = next.firstOrNull;
      final form = ref.read(deviceFormProvider);
      if (action == null ||
          (previous ?? const []).contains(action) ||
          form == DeviceForm.desktop ||
          form == DeviceForm.web) {
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !identical(ref.read(undoHistoryProvider).firstOrNull, action)) {
          return;
        }
        final tv = form == DeviceForm.tv;
        final menu = layoutSpec(ref.read(shownLayoutProvider)).shell == null
            ? 'Tools or More'
            : 'More';
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                '${action.rename ? 'Renamed to "${displayName(action.items.single.name)}".' : '${action.items.length} moved.'}'
                '${tv ? ' Undo is in the $menu menu.' : ''}',
              ),
              // A remote control cannot get to a button in a message.
              action: tv
                  ? null
                  : SnackBarAction(
                      label: 'Undo',
                      onPressed: () =>
                          undoFileAction(context, ref, expected: action),
                    ),
            ),
          );
      });
    });
    ref.listen(browserAProvider, _recordNav);
    ref.listen(browserBProvider, _recordNav);
    ref.listen(jobsControllerProvider, (prev, next) {
      final was = {for (final j in (prev ?? const [])) j.id: j.status};
      final justDone = [
        for (final j in next)
          if (j.isFinished && was[j.id] != j.status) j,
      ];
      final sizes =
          ProviderScope.containerOf(
            context,
            listen: false,
          ).exists(folderSizesProvider)
          ? ref.read(folderSizesProvider.notifier)
          : null;
      // A background count waits while anything is transferred.
      if (next.any((j) => j.isRunning) !=
          (prev ?? []).any((j) => j.isRunning)) {
        sizes?.transfersChanged();
      }
      if (justDone.isNotEmpty) {
        sizes?.jobsChanged(justDone);
        ref.read(storageBookProvider.notifier).jobsEnded(justDone);
        ref.read(browserAProvider.notifier).refresh();
        ref.read(browserBProvider.notifier).refresh();
      }
    });
    // Android: a backup left by a previous install. Listened for (rather than
    // probed once at startup) because a FRESH install has no storage permission
    // yet — the probe only succeeds after the user grants All Files Access,
    // which may be minutes into the session. That is precisely the user this
    // offer exists for, so it must still reach them.
    ref.listen(restorableBackupProvider, (_, next) {
      final found = next.valueOrNull;
      if (found != null) unawaited(_offerBackupRestore(found));
    });
    if (ref.watch(engineChoiceAllowedProvider)) {
      ref.listen(betaChoiceProvider, (_, next) {
        final choice = next.valueOrNull;
        if (choice != null && !next.isLoading) _tellAboutBeta(choice);
      });
    }
    final layout = arrangementOf(
      ref.watch(shownLayoutProvider),
      ref.watch(deviceFormProvider),
    );
    _follow(layout);
    final shell = _shell(context, layout);
    if (HostPlatform.isWeb) return KeysOnTop(child: shell);
    final engine = ref.watch(engineControllerProvider);
    ref.listen(engineControllerProvider.select((e) => e.starting), (_, next) {
      _trackEngine(next);
    });
    final color = AircloneTheme.of(context);
    // On a television the files page has the card itself.
    final inPage = layoutSpec(layout).shell == null
        ? androidIsTelevision
        : ref.watch(deviceFormProvider) == DeviceForm.tv;
    return KeysOnTop(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Column(
            children: [
              Expanded(child: shell),
              if (_slowEngine && engine.starting)
                ColoredBox(
                  color: color.surfaceRaised,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Space.x4,
                      vertical: Space.x1,
                    ),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        'Still starting the engine…',
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: color.textMuted),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (!inPage) const EngineGateOver(),
        ],
      ),
    );
  }

  Widget _shell(BuildContext context, AppLayout layout) {
    BrowserController activePane() =>
        ref.read(paneProvider(ref.read(activePaneProvider)).notifier);
    // It arranges itself for every size and device, and has keys of its own:
    // Backspace, for one, goes back in Explorer.
    if (layoutSpec(layout).shell case final shell?) return shell();
    // Phone-sized windows get the touch-first shell (bottom tabs, one pane).
    // The listeners above stay active for both shells.
    //
    // A TELEVISION takes that shell too, whatever its width. A 1080p TV reports
    // 960dp and would otherwise land on the desktop shell below, whose primary
    // verbs are right-click, hover and drag - none of which a D-pad remote can
    // produce. The touch shell is the one that already works here: its
    // single-tap-to-open maps exactly onto the remote's centre button, and
    // isTouchPrimary is already true on Android, so no gesture rewiring is
    // needed. TV-specific chrome (side rail, overscan, focus) lives inside it.
    if (androidIsTelevision || MediaQuery.sizeOf(context).width < 700) {
      return const MobileHomeScreen();
    }
    return Scaffold(
      body: CallbackShortcuts(
        bindings: {
          const _ArrowKey(LogicalKeyboardKey.arrowLeft): () =>
              activePane().back(),
          const _ArrowKey(LogicalKeyboardKey.arrowRight): () =>
              activePane().forward(),
          const _ArrowKey(LogicalKeyboardKey.arrowUp): () => activePane().up(),
          const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
              ref
                  .read(paneFilterFocusProvider(ref.read(activePaneProvider)))
                  .requestFocus(),
          const SingleActivator(LogicalKeyboardKey.keyI, control: true): () =>
              ref.read(inspectorVisibleProvider.notifier).update((v) => !v),
          const SingleActivator(LogicalKeyboardKey.keyJ, control: true): () =>
              AppCommands.console.call(CommandScope(context, ref)),
          const SingleActivator(
            LogicalKeyboardKey.keyS,
            control: true,
            shift: true,
          ): () =>
              toggleSplit(CommandScope(context, ref)),
          const SingleActivator(LogicalKeyboardKey.keyT, control: true): () =>
              activePane().newTab(),
          const SingleActivator(LogicalKeyboardKey.keyW, control: true): () {
            final idx = ref.read(activePaneProvider);
            ref
                .read(paneProvider(idx).notifier)
                .closeTab(ref.read(paneProvider(idx)).activeTab);
          },
          // NOTE: keys that collide with text editing (Space/Enter/Escape/
          // Delete/Backspace + Ctrl+A/C/X/V) are deliberately NOT bound here.
          // A matched CallbackShortcuts binding always consumes the event, so
          // binding them would make those keys dead inside the filter box and
          // address bar (verified empirically). They live in _onKey below,
          // which yields to focused text fields.
          const SingleActivator(LogicalKeyboardKey.f2): _renameActiveSelection,
          const SingleActivator(LogicalKeyboardKey.f1): () =>
              showShortcutsDialog(context),
          const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
              showCommandPalette(context, _paletteActions(context)),
          const SingleActivator(
            LogicalKeyboardKey.keyF,
            control: true,
            shift: true,
          ): _openSearch,
          // Explorer/Finder muscle memory: F5 refresh, and Ctrl+L / Alt+D
          // focus the address bar for typing a path (Backspace-up is in
          // _onKey with the other colliding keys).
          const SingleActivator(LogicalKeyboardKey.f5): () =>
              refreshPane(ref, ref.read(activePaneProvider)),
          const SingleActivator(LogicalKeyboardKey.keyL, control: true):
              _editActivePath,
          const SingleActivator(LogicalKeyboardKey.keyD, alt: true):
              _editActivePath,
        },
        child: Focus(
          focusNode: ref.watch(classicKeysProvider),
          autofocus: true,
          onKeyEvent: _onKey,
          // This shell also runs on ANDROID TABLETS (anything ≥700px wide),
          // where the system status bar and gesture pill overlay the window.
          // Without this the top bar drew underneath them — the clock landed on
          // the "Airclone" wordmark and the wifi/battery icons sat on top of the
          // toolbar's own buttons. The phone shell has always had this (see
          // mobile_home.dart); the desktop shell never did because desktop
          // platforms have a real title bar. SafeArea is inert where the view
          // padding is zero, so no platform gate is needed.
          child: const SafeArea(child: ClassicShell()),
        ),
      ),
    );
  }
}

/// Alt with an arrow, which goes to another folder. On an Apple keyboard it moves
/// through the text while somebody types, as it does in the other layouts.
class _ArrowKey extends SingleActivator {
  const _ArrowKey(super.trigger) : super(alt: true);

  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) =>
      !(isAppleKeys && textEditingHasFocus()) && super.accepts(event, state);
}
