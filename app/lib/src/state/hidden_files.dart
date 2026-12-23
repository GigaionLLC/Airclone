/// Which files and folders are hidden, and what a layout does with them.
///
/// One rule for every layout. What is left out of a view is left out of its
/// selection too (`BrowserController` sees to that), so no command ever takes a
/// file that is not on screen. A command on a folder still takes everything in
/// it, and checks for a taken name still see everything:
/// `BrowserState.knownNamesIn`.
library;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../native/native_probes.dart';
import '../rclone/models/remote.dart';
import 'app_layout.dart';
import 'arranged_layout.dart';
import 'cloud_placeholder.dart' show localAbsolutePath;
import 'host_platform.dart';
import 'layout_options.dart';
import 'pane_search.dart' show SearchHit;
import 'tree_state.dart' show leafOf, parentOf;

/// Layouts that can leave hidden items out. One belongs here once it says how
/// many it does not show: a file that is missing without a word looks deleted.
const kLayoutsThatHide = {AppLayout.explorer, AppLayout.mac, AppLayout.linux};

/// What the layout in use does with hidden items.
enum HiddenMode {
  /// They are like all others: the layout knows nothing of them.
  ignore,

  /// Listed, and drawn paler.
  show,

  /// Not listed.
  leaveOut,
}

final hiddenModeProvider = Provider<HiddenMode>((ref) {
  if (!kLayoutsThatHide.contains(ref.watch(arrangedLayoutProvider))) {
    return HiddenMode.ignore;
  }
  return ref.watch(layoutOptionsProvider.select((o) => o.hiddenItems))
      ? HiddenMode.show
      : HiddenMode.leaveOut;
});

/// Reads which names in each of some folders of this computer Windows hides, by
/// the folder's absolute path. A folder that cannot be read is not in the
/// answer. Never fails.
typedef HiddenFlagsReader =
    Future<Map<String, Set<String>>> Function(List<String> folders);

/// Null where there are no such flags, and in a test, which must not look at the
/// disks of the computer it runs on.
final hiddenFlagsProvider = Provider<HiddenFlagsReader?>(
  (_) =>
      HostPlatform.isWindows &&
          !HostPlatform.environment.containsKey('FLUTTER_TEST')
      ? _readFlags
      : null,
);

/// Off the main thread: a folder on a network drive can take a while.
Future<Map<String, Set<String>>> _readFlags(List<String> folders) async {
  try {
    return await compute(windowsHiddenNames, folders);
  } catch (_) {
    return const {};
  }
}

/// Files that Windows and its programs put into folders and hide there. On a
/// remote nothing else says that they are.
const _systemNames = {
  'desktop.ini',
  'thumbs.db',
  r'$recycle.bin',
  'system volume information',
};

/// Whether [remote] is a disk of a Windows computer, where being hidden is a
/// flag of the file and a leading dot means nothing.
bool isWindowsDisk(Remote remote) {
  if (!remote.isLocal && remote.type != 'local') return false;
  if (RegExp(r'^([A-Za-z]:|[\\/]{2})').hasMatch(remote.fs)) return true;
  return !remote.isLocal && HostPlatform.isWindows;
}

/// What a pane knows of the hidden items on its remote.
@immutable
class HiddenItems {
  const HiddenItems({this.mode = HiddenMode.ignore, this.flagged = const {}});

  final HiddenMode mode;

  /// The names Windows hides, by the folder they are in. A folder that was not
  /// asked about is missing.
  final Map<String, Set<String>> flagged;

  HiddenItems withMode(HiddenMode mode) =>
      HiddenItems(mode: mode, flagged: flagged);

  HiddenItems withFlags(Map<String, Set<String>> more) =>
      HiddenItems(mode: mode, flagged: {...flagged, ...more});

  /// Whether [name] in [folder] of [remote] is hidden. Never so in a layout that
  /// knows nothing of that.
  bool holds(Remote? remote, String folder, String name) =>
      mode != HiddenMode.ignore &&
      remote != null &&
      _hides(flagged[folder], isWindowsDisk(remote), name, remote);

  static bool _hides(
    Set<String>? flags,
    bool windows,
    String name,
    Remote remote,
  ) {
    if (windows && flags != null) return flags.contains(name);
    if (!windows && name.startsWith('.')) return true;
    if (!windows && remote.isLocal) return false;
    return _systemNames.contains(name.toLowerCase());
  }

  static final _kept = Expando<(Set<String>?, List<RcloneFile>)>();

  /// [files] of [folder] without the ones this layout leaves out. The same list
  /// for the same files, and [files] itself when that is all of them.
  List<RcloneFile> shown(
    Remote? remote,
    String folder,
    List<RcloneFile> files,
  ) {
    if (mode != HiddenMode.leaveOut || remote == null || files.isEmpty) {
      return files;
    }
    final flags = flagged[folder];
    if (_kept[files] case (final by, final rows) when identical(by, flags)) {
      return rows;
    }
    final windows = isWindowsDisk(remote);
    final some = [
      for (final f in files)
        if (!_hides(flags, windows, f.name, remote)) f,
    ];
    final rows = some.length == files.length ? files : some;
    _kept[files] = (flags, rows);
    return rows;
  }

  /// Whether [name] in [folder] is not listed.
  bool leavesOut(Remote? remote, String folder, String name) =>
      mode == HiddenMode.leaveOut && holds(remote, folder, name);

  /// Whether a result of a search that began in [base] is left out: because of
  /// itself, or of a folder on the way to it.
  bool leavesOutHit(Remote? remote, String base, SearchHit hit) {
    if (mode != HiddenMode.leaveOut) return false;
    var folder = hit.parentPath;
    var name = hit.entry.name;
    while (true) {
      if (holds(remote, folder, name)) return true;
      if (folder == base || folder.isEmpty) return false;
      name = leafOf(folder);
      folder = parentOf(folder);
    }
  }
}

/// The flags in [folders] of [remote], by those folders, or null when there is
/// nothing to ask: not a Windows disk, or not from here.
Future<Map<String, Set<String>>>? readHiddenFlags(
  HiddenFlagsReader? reader,
  Remote remote,
  Iterable<String> folders,
) {
  if (reader == null || !isWindowsDisk(remote)) return null;
  final at = {for (final f in folders) ?localAbsolutePath(remote, f): f};
  if (at.isEmpty) return null;
  return reader([...at.keys]).then(
    (found) => {
      for (final MapEntry(:key, :value) in found.entries) ?at[key]: value,
    },
  );
}

/// Why [name] cannot be given: something has it, and when that is not on screen,
/// what: [hidden].
String takenNameText(String name, RcloneFile? hidden) => hidden == null
    ? 'A file or folder named "$name" already exists here.'
    : 'A hidden ${hidden.isDir ? 'folder' : 'file'} named "$name" already '
          'exists here.';

/// Said in a folder of which nothing is shown.
String emptyFolderText(int hidden) => switch (hidden) {
  0 => 'This folder is empty.',
  1 => 'This folder is empty. 1 hidden item is not shown.',
  _ => 'This folder is empty. $hidden hidden items are not shown.',
};
