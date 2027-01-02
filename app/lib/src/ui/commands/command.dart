/// What a command is, and what it acts on. The commands themselves are in
/// `app_commands.dart`.
library;

import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/advanced_mode.dart';
import '../../state/app_layout.dart';
import '../../state/arranged_layout.dart';
import '../../state/cloud_placeholder.dart';
import '../../state/bookmarks_controller.dart';
import '../../state/browser_controller.dart';
import '../../state/clipboard_controller.dart';
import '../../state/explorer_view.dart';
import '../../state/engine_controller.dart';
import '../../state/file_undo.dart';
import '../../state/layout_options.dart';
import '../../state/linux_options.dart';
import '../../state/name_conflict.dart' show placeOf;
import '../../state/pane_layout.dart';
import '../../state/recycle_bin.dart';
import '../../state/remote_features.dart';
import '../../state/shell_layout.dart';
import '../../state/sync_source.dart';
import '../../state/thumbnail_rule.dart';
import '../../state/window_tabs.dart';
import '../icons/glyphs.dart' show Glyph;
import '../inspector_panel.dart' show inspectorVisibleProvider;
import '../layout_kit/sides_fit.dart';
import '../layouts/layout_spec.dart';
import '../pane_drag.dart' show joinPath;
import 'console_commands.dart' show watchConsoles;
import 'entry_target.dart';
import 'side_panes.dart';
import 'window_scope.dart';

enum PlaceKind { favorite, location, disk, cloud }

/// A row of the navigation pane or a tile of This PC.
@immutable
class CommandPlace {
  const CommandPlace(this.kind, this.remote, {this.path = ''});
  final PlaceKind kind;
  final Remote remote;
  final String path;
}

typedef FolderRef = ({Remote remote, String path});

/// What a command acts on, read once when it is made: the entries that are
/// selected in [pane] or were [clicked], or a [place] or tab that was
/// right-clicked, or (with [background]) the open folder itself.
///
/// Make a new one for every menu, button press and key. A widget that draws
/// commands calls [watchCommands] so that it is rebuilt when they change.
class CommandScope {
  /// From any [context] and [ref] in the window. The command gets those of the
  /// window itself, because it can outlive the bar or menu that started it.
  CommandScope(
    BuildContext context,
    WidgetRef ref, {
    int? pane,
    EntryLoc? clicked,
    CommandPlace? place,
    int? clickedTab,
    bool background = false,
  }) : this._(
         windowOf(context, ref),
         pane,
         clicked,
         place,
         clickedTab,
         background,
       );

  CommandScope._(
    WindowScope window,
    int? pane,
    this.clicked,
    this.place,
    this.clickedTab,
    this.background,
  ) : context = window.context,
      ref = window.ref,
      pane = pane ?? window.ref.read(activePaneProvider);

  final BuildContext context;
  final WidgetRef ref;

  /// 0 left, 1 right; the active one unless given.
  final int pane;

  /// The entry under the pointer. When it is part of the selection the command
  /// acts on the whole selection, otherwise on this entry alone.
  final EntryLoc? clicked;
  final CommandPlace? place;
  final bool background;

  /// The id of the window tab that was right-clicked.
  final int? clickedTab;

  late final BrowserState state = ref.read(paneProvider(pane));
  late final BrowserState other = ref.read(paneProvider(otherPane));
  BrowserController get controller => ref.read(paneProvider(pane).notifier);

  int get otherPane => pane == 0 ? 1 : 0;

  /// Where the other side is on the screen.
  AxisDirection get otherIs {
    if (ref.read(sidePanesProvider).sides == SidesFit.stacked) {
      return pane == 1 ? AxisDirection.up : AxisDirection.down;
    }
    final mirrored = Directionality.maybeOf(context) == TextDirection.rtl;
    return (pane == 1) != mirrored ? AxisDirection.left : AxisDirection.right;
  }

  late final bool split = !ref.read(singlePaneProvider);

  /// The layout the window is arranged for, and what it has. A command that is
  /// different per layout asks [spec], not which layout it is.
  late final AppLayout layout = ref.read(arrangedLayoutProvider);
  late final LayoutSpec spec = layoutSpec(layout);

  /// The key of [c] in this layout, in words, such as `Ctrl+Shift+N`.
  String? shortcutOf(AppCommand c) => spec.keys.wordsOf(c.id).firstOrNull;

  Remote? get remote => state.remote;
  late final bool advanced = ref.read(advancedModeProvider);

  late final EntryLoc? _hit = () {
    if (!state.search.inSubfolders) return null;
    final hit = state.search.selectedHit;
    return hit == null ? null : searchHitLoc(ref, pane, hit);
  }();

  /// The entries acted on, by the folder they live in.
  late final List<EntryGroup> groups = () {
    if (place != null || background || remote == null) {
      return const <EntryGroup>[];
    }
    if (clicked case final loc?) return targetGroups(state, loc);
    if (state.search.inSubfolders) {
      return [
        if (_hit case final hit?) EntryGroup(hit.parentPath, [hit.file]),
      ];
    }
    return selectionGroups(state);
  }();

  late final List<RcloneFile> files = [for (final g in groups) ...g.files];

  /// The entry acted on, when it is exactly one.
  late final EntryLoc? one = () {
    if (files.length != 1) return null;
    final folder = groups.single.parentPath;
    for (final loc in [clicked, _hit]) {
      if (loc?.parentPath == folder && loc?.file == files.single) return loc;
    }
    final siblings = state.childrenOf(folder) ?? const <RcloneFile>[];
    return EntryLoc(
      parentPath: folder,
      file: files.single,
      siblings: siblings,
      visibleSiblings: state.viewMode.byPath
          ? state.shownIn(folder, siblings)
          : state.beside(files.single),
    );
  }();

  /// [one], when it is a file.
  EntryLoc? get oneFile => one?.file.isDir ?? true ? null : one;

  /// The folders among what is acted on.
  late final List<FolderRef> folders = [
    if (place case final p?) (remote: p.remote, path: p.path),
    for (final g in groups)
      for (final f in g.files)
        if (f.isDir) (remote: remote!, path: joinPath(g.parentPath, f.name)),
  ];

  /// The one folder meant: the place or folder clicked, or else the open one.
  /// Null when files or several things are selected.
  late final FolderRef? folder = place == null && groups.isEmpty
      ? (remote == null ? null : (remote: remote!, path: state.openFolder))
      : (folders.length == 1 && files.length < 2 ? folders.single : null);

  /// What [r] can do, by rclone's names, or null while that is not known. The
  /// first time asks the remote, without waiting for the answer.
  Map<String, bool>? featuresOf(Remote r) {
    final known = ref.read(remoteFeaturesProvider(r.fs)).valueOrNull;
    return known == null || known.isEmpty ? null : known;
  }

  /// Whether [path] on [r] is known to be the top of a storage that keeps only
  /// buckets, so files cannot be copied or moved there without choosing one.
  /// Never starts an engine call: an unknown destination is checked once by
  /// the transfer itself.
  bool holdsOnlyBuckets(Remote r, String path) {
    if (path.isNotEmpty) return false;
    final provider = bucketsOnlyAtProvider((fs: r.fs, path: path));
    if (ref.exists(provider)) {
      final checked = ref.read(provider).valueOrNull;
      if (checked != null) return checked;
    }
    // A path behind the remote's name is inside a bucket, not at its top.
    if (placeOf(r.fs).length > 1) return false;
    // A wrapper may point at a bucket or inside one, so its type says nothing.
    if (_wrapperTypes.contains(r.type)) return false;
    final featureProvider = remoteFeaturesProvider(r.fs);
    final features = ref.exists(featureProvider) ? featuresOf(r) : null;
    if (features != null) return features['BucketBased'] == true;
    return _bucketBasedTypes.contains(r.type);
  }

  /// Whether a move to [to] stays on the server: nothing is downloaded or
  /// uploaded.
  bool movesOnServer(Remote to) =>
      remote == to && featuresOf(to)?['Move'] == true;

  /// What the user calls the bin that a delete here moves things to, such as
  /// `Trash`. Null when it deletes for good, or while that is not known.
  late final String? binName = () {
    final r = remote;
    if (r == null || !usesBin(r) || groups.isEmpty) return null;
    if (groups.length > _mostBinFolders) return null;
    final names = {
      for (final g in groups)
        ref.read(binNameProvider((fs: r.fs, folder: g.parentPath))).valueOrNull,
    };
    return names.length == 1 ? names.single : null;
  }();

  late final WindowTabsState tabs = ref.read(windowTabsProvider);

  /// Position of the tab meant: the one clicked, or else the one in front.
  late final int tabIndex = () {
    if (!tabs.enabled) return state.activeTab;
    final at = tabs.tabs.indexWhere((t) => t.id == clickedTab);
    return at < 0 ? tabs.current : at;
  }();
  int get tabId => tabs.tabs[tabIndex].id;
}

/// A selection in search results can be spread over thousands of folders, and
/// each of them is a question to the system. A menu says "Delete" then.
const _mostBinFolders = 8;

/// Backends whose `Features.BucketBased` is true in rclone v1.76.1. This set
/// mirrors `BucketBased` in rclone, and is only a last guess for an unopened
/// remote at its root; the transfer itself asks the engine. `azurefiles` is
/// not in it: its root is a real folder and can take files.
const _bucketBasedTypes = {
  's3',
  'b2',
  'google cloud storage',
  'azureblob',
  'swift',
  'oracleobjectstorage',
  'qingstor',
  'storj',
  'internetarchive',
  'memory',
};

/// Backends that show another remote's files, so their type never settles
/// whether their top level holds buckets.
const _wrapperTypes = {
  'alias',
  'cache',
  'chunker',
  'combine',
  'compress',
  'crypt',
  'hasher',
  'union',
};

/// Rebuild the calling widget when anything the commands look at changes.
void watchCommands(WidgetRef ref) {
  watchConsoles(ref);
  ref.watch(engineControllerProvider.select((e) => e.phase));
  for (final pane in const [0, 1]) {
    final state = ref.watch(paneProvider(pane));
    final remote = state.remote;
    if (remote != null) {
      ref.watch(remoteFeaturesProvider(remote.fs));
      ref.watch(bucketsOnlyAtProvider((fs: remote.fs, path: state.openFolder)));
    }
    if (remote != null && usesBin(remote)) {
      final groups = selectionGroups(state);
      for (final folder in {
        state.openFolder,
        if (groups.length <= _mostBinFolders)
          for (final g in groups) g.parentPath,
      }) {
        ref.watch(binNameProvider((fs: remote.fs, folder: folder)));
      }
    }
  }
  ref
    ..watch(activePaneProvider)
    ..watch(singlePaneProvider)
    ..watch(windowTabsProvider)
    ..watch(arrangedLayoutProvider)
    ..watch(explorerViewProvider)
    ..watch(layoutOptionsProvider)
    ..watch(linuxOptionsProvider)
    ..watch(clipboardControllerProvider)
    ..watch(undoHistoryProvider)
    ..watch(undoRunningProvider)
    ..watch(syncSourceProvider)
    ..watch(bookmarksProvider)
    ..watch(advancedModeProvider)
    ..watch(layoutOptionsProvider)
    ..watch(thumbRuleProvider)
    ..watch(thumbnailOptInProvider)
    ..watch(inspectorVisibleProvider)
    ..watch(sidebarVisibleProvider)
    ..watch(previewPaneVisibleProvider)
    ..watch(pathBarVisibleProvider)
    ..watch(statusBarVisibleProvider)
    ..watch(paneSplitOrientationProvider)
    ..watch(sidePanesProvider)
    ..watch(jobsDockExpandedProvider);
}

/// How a menu row shows that it is on: a tick, or a dot for one of several.
enum CommandMark { check, radio }

String? _never(CommandScope _) => null;
bool _always(CommandScope _) => true;

/// One thing the user can do. The command bar, its "See more" menu, every
/// right-click menu and the keyboard read the same objects. Which keys run it is
/// up to the layout: `layout_keys.dart`, by [id].
class AppCommand {
  const AppCommand({
    required this.id,
    required this.label,
    this.icon,
    this.glyph,
    this.part,
    this.applies = _always,
    this._blocked = _never,
    this.children,
    this.points,
    this.mark,
    this.isOn,
    this.whileTyping = false,
    this.danger = false,
    this.optional = false,
    this.byKey,
    this.short,
    this.detail,
    this.run,
  }) : assert((run == null) != (children == null));

  final String id;
  final String Function(CommandScope s) label;

  /// A word to use on a button when the whole [label] does not fit.
  final String? short;

  /// More to say in the tooltip, such as a full path.
  final String? Function(CommandScope s)? detail;
  final IconData Function(CommandScope s)? icon;

  /// Our own sign, in every layout, where no font has one that says it.
  final Glyph? glyph;

  /// Only layouts with this part have the command.
  final LayoutPart? part;

  /// Only layouts that name it in `LayoutSpec.extras` have it.
  final bool optional;

  /// Whether the layout in use has it at all, whatever is selected.
  bool isIn(LayoutSpec layout) =>
      (part == null || layout.parts.contains(part)) &&
      (!optional || layout.extras.contains(id));

  /// What its keys do, when that is not [run], whatever is selected.
  final void Function(CommandScope s)? byKey;

  /// Whether it makes sense here at all, or this build can do it; hidden when
  /// not.
  final bool Function(CommandScope s) applies;

  /// Why it cannot run right now; shown disabled with this reason.
  final String? Function(CommandScope s) _blocked;

  String? blocked(CommandScope s) => blockedBeforeEngine(s) ?? _blocked(s);

  /// Why it has to wait for the engine, or null when it does not have to. What
  /// only touches the window, or folders of this device, works at once. Any
  /// other id waits, one added later too.
  String? blockedBeforeEngine(CommandScope s) {
    final phase = s.ref.read(engineControllerProvider).phase;
    if (phase == EnginePhase.ready || _worksWithoutEngine(s)) return null;
    return switch (phase) {
      EnginePhase.needsPassword => 'Unlock your config first',
      EnginePhase.notInstalled => 'The rclone engine is not installed',
      EnginePhase.error => 'The engine could not start',
      EnginePhase.provisioning => 'The engine is still being set up',
      _ => 'The engine is still starting',
    };
  }

  bool _worksWithoutEngine(CommandScope s) {
    if (_windowOnly.contains(id) || _windowFamilies.any(id.startsWith)) {
      return true;
    }
    bool here(Remote? r) => r != null && r.isLocal;
    return switch (id) {
      // Folders are read from the disk. A file has to be previewed.
      'open' || 'openItem' || 'openNewTab' || 'openOtherPane' =>
        s.folders.isNotEmpty &&
            s.folders.length == (s.place == null ? s.files.length : 1) &&
            s.folders.every((f) => here(f.remote)),
      'copyPath' ||
      'properties' ||
      'getInfo' => here(s.place?.remote ?? s.remote),
      'pin' || 'openTerminal' => here(s.folder?.remote),
      'openTerminalHere' || 'openWith' || 'reveal' => here(s.remote),
      _ => false,
    };
  }

  /// `tab.1`, `view.details`, `group.type`, `order.size`.
  static const _windowFamilies = ['tab.', 'view.', 'group.', 'order.'];

  static const _windowOnly = {
    // Getting around
    ...{'back', 'forward', 'up', 'goHome', 'refresh', 'editAddress'},
    ...{'goToFolder', 'search', 'nextRegion', 'previousRegion'},
    // The selection
    ...{'selectAll', 'selectNone', 'invertSelection', 'selectPattern'},
    // Menus, whose entries each answer for themselves
    ...{'new', 'sort', 'view', 'show', 'groupBy', 'thumbnails', 'folderMenu'},
    // How files are shown
    ...{'sortName', 'sortModified', 'sortType', 'sortSize'},
    ...{'sortAscending', 'sortDescending'},
    ...{'iconsLarger', 'iconsSmaller', 'iconsNormal'},
    ...{'hiddenFiles', 'hiddenItems', 'foldersFirst', 'foldersOpen'},
    ...{'fullDates', 'captions', 'visibleColumns'},
    ...{'compactView', 'checkBoxes', 'extensions'},
    ...{'thumbnailScope', 'thumbnailsAll', 'thumbnailsPictures'},
    ...{'thumbnailsOff', 'thumbnailsNever'},
    // Parts of the window
    ...{'navPane', 'details', 'previewPane', 'pathBar', 'statusBar'},
    ...{
      'splitView',
      'splitOrientation',
      'splitAdaptive',
      'splitSideBySide',
      'splitStacked',
      'transfersPanel',
      'showTransfers',
    },
    // Tabs
    ...{'newTab', 'duplicateTab', 'closeTab', 'closeOtherTabs'},
    ...{'closeTabsRight', 'reopenTab', 'nextTab', 'previousTab'},
    ...{'moveTabLeft', 'moveTabRight', 'tabOverview'},
    // The app, and its list of folders of this device
    ...{'keyboardHelp', 'settings', 'palette', 'addLocation'},
    'removeLocation',
  };

  /// A command with children opens a menu of these groups instead of running.
  final List<List<AppCommand>> Function(CommandScope s)? children;

  /// For a command that sends across: which way that is on the screen.
  final AxisDirection Function(CommandScope s)? points;
  final CommandMark? mark;
  final bool Function(CommandScope s)? isOn;

  /// Whether its keys also work while the search or address box has focus.
  final bool whileTyping;

  /// Deletes, or can delete.
  final bool danger;
  final FutureOr<void> Function(CommandScope s)? run;

  /// Runs it, unless it does not apply or is blocked.
  FutureOr<void> call(CommandScope s) {
    if (applies(s) && blocked(s) == null) return run?.call(s);
  }

  @override
  String toString() => 'AppCommand($id)';
}

/// [groups] as a menu shows them: what does not apply is left out, and so is a
/// group with nothing left in it. Draw a separator between the groups.
List<List<AppCommand>> menuGroups(
  CommandScope s,
  List<List<AppCommand>> groups,
) => [
  for (final group in groups)
    if ([
          for (final c in group)
            if (c.applies(s)) c,
        ]
        case final shown when shown.isNotEmpty)
      shown,
];

/// Counts requests to open the command palette, which the screen itself does.
final paletteRequestProvider = StateProvider<int>((_) => 0);
