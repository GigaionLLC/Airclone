import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/closed_folder.dart';
import '../../state/engine_controller.dart';
import '../../state/hidden_files.dart';
import '../../state/name_order.dart';
import '../../state/windows_disks.dart';

/// The folders inside a folder, for the menus of the address bar. Remotes are
/// only asked when such a menu is opened, and not when the answer is known: from
/// the pane, or from the last [_keep] that this class saw. Without the hidden
/// ones where the layout leaves those out.
class KnownFolders {
  KnownFolders(this._ref, {this.now = DateTime.now});
  final Ref _ref;
  final DateTime Function() now;

  static const _keep = Duration(minutes: 2);
  static const _most = 100;

  final _seen =
      <(String, String), (DateTime, List<String>, Set<String>? flags)>{};

  /// Keep what [pane] is listing, because it is about to show something else.
  void remember(BrowserState pane) {
    final remote = pane.remote;
    if (remote == null || pane.loading || pane.knownNames == null) return;
    _put(
      remote,
      pane.path,
      _foldersOf(pane.entries),
      pane.hidden.flagged[pane.path],
    );
  }

  /// The folders in [path] without asking anyone, or null.
  List<String>? known(BrowserState pane, Remote remote, String path) {
    if (pane.remote == remote && pane.knownNamesIn(path) != null) {
      return _foldersOf(pane.shownIn(path, pane.childrenOf(path)!));
    }
    final hit = _seen[(remote.fs, path)];
    if (hit == null || now().difference(hit.$1) > _keep) return null;
    // Seen by a layout that did not ask Windows what is hidden.
    if (hit.$3 == null && _asks(remote)) return null;
    return _shown(remote, path, hit.$2, hit.$3);
  }

  /// Those at the top level of the remote [pane] is in, or null.
  List<String>? atTop(BrowserState pane) =>
      pane.remote == null ? null : known(pane, pane.remote!, '');

  Future<List<String>> list(Remote remote, String path) async {
    final client = _ref.read(engineControllerProvider).client;
    if (client == null) throw StateError('Engine not ready');
    final asked = _asks(remote)
        ? readHiddenFlags(_ref.read(hiddenFlagsProvider), remote, [path])
        : null;
    final names = _foldersOf(
      await _ref
          .read(closedFolderCheckProvider)
          .listing(
            remote,
            path,
            RcApi(
              client,
            ).operations.list(remote.listFs, path, opt: Remote.listOpt),
          ),
    );
    final flags = asked == null ? null : (await asked)[path];
    _put(remote, path, names, flags);
    return _shown(remote, path, names, flags);
  }

  /// Whether Windows has to say what is hidden on [remote].
  bool _asks(Remote remote) =>
      _ref.read(hiddenModeProvider) == HiddenMode.leaveOut &&
      _ref.read(hiddenFlagsProvider) != null &&
      isWindowsDisk(remote);

  List<String> _shown(
    Remote remote,
    String path,
    List<String> names,
    Set<String>? flags,
  ) {
    if (_ref.read(hiddenModeProvider) != HiddenMode.leaveOut) return names;
    final hidden = HiddenItems(
      mode: HiddenMode.leaveOut,
      flagged: {path: ?flags},
    );
    return [
      for (final n in names)
        if (!hidden.holds(remote, path, n)) n,
    ];
  }

  void _put(
    Remote remote,
    String path,
    List<String> names,
    Set<String>? flags,
  ) {
    final key = (remote.fs, path);
    _seen
      ..remove(key)
      ..[key] = (now(), names, flags);
    if (_seen.length > _most) _seen.remove(_seen.keys.first);
  }

  static List<String> _foldersOf(Iterable<RcloneFile> entries) => sortedByName([
    for (final e in entries)
      if (e.isDir) e.name,
  ], (n) => n);
}

/// Forgets everything when the engine changes, and when a disk comes or goes:
/// another one can get its letter.
final knownFoldersProvider = Provider<KnownFolders>((ref) {
  ref.watch(windowsDisksProvider);
  ref.watch(engineControllerProvider.select((e) => e.client));
  return KnownFolders(ref);
});
