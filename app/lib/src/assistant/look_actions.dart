/// The commands that only look at names, sizes and dates.
library;

import 'dart:async';
import 'dart:convert';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';

import '../state/bucket_folders.dart' show kFolderKeeper;
import '../state/entry_details.dart';
import '../state/folder_lister.dart';
import '../state/pane_search.dart';
import '../state/search_service.dart';
import 'errors.dart';
import 'gate.dart';

/// Ends a call before it is done: the caller gave it up, or it took too long.
class CallStop {
  final _ended = Completer<void>();
  AssistantCode? why;

  bool get stopped => why != null;
  Future<void> get whenStopped => _ended.future;

  /// Whether it waits for the user now. That time does not count.
  final asking = ValueNotifier(false);

  /// Whether it has begun to change something. From then on it is not cut off,
  /// and what is said of it is what came of it.
  final acting = ValueNotifier(false);

  void stop(AssistantCode code) {
    if (stopped) return;
    why = code;
    _ended.complete();
  }
}

class Answer {
  const Answer(
    this.data, {
    this.truncated = false,
    this.cursor,
    this.count,
    this.note,
    this.partly = false,
  });

  final Map<String, Object?> data;

  /// There is more than this.
  final bool truncated;

  /// Where to go on, when that is possible.
  final String? cursor;

  /// How many there are in it, for the list of what was done.
  final int? count;

  /// What else that list says about it.
  final String? note;

  /// Some of it did not work.
  final bool partly;
}

typedef Progress = void Function(int done, int? total, String message);
typedef Action =
    Future<Answer> Function(AllowedCall call, CallStop stop, Progress progress);

/// The most that one answer holds, as JSON.
const kMaxAnswerChars = 50000;

const lookActions = <String, Action>{
  'places': _places,
  'list': _list,
  'search': _search,
  'details': _details,
  'folder_size': _folderSize,
};

/// As many of [rows] as fit into an answer. Whole ones only.
List<Map<String, Object?>> fittingRows(Iterable<Map<String, Object?>> rows) {
  // The rest is for what is around them.
  var left = kMaxAnswerChars - 500;
  final out = <Map<String, Object?>>[];
  for (final row in rows) {
    left -= jsonEncode(row).length + 1;
    if (left < 0) break;
    out.add(row);
  }
  return out;
}

Map<String, Object?> _row(RcloneFile f) => {
  'name': f.name,
  'isDir': f.isDir,
  'size': f.isDir ? 0 : f.size,
  'modTime': f.modTime?.toUtc().toIso8601String(),
  'mime': f.isDir ? '' : f.mimeType,
};

Future<Answer> _places(AllowedCall call, CallStop _, Progress _) async {
  final rows = fittingRows([
    for (final (place, allow) in call.places)
      {
        'id': place.id,
        'name': place.label,
        'kind': !place.remote.isLocal
            ? 'cloud'
            : RegExp(r'^([A-Za-z]:)?/$').hasMatch(place.remote.fs)
            ? 'disk'
            : 'folder',
        'type': place.remote.type,
        // Of a folder of this computer only the name is told, not where it is.
        'roots': [
          if (!place.remote.isLocal && place.root.isNotEmpty) place.root,
        ],
        'permissions': [for (final p in allow) p.name],
      },
  ]);
  return Answer(
    {'places': rows},
    truncated: rows.length < call.places.length,
    count: rows.length,
  );
}

Future<Answer> _list(AllowedCall call, CallStop _, Progress _) async {
  final at = call.target!;
  final all = await listFolder(call.client, at.fs, at.path);
  // How big a file is that a link leads to, and from when, is not told: it can
  // be anywhere on this computer or the server.
  final own = !at.mayHaveLinks
      ? null
      : {
          for (final f in await listNames(call.client, at.noLinksFs, at.path))
            f.name,
        };
  all.sort((a, b) => a.name.compareTo(b.name));
  final from = int.parse(call.args['cursor'] as String? ?? '0');
  final limit = call.args['limit'] as int? ?? 500;
  final rows = fittingRows([
    for (final f in all.skip(from).take(limit))
      _row(
        own == null || own.contains(f.name)
            ? f
            : RcloneFile(name: f.name, path: f.path, isDir: f.isDir),
      ),
  ]);
  final next = from + rows.length;
  return Answer(
    {'place': at.place.id, 'path': at.rel, 'entries': rows},
    truncated: next < all.length,
    cursor: next < all.length ? '$next' : null,
    count: rows.length,
  );
}

Future<Answer> _search(AllowedCall call, CallStop stop, Progress _) async {
  final at = call.target!;
  final job = SearchJob();
  unawaited(stop.whenStopped.then((_) => job.cancel()));
  final found = await searchBelow(
    call.client,
    at.noLinksFs,
    at.path,
    call.args['query'] as String,
    job: job,
  );
  if (found == null) throw AssistantError(stop.why ?? AssistantCode.cancelled);
  final from = int.parse(call.args['cursor'] as String? ?? '0');
  final limit = call.args['limit'] as int? ?? 100;
  final rows = fittingRows([
    for (final h in found.hits.skip(from).take(limit))
      {
        'name': h.entry.name,
        'path': pathBelow(at.place.root, h.absPath),
        'isDir': h.entry.isDir,
      },
  ]);
  final next = from + rows.length;
  final more = next < found.hits.length;
  return Answer(
    {'hits': rows, 'scanned': found.scanned},
    truncated: found.truncated || more,
    cursor: more ? '$next' : null,
    count: rows.length,
  );
}

Future<Answer> _details(AllowedCall call, CallStop _, Progress _) async {
  final at = call.target!;
  final found = await detailsOf(
    call.client,
    at.fs,
    at.path,
    withQuota: at.rel.isEmpty,
  );
  if (found == null) throw const AssistantError(AssistantCode.notFound);
  final quota = found.quota;
  return Answer({
    ..._row(found.entry),
    // The folder that the place is can have a name that says where it is.
    'name': at.rel.isEmpty ? at.place.label : found.entry.name,
    'path': at.rel,
    'features': found.features,
    'quota': quota == null
        ? null
        : {'total': quota.total, 'used': quota.used, 'free': quota.free},
  }, count: 1);
}

/// What is in a folder; [complete] when that is all of it.
typedef FolderCount = ({int files, int bytes, int sizeless, bool complete});

/// Counts what is in [path] on [fs], for [most] or until there are more than
/// [mostFiles].
///
/// Folder by folder. The engine can do it in one call, but only for an `fs`, and
/// the path was typed by somebody. It also gives no part of an answer when the
/// time is up.
Future<FolderCount> countFiles(
  RcloneClient client,
  String fs,
  String path, {
  required CallStop stop,
  required Duration most,
  int? mostFiles,
  void Function(int files)? progress,
}) async {
  final time = Stopwatch()..start();
  var (files, bytes, sizeless) = (0, 0, 0);
  var unread = false;
  final todo = [path];
  Future<void> look(String folder) async {
    final List<RcloneFile> inside;
    try {
      inside = await listNames(client, fs, folder);
    } on RcloneException {
      if (folder == path) rethrow;
      unread = true; // Gone meanwhile, or not for this account.
      return;
    }
    for (final f in inside) {
      if (f.isDir) {
        todo.add(f.path);
      } else if (f.name != kFolderKeeper) {
        files++;
        f.size < 0 ? sizeless++ : bytes += f.size;
      }
    }
  }

  while (todo.isNotEmpty &&
      time.elapsed < most &&
      (mostFiles == null || files <= mostFiles)) {
    if (stop.stopped) throw AssistantError(stop.why!);
    // The last ones first: that keeps the list short.
    final next = todo.length > 4 ? todo.length - 4 : 0;
    final now = todo.sublist(next);
    todo.length = next;
    await Future.wait(now.map(look));
    progress?.call(files);
  }
  return (
    files: files,
    bytes: bytes,
    sizeless: sizeless,
    complete: todo.isEmpty && !unread,
  );
}

Future<Answer> _folderSize(
  AllowedCall call,
  CallStop stop,
  Progress progress,
) async {
  final at = call.target!;
  final all = await countFiles(
    call.client,
    at.noLinksFs,
    at.path,
    stop: stop,
    most: Duration(seconds: call.args['timeout'] as int? ?? 300),
    progress: (files) => progress(files, null, 'Counting files'),
  );
  return Answer({
    'files': all.files,
    'bytes': all.bytes,
    'sizeless': all.sizeless,
    'complete': all.complete,
  }, count: all.files);
}
