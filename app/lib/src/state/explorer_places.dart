/// The left side of Windows Explorer, for people who come from there: its Quick
/// access and the folders that OneDrive, Proton Drive and others keep on this
/// computer. Airclone only shows it. It is changed in Explorer.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../native/explorer_places.dart';
import '../rclone/models/remote.dart';
import 'host_platform.dart';
import 'local_locations.dart';

typedef ExplorerPlacesReader =
    Future<(List<ExplorerFolder>, Map<String, String>)> Function();

/// Null where there is no Windows Explorer, and in a test, which must not show
/// the folders of the computer it runs on.
final explorerPlacesReaderProvider = Provider<ExplorerPlacesReader?>(
  (_) =>
      !kIsWeb &&
          HostPlatform.isWindows &&
          !HostPlatform.environment.containsKey('FLUTTER_TEST')
      ? () async => (
          await compute(windowsExplorerFolders, null),
          await compute(windowsKnownFolders, null),
        )
      : null,
);

/// What Explorer has there, from the top down. Empty until it has answered.
final explorerPlacesProvider =
    NotifierProvider<ExplorerPlaces, List<LocalLocation>>(ExplorerPlaces.new);

class ExplorerPlaces extends Notifier<List<LocalLocation>> {
  /// Coming back to the window asks again, but not more often than this.
  static const rest = Duration(seconds: 5);

  /// A program that is in Explorer can keep the shell waiting.
  static const patience = Duration(seconds: 20);

  bool _asking = false;
  bool _over = false;
  DateTime? _asked;

  @override
  List<LocalLocation> build() {
    if (ref.watch(explorerPlacesReaderProvider) == null) return const [];
    _over = false;
    final life = AppLifecycleListener(onResume: refresh);
    ref.onDispose(() {
      _over = true;
      life.dispose();
    });
    Future.microtask(refresh);
    return const [];
  }

  Future<void> refresh() async {
    final read = _over ? null : ref.read(explorerPlacesReaderProvider);
    final last = _asked;
    if (read == null ||
        _asking ||
        last != null && DateTime.now().difference(last) < rest) {
      return;
    }
    _asking = true;
    try {
      final answer = read();
      // It cannot be stopped, so nobody asks again before it is over.
      unawaited(
        answer
            .then<void>((_) {}, onError: (_) {})
            .whenComplete(() => _asking = false),
      );
      final (folders, known) = await answer.timeout(patience);
      if (_over) return;
      final next = explorerLocations(folders, known);
      if (!listEquals(
        [for (final l in next) (l.remote, l.kind)],
        [for (final l in state) (l.remote, l.kind)],
      )) {
        state = next;
      }
    } catch (_) {
      // What was known stays.
    } finally {
      _asked = DateTime.now();
    }
  }
}

/// [folders] as places. [known] says where the user's own folders are, by the
/// names of [LocalKind].
@visibleForTesting
List<LocalLocation> explorerLocations(
  List<ExplorerFolder> folders,
  Map<String, String> known,
) {
  String key(String path) => fsRoot(path).toLowerCase();
  final kinds = {
    for (final MapEntry(key: name, value: path) in known.entries)
      key(path): LocalKind.values.asNameMap()[name],
  };
  final seen = <String>{};
  return [
    for (final f in folders)
      // Only what has a letter or a server, and each of them once.
      if (RegExp(r'^([A-Za-z]:|\\\\)').hasMatch(f.path) &&
          seen.add('${f.program != null} ${key(f.path)}'))
        LocalLocation(
          remote: Remote(
            name: f.name,
            type: 'local',
            fs: fsRoot(f.path),
            isLocal: true,
            service: _serviceOf(f.program),
          ),
          kind: kinds[key(f.path)] ?? LocalKind.folder,
        ),
  ];
}

/// The logo for a folder that [program] keeps, by how its name begins:
/// `OneDrive - Personal`.
String? _serviceOf(String? program) {
  if (program == null) return null;
  final name = program.toLowerCase();
  for (final MapEntry(key: start, value: service) in const {
    'box': 'box',
    'dropbox': 'dropbox',
    'google drive': 'googledrive',
    'internxt': 'internxt',
    'jottacloud': 'jottacloud',
    'koofr': 'koofr',
    'mega': 'mega',
    'nextcloud': 'nextcloud',
    'onedrive': 'onedrive',
    'owncloud': 'owncloud',
    'pcloud': 'pcloud',
    'proton drive': 'protondrive',
    'seafile': 'seafile',
    'seadrive': 'seafile',
    'sugarsync': 'sugarsync',
    'yandex.disk': 'yandexdisk',
    'yandex disk': 'yandexdisk',
  }.entries) {
    if (name == start ||
        name.startsWith(start) &&
            !RegExp('[a-z0-9]').hasMatch(name[start.length])) {
      return service;
    }
  }
  return null;
}
