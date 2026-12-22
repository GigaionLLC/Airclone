import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/name_order.dart';

/// The folders inside a folder, for the menus of the address bar. Remotes are
/// only asked when such a menu is opened, and not when the answer is known: from
/// the pane, or from the last [_keep] that this class saw.
class ExplorerFolders {
  ExplorerFolders(this._ref, {this.now = DateTime.now});
  final Ref _ref;
  final DateTime Function() now;

  static const _keep = Duration(minutes: 2);
  static const _most = 100;

  final _seen = <(String, String), (DateTime, List<String>)>{};

  /// Keep what [pane] is listing, because it is about to show something else.
  void remember(BrowserState pane) {
    final remote = pane.remote;
    if (remote == null || pane.loading || pane.knownNames == null) return;
    _put(remote, pane.path, _foldersOf(pane.entries));
  }

  /// The folders in [path] without asking anyone, or null.
  List<String>? known(BrowserState pane, Remote remote, String path) {
    if (pane.remote == remote && pane.knownNamesIn(path) != null) {
      return _foldersOf(pane.childrenOf(path)!);
    }
    final hit = _seen[(remote.fs, path)];
    if (hit == null || now().difference(hit.$1) > _keep) return null;
    return hit.$2;
  }

  Future<List<String>> list(Remote remote, String path) async {
    final client = _ref.read(engineControllerProvider).client;
    if (client == null) throw StateError('Engine not ready');
    final names = _foldersOf(
      await RcApi(
        client,
      ).operations.list(remote.listFs, path, opt: Remote.listOpt),
    );
    _put(remote, path, names);
    return names;
  }

  void _put(Remote remote, String path, List<String> names) {
    final key = (remote.fs, path);
    _seen
      ..remove(key)
      ..[key] = (now(), names);
    if (_seen.length > _most) _seen.remove(_seen.keys.first);
  }

  static List<String> _foldersOf(Iterable<RcloneFile> entries) => sortedByName([
    for (final e in entries)
      if (e.isDir) e.name,
  ], (n) => n);
}

/// Forgets everything when the engine changes.
final explorerFoldersProvider = Provider<ExplorerFolders>((ref) {
  ref.watch(engineControllerProvider.select((e) => e.client));
  return ExplorerFolders(ref);
});
