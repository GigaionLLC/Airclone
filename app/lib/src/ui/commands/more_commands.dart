/// Commands only some layouts have: those whose `LayoutSpec.extras` names them.
/// Everywhere else they are in no menu, run by no key and not in the palette.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/layout_options.dart';
import '../../state/linux_options.dart';
import '../../state/local_locations.dart';
import '../../state/window_tabs.dart';
import '../column_header.dart' show SortKey;
import '../layouts/layout_spec.dart';
import 'command.dart';
import 'unmount_action.dart';

abstract final class MoreCommands {
  static AppCommand _more({
    required String id,
    required String Function(CommandScope s) label,
    IconData? icon,
    bool Function(CommandScope s)? applies,
    String? Function(CommandScope s)? blocked,
    String? Function(CommandScope s)? detail,
    CommandMark? mark,
    bool Function(CommandScope s)? isOn,
    bool whileTyping = false,
    required FutureOr<void> Function(CommandScope s) run,
  }) => AppCommand(
    id: id,
    optional: true,
    label: label,
    icon: icon == null ? null : (_) => icon,
    applies: (s) =>
        s.spec.extras.contains(id) && (applies == null || applies(s)),
    blocked: blocked ?? (_) => null,
    detail: detail,
    mark: mark,
    isOn: isOn,
    whileTyping: whileTyping,
    run: run,
  );

  // -- Going somewhere --------------------------------------------------------

  /// The user's own folder, or the start page where there is none.
  static final goHome = _more(
    id: 'goHome',
    label: (_) => 'Home',
    icon: Icons.home_outlined,
    whileTyping: true,
    run: (s) {
      final home = homeFolderOf([
        ...s.ref.read(drivesProvider),
        ...s.ref.read(userLocationsProvider),
      ]);
      return home == null ? s.controller.goHome() : s.controller.goTo(home, '');
    },
  );

  static Remote? homeFolderOf(Iterable<LocalLocation> places) => places
      .where((l) => l.kind == LocalKind.home)
      .map((l) => l.remote)
      .firstOrNull;

  /// The menu of the open folder, at its button.
  static final folderMenu = _more(
    id: 'folderMenu',
    label: (_) => 'Folder menu',
    icon: Icons.more_vert,
    applies: (s) => s.spec.folderMenu != null,
    blocked: _noFolder,
    run: (s) => s.spec.folderMenu!(s),
  );

  // -- The selection ----------------------------------------------------------

  static final selectPattern = _more(
    id: 'selectPattern',
    label: (_) => 'Select items matching\u2026',
    icon: Icons.checklist,
    applies: (s) => s.spec.selectPattern != null,
    blocked: (s) => s.state.search.inSubfolders
        ? 'Not available in search results'
        : s.state.visibleEntries.isEmpty
        ? 'There is nothing here to select'
        : null,
    run: (s) => s.spec.selectPattern!(s),
  );

  // -- How files are shown ----------------------------------------------------

  /// One size up or down, of the view in use: the grid and the list keep one
  /// each. The view itself never changes by it.
  static AppCommand _size(String id, String label, IconData icon, int by) =>
      _more(
        id: id,
        label: (_) => label,
        icon: icon,
        applies: (s) => s.spec.iconSteps != null,
        blocked: (s) {
          if (s.remote == null) return 'Open a folder to change its view';
          if (_sizes(s) == null) return 'This view has one size';
          if (by == 0 || _sizeAfter(s, by) != null) return null;
          return by > 0 ? 'These are the largest' : 'These are the smallest';
        },
        run: (s) =>
            _setSize(s, by == 0 ? _sizes(s)!.normal : _sizeAfter(s, by)!),
      );

  static final iconsLarger = _size('iconsLarger', 'Larger', Icons.zoom_in, 1);
  static final iconsSmaller = _size(
    'iconsSmaller',
    'Smaller',
    Icons.zoom_out,
    -1,
  );
  static final iconsNormal = _size(
    'iconsNormal',
    'Normal size',
    Icons.crop_free,
    0,
  );

  static bool _isGrid(CommandScope s) => s.state.viewMode == ViewMode.grid;

  static SizeSteps? _sizes(CommandScope s) => switch (s.state.viewMode) {
    ViewMode.grid => s.spec.iconSteps?.grid,
    ViewMode.list || ViewMode.tree => s.spec.iconSteps?.list,
    _ => null,
  };

  static double? _sizeAfter(CommandScope s, int by) {
    final steps = _sizes(s)!;
    final now = steps.all.indexOf(
      steps.nearest(_isGrid(s) ? s.state.gridSize : s.state.listSize),
    );
    return now + by < 0 || now + by >= steps.all.length
        ? null
        : steps.all[now + by];
  }

  static void _setSize(CommandScope s, double size) => _isGrid(s)
      ? s.controller.setGridSize(size)
      : s.controller.setListSize(size);

  /// Column and direction in one choice. Without a direction of its own, a click
  /// on it leaves the one it has.
  static AppCommand _order(
    String id,
    String label,
    SortKey key,
    bool up, {
    bool eitherWay = false,
  }) => _more(
    id: id,
    label: (_) => label,
    mark: CommandMark.radio,
    isOn: (s) =>
        s.state.sortKey == key && (eitherWay || s.state.ascending == up),
    blocked: (s) => s.remote == null ? 'Open a folder to sort it' : null,
    run: (s) => s.controller.setSort(key, ascending: up),
  );

  static final orders = [
    _order('order.nameUp', 'A-Z', SortKey.name, true),
    _order('order.nameDown', 'Z-A', SortKey.name, false),
    _order('order.newest', 'Last modified', SortKey.modified, false),
    _order('order.oldest', 'First modified', SortKey.modified, true),
    _order('order.size', 'Size', SortKey.size, false, eitherWay: true),
    _order('order.type', 'Type', SortKey.type, true, eitherWay: true),
  ];

  /// How many are not shown is said beside it: a file that is missing without a
  /// word looks deleted.
  static final hiddenItems = _more(
    id: 'hiddenItems',
    label: (s) {
      final n = s.state.leftOutIn(s.state.openFolder);
      return n == 0 ? 'Show hidden files' : 'Show hidden files ($n here)';
    },
    icon: Icons.visibility_off_outlined,
    mark: CommandMark.check,
    isOn: (s) => s.ref.read(layoutOptionsProvider).hiddenItems,
    run: (s) => s.ref
        .read(layoutOptionsProvider.notifier)
        .change((o) => o.copyWith(hiddenItems: !o.hiddenItems)),
  );

  static AppCommand _switch(
    String id,
    String label,
    bool Function(LinuxOptions o) isOn,
    LinuxOptions Function(LinuxOptions o) turn,
  ) => _more(
    id: id,
    label: (_) => label,
    mark: CommandMark.check,
    isOn: (s) => isOn(s.ref.read(linuxOptionsProvider)),
    run: (s) => s.ref.read(linuxOptionsProvider.notifier).change(turn),
  );

  static final foldersFirst = _switch(
    'foldersFirst',
    'Folders before files',
    (o) => o.foldersFirst,
    (o) => o.copyWith(foldersFirst: !o.foldersFirst),
  );
  static final foldersOpen = _switch(
    'foldersOpen',
    'Open folders in place',
    (o) => o.foldersOpen,
    (o) => o.copyWith(foldersOpen: !o.foldersOpen),
  );
  static final fullDates = _switch(
    'fullDates',
    'Dates in full',
    (o) => o.fullDates,
    (o) => o.copyWith(fullDates: !o.fullDates),
  );

  static final captions = _more(
    id: 'captions',
    label: (_) => 'Captions\u2026',
    icon: Icons.short_text,
    applies: (s) => s.spec.chooseCaptions != null && _isGrid(s),
    run: (s) => s.spec.chooseCaptions!(s),
  );
  static final visibleColumns = _more(
    id: 'visibleColumns',
    label: (_) => 'Visible columns\u2026',
    icon: Icons.view_column_outlined,
    applies: (s) => s.spec.chooseColumns != null && !_isGrid(s),
    run: (s) => s.spec.chooseColumns!(s),
  );

  // -- Remotes ----------------------------------------------------------------

  /// Takes the mounts of a remote away. It waits for files that are still on
  /// their way up, and stops waiting when it is chosen again.
  static final unmount = _more(
    id: 'unmount',
    label: (s) =>
        isWaitingToUnmount(s.ref, s.place!.remote) ? 'Keep mounted' : 'Unmount',
    icon: Icons.eject_outlined,
    applies: (s) =>
        s.place != null && mountsOf(s.ref, s.place!.remote).isNotEmpty,
    detail: (s) =>
        mountsOf(s.ref, s.place!.remote).map((m) => m.mountPoint).join(', '),
    run: (s) => unmountRemote(s.context, s.ref, s.place!.remote),
  );

  // -- Tabs -------------------------------------------------------------------

  static final numberedTabs = [
    for (var n = 1; n <= 9; n++)
      _more(
        id: 'tab.$n',
        label: (_) => 'Tab $n',
        whileTyping: true,
        applies: (s) => s.tabs.enabled && s.tabs.tabs.length >= n,
        run: (s) => s.ref
            .read(windowTabsProvider.notifier)
            .select(s.tabs.tabs[n - 1].id),
      ),
  ];

  static AppCommand _moveTab(String id, String label, int by) => _more(
    id: id,
    label: (_) => label,
    whileTyping: true,
    applies: (s) => s.tabs.enabled,
    blocked: (s) {
      if (s.tabs.tabs.length < 2) return 'This is the only tab';
      final to = s.tabIndex + by;
      if (to >= 0 && to < s.tabs.tabs.length) return null;
      return by < 0 ? 'This is the first tab' : 'This is the last tab';
    },
    run: (s) =>
        s.ref.read(windowTabsProvider.notifier).move(s.tabId, s.tabIndex + by),
  );

  static final moveTabLeft = _moveTab('moveTabLeft', 'Move tab left', -1);
  static final moveTabRight = _moveTab('moveTabRight', 'Move tab right', 1);

  static final tabOverview = _more(
    id: 'tabOverview',
    label: (_) => 'Show all tabs',
    icon: Icons.tab_unselected,
    whileTyping: true,
    applies: (s) => s.tabs.enabled && s.spec.tabOverview != null,
    run: (s) => s.spec.tabOverview!(s),
  );

  static final all = <AppCommand>[
    ...[goHome, folderMenu, selectPattern],
    ...[iconsLarger, iconsSmaller, iconsNormal, ...orders],
    ...[hiddenItems, foldersFirst, foldersOpen, fullDates],
    ...[captions, visibleColumns, unmount],
    ...[...numberedTabs, moveTabLeft, moveTabRight, tabOverview],
  ];

  static final allIds = {for (final c in all) c.id};
}

String? _noFolder(CommandScope s) =>
    s.remote == null ? 'Open a folder first' : null;
