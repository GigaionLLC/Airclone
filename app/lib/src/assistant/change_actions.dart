/// The commands that make, rename, copy and move things. All of it is done by
/// what the app itself does it with.
library;

import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';

import '../rclone/models/job.dart';
import '../rclone/models/remote.dart';
import '../state/disk_links.dart';
import '../state/display_name.dart';
import '../state/engine_controller.dart';
import '../state/file_ops.dart';
import '../state/file_undo.dart';
import '../state/hidden_files.dart' show isWindowsDisk;
import '../state/name_conflict.dart';
import '../state/name_rules.dart';
import '../state/paste_flow.dart';
import '../state/replacement_check.dart';
import '../state/transfer_service.dart';
import 'approval.dart';
import 'errors.dart';
import 'gate.dart';
import 'look_actions.dart';
import 'place_path.dart';
import 'protected_paths.dart';
import 'settings.dart';
import 'window_actions.dart';

/// Throws when an assistant would change Airclone's own files or a folder that
/// holds one. A terminal caller is not limited here.
Future<void> refuseOwnChange(AllowedCall call, String fs, String path) async {
  final own = call.own;
  if (own == null) return;
  if (await own.isProtected(fs, path) ||
      await own.containsProtected(fs, path)) {
    throw const AssistantError(AssistantCode.badRequest, kOwnFilesMessage);
  }
}

/// What a look has found: how to do it, and what the user has to allow before.
@immutable
class Found {
  const Found(this.act, {this.question});
  final Future<Answer> Function() act;
  final Question? question;
}

/// What [still] says, or no when the gate does.
Future<bool> orNot(Future<bool> Function() still) async {
  try {
    return await still();
  } on MayNotStart {
    rethrow;
  } on Exception {
    return false;
  }
}

/// One thing, and where it is.
typedef _Item = ({ResolvedPath at, RcloneFile file, List<List<String>> ways});

/// A name in a folder that may be there or not.
typedef _Goal = ({
  ResolvedPath folder,
  String name,
  String rel,
  Destination there,
});

class ChangeActions {
  ChangeActions({
    required this.read,
    required this.window,
    required this.started,
    required this.ended,
  });

  final Reader read;
  final AppWindow window;

  /// Gets every transfer that is started here, and that has ended.
  final void Function(Caller caller, int job) started;
  final void Function(AllowedCall call, Job job) ended;

  FileOps get _ops => read(fileOpsProvider);

  // ---- What is there ----------------------------------------------------------

  static AssistantError _wrong(String text) =>
      AssistantError(AssistantCode.badRequest, text);

  /// Every way in which it is known where [at] is, with [name] in it.
  static List<List<String>> _waysTo(ResolvedPath at, [String? name]) => [
    for (final way in [
      placeOf(at.place.remote.fs, at.path),
      if (at.onDisk case final disk?) placeOf(disk),
    ])
      [...way, ?name],
  ];

  Future<_Item> _item(AllowedCall call, String place, String path) async {
    final raw = call.args[path]! as String;
    if (raw.isEmpty) {
      throw _wrong('Name a file or folder in the place, not the place itself.');
    }
    final at = await call.resolve(call.at(place).$1, raw);
    final file = await RcApi(call.client).operations.stat(at.fs, at.path);
    if (file == null) throw const AssistantError(AssistantCode.notFound);
    return (at: at, file: file, ways: _waysTo(at));
  }

  /// The name that [raw] ends with, in the folder before it, which has to be
  /// there.
  Future<_Goal> _goal(AllowedCall call, String place, String raw) async {
    final slash = raw.lastIndexOf('/');
    final (parent, name) = slash < 0
        ? ('', raw)
        : (raw.substring(0, slash), raw.substring(slash + 1));
    final where = call.at(place).$1;
    if (name.isEmpty) {
      throw _wrong('The target has to end with the name that it gets there.');
    }
    final wrong = name.contains('\x00')
        ? 'A name cannot contain that sign.'
        : newNameProblem(name, windowsDisk: isWindowsDisk(where.remote));
    if (wrong != null) throw _wrong(wrong);
    if (!isPlainPath(name)) {
      throw const AssistantError(AssistantCode.pathOutside);
    }

    final folder = await call.resolve(where, parent);
    // Where there can be links, a slash in the name could lead into one.
    if (folder.mayHaveLinks && name.contains('／')) {
      throw _wrong('A name cannot contain "／" here.');
    }
    if (folder.path.isNotEmpty) {
      final found = await RcApi(
        call.client,
      ).operations.stat(folder.fs, folder.path);
      if (found == null || !found.isDir) {
        throw const AssistantError(
          AssistantCode.notFound,
          'The folder that it is to go into is not there.',
        );
      }
    }
    final there = await Destination.read(read, where.remote, folder.path);
    // What cannot be seen is not written over.
    if (there == null) throw const AssistantError(AssistantCode.engine);
    return (folder: folder, name: name, rel: raw, there: there);
  }

  /// Also what no listing shows, such as a link that leads nowhere.
  Future<bool> _isTaken(_Goal to) async =>
      await to.there.has(to.name) ||
      await _ops.isThere(to.folder.place.remote, to.folder.path, to.name);

  static AssistantError _exists(String name, String why) => AssistantError(
    AssistantCode.exists,
    'There is something with the name "${displayName(name)}" already, and '
    'nothing was changed. $why',
  );

  /// What is at [to] now, for a file that is to take its place. Throws when it
  /// may not.
  Future<ReplacementCheck> _toReplace(
    AllowedCall call,
    String place,
    _Goal to, {
    required bool byFolder,
  }) async {
    final (:folder, :name, :rel, :there) = to;
    final (where, allow) = call.at(place);
    if (!allow.contains(Permission.delete)) {
      throw _exists(
        name,
        'This assistant is not allowed to replace files here. Use another '
        'name, or change this in Airclone Settings → Assistant access.',
      );
    }
    final byCase = await there.ignoresCase();
    String key(String n) => canonicalName(byCase ? n.toLowerCase() : n);
    bool among(Set<String> names) => names.any((n) => key(n) == key(name));
    // What is in a folder that would be merged with another one cannot be said
    // in a question.
    if (byFolder || among(there.folders) || !among(there.files)) {
      throw _exists(
        name,
        'Only a file can be replaced, and only by a file. Use another name.',
      );
    }
    final path = join(folder.path, name);
    if (there.differentSpelling(name, byCase: byCase) ||
        await DiskLinks(call.client).isAt((fs: where.remote.fs, path: path))) {
      throw _exists(name, 'It cannot be replaced from here. Use another name.');
    }
    // Throws for a link that leads out of the place.
    await call.resolve(where, rel);
    final check = await there.snapshot(name);
    if (check.seen == null) throw const AssistantError(AssistantCode.engine);
    return check;
  }

  /// Throws once the engine that everything was looked up with is gone.
  void _sameEngine(AllowedCall call) {
    if (!identical(read(engineControllerProvider).client, call.client)) {
      throw const AssistantError(AssistantCode.engineDown);
    }
  }

  static Answer _planned(
    Map<String, Object?> plan, {
    bool dryRunOnly = false,
  }) => Answer(
    {
      'planned': plan,
      if (dryRunOnly) 'dryRun': true,
      if (dryRunOnly) 'note': kDryRunOnlyNote,
    },
    count: 1,
    note: dryRunOnly ? kDryRunOnlyNote : 'Only tried out. Nothing was changed.',
    dryRun: true,
  );

  // ---- What is done -----------------------------------------------------------

  Future<Found> newFolder(AllowedCall call) async {
    final parent = call.args['parent']! as String;
    final name = call.args['name']! as String;
    if (name.contains('/')) throw _wrong('A name cannot contain "/".');
    final to = await _goal(call, 'place', join(parent, name));
    await refuseOwnChange(
      call,
      to.folder.place.remote.fs,
      join(to.folder.path, name),
    );
    if (await _isTaken(to)) throw _exists(name, 'Use another name.');
    if (call.dryRun) {
      return Found(
        () async => _planned({
          'path': to.rel,
          'isDir': true,
        }, dryRunOnly: call.dryRunOnly),
      );
    }
    return Found(() async {
      _sameEngine(call);
      final remote = to.folder.place.remote;
      await _ops.newFolder(remote, to.folder.path, name);
      window.changed(remote);
      return Answer({'path': to.rel, 'created': true}, count: 1);
    });
  }

  Future<Found> rename(AllowedCall call) async {
    final what = await _item(call, 'place', 'path');
    await refuseOwnChange(call, what.at.place.remote.fs, what.at.path);
    final rel = what.at.rel;
    final slash = rel.lastIndexOf('/');
    final old = rel.substring(slash + 1);
    final name = call.args['newName']! as String;
    if (name.contains('/')) throw _wrong('A name cannot contain "/".');
    if (name == old) throw _wrong('It has this name already.');
    final to = await _goal(
      call,
      'place',
      '${rel.substring(0, slash + 1)}$name',
    );
    await refuseOwnChange(
      call,
      to.folder.place.remote.fs,
      join(to.folder.path, name),
    );
    // Its own name in other letters is free.
    final ownName =
        name.toLowerCase() == old.toLowerCase() && await to.there.ignoresCase();
    if (!ownName && await _isTaken(to)) {
      return _send(call, what, 'place', to, move: true, waits: true);
    }
    if (call.dryRun) {
      return Found(
        () async => _planned({
          'path': rel,
          'newPath': to.rel,
          ..._about(what.file),
        }, dryRunOnly: call.dryRunOnly),
      );
    }
    return Found(() async {
      _sameEngine(call);
      final remote = what.at.place.remote;
      try {
        await _ops.rename(
          remote,
          what.at.path,
          name,
          isDir: what.file.isDir,
          recordUndo: true,
        );
      } on RcloneException {
        if (!ownName &&
            await _ops.isThere(remote, to.folder.path, name) &&
            await _ops.isThere(remote, to.folder.path, old)) {
          throw _exists(name, 'It came while this was being done.');
        }
        rethrow;
      } finally {
        window.changed(remote);
      }
      return const Answer({'ok': true}, count: 1);
    });
  }

  Future<Found> send(AllowedCall call) async {
    final what = await _item(call, 'srcPlace', 'srcPath');
    final to = await _goal(call, 'dstPlace', call.args['dstPath']! as String);
    return _send(call, what, 'dstPlace', to, move: call.command == 'move');
  }

  static Map<String, Object?> _about(RcloneFile file) => {
    'isDir': file.isDir,
    if (!file.isDir && file.size >= 0) 'bytes': file.size,
  };

  Future<Found> _send(
    AllowedCall call,
    _Item what,
    String place,
    _Goal to, {
    required bool move,
    bool waits = false,
  }) async {
    final (:folder, :name, :rel, :there) = to;
    final (at: src, :file, :ways) = what;
    await refuseOwnChange(call, src.place.remote.fs, src.path);
    await refuseOwnChange(
      call,
      folder.place.remote.fs,
      join(folder.path, name),
    );
    for (final goal in _waysTo(folder, name)) {
      for (final self in ways) {
        if (await isWithin(goal, self, there.ignoresCase)) {
          throw _wrong(
            goal.length > self.length
                ? 'A folder cannot be put inside itself.'
                : move
                ? 'The source and the target are the same. To change only how '
                      'the name is written, rename it.'
                : 'The source and the target are the same.',
          );
        }
      }
    }
    if (file.isDir && move && src.followsLinks && src.mayHaveLinks) {
      // It would empty what the links in it lead to.
      throw const AssistantError(AssistantCode.linkOutside);
    }

    final check = await _isTaken(to)
        ? await _toReplace(call, place, to, byFolder: file.isDir)
        : null;
    final shared = !waits && await call.othersSee(folder, name);
    final where = folder.place;
    final verb = move ? 'Move' : 'Copy';
    final question = check == null && !shared
        ? null
        : Question(
            caller: call.caller,
            title: check != null
                ? 'Replace the file “$name”?'
                : '$verb “$name” to where others can see it?',
            place: where.label,
            paths: [rel],
            from: '${src.place.label}: ${src.rel}',
            warning: [
              if (check != null)
                'The file that is there now is replaced by the other one. '
                    'Airclone cannot bring it back.',
              if (shared) 'You have marked this place as one others can see.',
            ].join(' '),
            stamps: [
              call.command,
              [file.isDir, file.size, file.id],
              file.isDir ? null : file.modTime?.toIso8601String(),
              check?.seen,
            ],
          );
    if (call.dryRun) {
      return Found(
        () async => _planned({
          'path': src.rel,
          'newPath': rel,
          ..._about(file),
          'replaces': check != null,
          'asks': question != null,
        }, dryRunOnly: call.dryRunOnly),
      );
    }

    /// It can wait for hours. Then all of this has to be as it was.
    Future<bool> still() async {
      try {
        final now = await call.again();
        final source = await now.resolve(src.place, src.rel);
        final target = await now.resolve(folder.place, folder.rel);
        return source.onDisk == src.onDisk &&
            target.onDisk == folder.onDisk &&
            (shared || waits || !await now.othersSee(target, name));
      } on AssistantError catch (e) {
        if (e.code == AssistantCode.dryRunOnly) {
          throw const MayNotStart(kDryRunOnlyStopped);
        }
        rethrow;
      }
    }

    return Found(question: question, () async {
      _sameEngine(call);
      final from = !move && file.isDir ? _withoutLinks(src) : null;
      final history = read(undoHistoryProvider.notifier);
      final generation = history.generation;
      final over = Completer<Job>();
      final job = await read(transferServiceProvider).transfer(
        srcRemote: from?.$1 ?? src.place.remote,
        srcPath: from?.$2 ?? src.path,
        dstRemote: where.remote,
        dstPath: join(folder.path, name),
        type: move ? JobType.move : JobType.copy,
        replaces: check != null,
        approval: check,
        mayStart: () => orNot(still),
        onArrival: !move || check != null
            ? null
            : (item) {
                if (item == null) return;
                history.remember(
                  UndoAction(rename: false, items: [item]),
                  generation,
                );
              },
        finished: over.complete,
      );
      started(call.caller, job);
      final number = job + 1;
      if (!waits) {
        unawaited(over.future.then((job) => ended(call, job)));
        return Answer(
          {'jobId': number, 'status': JobStatus.queued.name},
          count: 1,
          note: 'job $number',
        );
      }
      if ((await over.future).status != JobStatus.success) {
        throw const AssistantError(AssistantCode.engine);
      }
      return Answer({'jobId': number, 'ok': true}, count: 1);
    });
  }

  /// The folder [at] for a copy that leaves out every link in it, whatever the
  /// engine was told: they can lead out of the place. Null where there are none.
  static (Remote, String)? _withoutLinks(ResolvedPath at) {
    if (!at.mayHaveLinks) return null;
    final remote = at.place.remote;
    final disk = at.onDisk;
    if (disk == null) {
      return (
        Remote(name: remote.name, type: remote.type, fs: at.noLinksFs),
        at.path,
      );
    }
    // The path as it was given, where no link is on the way.
    final path = disk.endsWith('/${at.path}')
        ? at.path
        : disk.substring(disk.lastIndexOf('/') + 1);
    final top = disk.substring(0, disk.length - path.length);
    return (
      Remote(
        name: remote.name,
        type: 'local',
        fs: ':local,copy_links=false:$top',
      ),
      path,
    );
  }
}
