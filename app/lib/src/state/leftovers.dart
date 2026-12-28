import 'dart:convert';
import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../rclone/models/remote.dart';
import 'disk_links.dart';
import 'engine_controller.dart';
import 'file_ops.dart';
import 'jobs_controller.dart';
import 'name_conflict.dart';
import 'same_place.dart';
import 'set_aside.dart';
import 'task_run_gate.dart';
import 'transfer_service.dart';

/// What was at work when something was set aside.
enum LeftoverKind {
  /// The move of one file.
  file,

  /// The move of a folder, or a task that moves.
  folder,

  /// An archive that was being written over an old one.
  archive,

  /// An archive that was being extracted over a folder.
  extract,
}

/// What a transfer has set aside or not put in place yet. It is written down
/// before that begins and struck out when it is over, so what is still there at
/// the next start was cut off.
class Leftover {
  const Leftover({
    required this.id,
    required this.session,
    required this.at,
    required this.kind,
    required this.fs,
    required this.path,
    this.old,
    this.unpacked,
  });

  final String id;

  /// The run of the app that made it.
  final String session;
  final DateTime at;
  final LeftoverKind kind;
  final String fs;

  /// The file or folder that was to be replaced, or whose files were.
  final String path;

  /// Where the old files are.
  final String? old;

  /// Where the extracted files are that were not put in place yet.
  final String? unpacked;

  /// [path] as people write it.
  String get place => placeOf(fs, path).join('/').replaceFirst(':/', ':');

  Leftover _having({required bool old, required bool unpacked}) => Leftover(
    id: id,
    session: session,
    at: at,
    kind: kind,
    fs: fs,
    path: path,
    old: old ? this.old : null,
    unpacked: unpacked ? this.unpacked : null,
  );

  Map<String, Object?> _toJson() => {
    'session': session,
    'at': at.millisecondsSinceEpoch,
    'kind': kind.name,
    'fs': fs,
    'path': path,
    'old': old,
    'unpacked': unpacked,
  };

  static Leftover? _fromJson(String id, Object? json) {
    if (json case {
      'session': final String session,
      'at': final int at,
      'kind': final String kind,
      'fs': final String fs,
      'path': final String path,
      'old': final String? old,
      'unpacked': final String? unpacked,
    } when LeftoverKind.values.asNameMap().containsKey(kind)) {
      // Nothing but these names is ever moved or deleted.
      final ours = [?old, ?unpacked].every((p) => leftoverLabel(p) != null);
      return ours && (old != null || unpacked != null)
          ? Leftover(
              id: id,
              session: session,
              at: DateTime.fromMillisecondsSinceEpoch(at),
              kind: LeftoverKind.values.byName(kind),
              fs: fs,
              path: path,
              old: old,
              unpacked: unpacked,
            )
          : null;
    }
    return null;
  }
}

/// The list of [Leftover]s, one small file for each in the app's own folder.
///
/// Every run of the app holds a lock for as long as it lives, also a headless
/// one, and the system lets go of it when the run ends in whatever way. Only
/// what belongs to a run that is over is ever handed out.
class LeftoverStore {
  LeftoverStore({
    Future<Directory> Function()? baseDir,
    TaskRunLocks? locks,
    @visibleForTesting int Function()? processId,
  }) : _baseDir = baseDir ?? getApplicationSupportDirectory,
       _locks = locks ?? TaskRunLocks(baseDir: baseDir),
       _processId = processId ?? (() => pid);

  final Future<Directory> Function() _baseDir;
  final TaskRunLocks _locks;

  final int Function() _processId;

  /// Made at first use: a browser has no process number, and asking there
  /// throws. Every way to it returns before that in a browser.
  late final _session =
      'leftovers-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${_processId()}';
  Future<bool>? _mine;

  /// Runs that are over, whose list this one has taken over.
  final _taken = <String>{};

  Future<Directory> _dir() async =>
      Directory('${(await _baseDir()).path}/leftovers');

  static final _id = RegExp(r'^[a-z0-9]+$');

  /// Writes down what is about to be set aside. When that does not work the
  /// transfer goes on: the names still say what the files are.
  Future<void> begin(
    String id, {
    required LeftoverKind kind,
    required String fs,
    required String path,
    String? old,
    String? unpacked,
  }) async {
    // A remote written out with its options can hold a password.
    final root = placeOf(fs).first;
    if (kIsWeb || isTemporaryFs(root)) return;
    if (root.contains(':') && root.contains(RegExp('^:|,'))) return;
    try {
      final dir = await _dir();
      if (!await (_mine ??= _locks.tryAcquire(_session))) return;
      await dir.create(recursive: true);
      final note = Leftover(
        id: id,
        session: _session,
        at: DateTime.now(),
        kind: kind,
        fs: fs,
        path: path,
        old: old,
        unpacked: unpacked,
      );
      // Whole or not at all.
      final file = File('${dir.path}/$id.new');
      await file.writeAsString(jsonEncode(note._toJson()), flush: true);
      await file.rename('${dir.path}/$id.json');
    } catch (_) {
      // See above.
    }
  }

  /// Nothing is set aside any more.
  Future<void> end(String id) async {
    if (kIsWeb) return;
    try {
      await File('${(await _dir()).path}/$id.json').delete();
    } catch (_) {
      // It was not written down.
    }
  }

  /// What runs that are over have left.
  Future<List<Leftover>> cutOff() async {
    if (kIsWeb) return const [];
    final found = <Leftover>[];
    try {
      final dir = await _dir();
      if (!await dir.exists()) return const [];
      await for (final file in dir.list()) {
        final name = file.uri.pathSegments.last;
        if (file is! File || !name.endsWith('.json')) continue;
        final id = name.substring(0, name.length - 5);
        if (!_id.hasMatch(id)) continue;
        try {
          final json = jsonDecode(await file.readAsString());
          final note = Leftover._fromJson(id, json);
          if (note == null || note.session == _session) continue;
          if (!_taken.contains(note.session)) {
            if (!await _locks.tryAcquire(note.session)) continue;
            _taken.add(note.session);
          }
          found.add(note);
        } catch (_) {
          // Another run is at it.
        }
      }
    } catch (_) {
      // Nothing can be written down here either.
    }
    return found..sort((a, b) => a.at.compareTo(b.at));
  }
}

/// Puts back or removes what a run that was cut off has left. Never by itself:
/// only when the user has said which.
class Leftovers {
  Leftovers(this._ref);
  final Ref _ref;

  LeftoverStore get _store => _ref.read(leftoverStoreProvider);

  RcloneClient get _client {
    final client = _ref.read(engineControllerProvider).client;
    if (client == null) throw const LeftoverError('Engine not ready.');
    return client;
  }

  /// What is still there. What cannot be reached now is asked about at another
  /// start.
  Future<List<Leftover>> find() async {
    final found = <Leftover>[];
    for (final note in await _store.cutOff()) {
      try {
        final now = await _look(note);
        if (now == null) {
          await _store.end(note.id);
        } else {
          found.add(now);
        }
      } catch (_) {
        // Not to be reached.
      }
    }
    return found;
  }

  /// What is left of [note], or null when nothing is.
  Future<Leftover?> _look(Leftover note) async {
    final old = await _isThere(note.fs, note.old);
    final unpacked = await _isThere(note.fs, note.unpacked);
    return old || unpacked ? note._having(old: old, unpacked: unpacked) : null;
  }

  Future<bool> _isThere(String fs, String? path) async {
    if (path == null) return false;
    final ops = RcApi(_client).operations;
    if (await ops.stat(fs, path) != null) return true;
    if (await DiskLinks(_client).isAt((fs: fs, path: path))) return true;
    // A disk that is not connected has nothing either. This throws then.
    final (:folder, :name) = splitOff((fs: fs, path: path));
    final inside = await ops.listOrNull(
      folder.fs,
      folder.path,
      opt: Remote.namesOpt,
    );
    if (inside == null) throw const LeftoverError('No answer.');
    return inside.any((f) => f.name == name);
  }

  /// Does [work] while no transfer is at the same place: not one that runs
  /// already, and not one that a task begins meanwhile.
  Future<Leftover?> _alone(Leftover l, Future<Leftover?> Function() work) =>
      _ref.read(transferServiceProvider).whileOthersWait(
        (fs: l.fs, path: l.path),
        () {
          _checkFree(l);
          return work();
        },
      );

  void _checkFree(Leftover l) {
    if (!_ref.exists(jobsControllerProvider)) return;
    final place = placeOf(l.fs, l.path).join('/').toLowerCase();
    for (final job in _ref.read(jobsControllerProvider)) {
      if (!job.isActive) continue;
      final p = job.rcParams ?? const {};
      for (final (fs, path) in [
        (p['dstFs'], p['dstRemote']),
        (p['srcFs'], p['srcRemote']),
        (p['path1'], null),
        (p['path2'], null),
      ]) {
        if (fs is! String) continue;
        final at = placeOf(
          fs,
          path is String ? path : '',
        ).join('/').toLowerCase();
        if (at == place ||
            at.startsWith('$place/') ||
            place.startsWith('$at/')) {
          throw const LeftoverError(
            'A transfer is using this folder. Try again when it is done.',
          );
        }
      }
    }
  }

  /// Puts back the old files that have nothing in their place. Returns what is
  /// left then: old files that a new one has replaced. They are not deleted.
  Future<Leftover?> putBack(Leftover l) => _alone(l, () => _putBack(l));

  Future<Leftover?> _putBack(Leftover l) async {
    final client = _client;
    final remote = Remote(name: '', type: '', fs: l.fs);
    final old = l.old;
    if (old != null) {
      switch (l.kind) {
        case LeftoverKind.file || LeftoverKind.archive:
          final kept = SetAside.at(client, l.fs, l.path, old);
          // What has the place of an archive may be a part of one.
          final left = await kept.putBack(
            discard: l.kind == LeftoverKind.archive,
          );
          if (left != null &&
              await RcApi(client).operations.stat(l.fs, l.path) == null &&
              !await DiskLinks(client).isAt((fs: l.fs, path: l.path))) {
            throw LeftoverError(left);
          }
        case LeftoverKind.folder || LeftoverKind.extract:
          await _ref
              .read(fileOpsProvider)
              .putFolderBack(remote, old, l.path, keepsRest: true);
      }
    }
    if (l.unpacked case final unpacked?) {
      await _ref.read(fileOpsProvider).removeFolder(remote, unpacked);
    }
    return _after(l);
  }

  /// Deletes what is left over. The files in their place stay as they are.
  Future<Leftover?> remove(Leftover l) => _alone(l, () => _remove(l));

  Future<Leftover?> _remove(Leftover l) async {
    final remote = Remote(name: '', type: '', fs: l.fs);
    final ops = _ref.read(fileOpsProvider);
    for (final path in [?l.old, ?l.unpacked]) {
      // Written down by this app, and still: only names that it has given.
      if (leftoverLabel(path) == null) continue;
      if (path == l.old &&
          (l.kind == LeftoverKind.file || l.kind == LeftoverKind.archive)) {
        final links = DiskLinks(_client);
        final at = (fs: l.fs, path: path);
        await (await links.isUnseenAt(at)
            ? links.delete(at)
            : RcApi(_client).operations.deleteFile(l.fs, path));
      } else {
        await ops.removeFolder(remote, path);
      }
    }
    return _after(l);
  }

  Future<Leftover?> _after(Leftover l) async {
    final now = await _look(l);
    if (now == null) await _store.end(l.id);
    return now;
  }
}

class LeftoverError implements Exception {
  const LeftoverError(this.message);
  final String message;
  @override
  String toString() => message;
}

final leftoverStoreProvider = Provider<LeftoverStore>((_) => LeftoverStore());
final leftoversProvider = Provider<Leftovers>(Leftovers.new);
