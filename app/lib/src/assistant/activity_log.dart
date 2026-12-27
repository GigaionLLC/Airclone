/// "What the assistant did".
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../state/diagnostics.dart';
import 'owner_file.dart';
import 'redact.dart';

/// Stored by [name].
enum Outcome { done, refused, failed, cancelled }

@immutable
class ActivityEntry {
  const ActivityEntry({
    required this.time,
    required this.client,
    required this.action,
    this.place = '',
    this.path = '',
    this.toPlace = '',
    this.toPath = '',
    this.others = const [],
    this.note = '',
    this.allowed = false,
    required this.outcome,
    this.error,
    this.looking = false,
    this.dryRun = false,
    this.count,
    this.ms = 0,
    this.repeats = 1,
  });

  /// The last time, when it was done several times.
  final DateTime time;

  /// The name the program gives itself. Anybody can say any name.
  final String client;
  final String action;

  /// The label of the place; empty when it is not one that is shared.
  final String place;
  final String path;

  /// Where it went, or the new name.
  final String toPlace;
  final String toPath;

  /// The paths after [path], when it was done to several.
  final List<String> others;

  /// What was searched for, or which permissions were changed.
  final String note;

  /// The user was asked, and allowed it. When not, nobody was asked, unless
  /// [error] says how the question ended.
  final bool allowed;
  final Outcome outcome;
  final String? error;

  /// It only looked at names, and was allowed to.
  final bool looking;

  /// Nothing was changed: the place is set to dry run only.
  final bool dryRun;
  final int? count;
  final int ms;
  final int repeats;

  /// Two that are equal in this are one row.
  String get _key => jsonEncode([
    ...[client, action, place, path, toPlace, toPath, others, note],
    ...[allowed, outcome.name, error, looking, dryRun],
  ]);

  Map<String, Object?> toJson() => {
    'time': time.toUtc().toIso8601String(),
    'client': client,
    'action': action,
    'place': place,
    'path': path,
    if (toPlace.isNotEmpty) 'toPlace': toPlace,
    if (toPath.isNotEmpty) 'toPath': toPath,
    if (others.isNotEmpty) 'others': others,
    'note': note,
    if (allowed) 'allowed': true,
    'outcome': outcome.name,
    'error': ?error,
    'looking': looking,
    if (dryRun) 'dryRun': true,
    'count': ?count,
    'ms': ms,
    'repeats': repeats,
  };

  static ActivityEntry fromJson(Map<String, dynamic> j) => ActivityEntry(
    time: DateTime.parse(j['time'] as String),
    client: j['client'] as String,
    action: j['action'] as String,
    place: j['place'] as String,
    path: j['path'] as String,
    toPlace: j['toPlace'] as String? ?? '',
    toPath: j['toPath'] as String? ?? '',
    others: [...j['others'] as List? ?? const []],
    note: j['note'] as String,
    allowed: j['allowed'] as bool? ?? false,
    outcome: Outcome.values.byName(j['outcome'] as String),
    error: j['error'] as String?,
    looking: j['looking'] as bool,
    dryRun: j['dryRun'] as bool? ?? false,
    count: j['count'] as int?,
    ms: j['ms'] as int,
    repeats: j['repeats'] as int,
  );

  ActivityEntry _with({
    String? client,
    String? path,
    String? toPath,
    List<String>? others,
    String? note,
    int? repeats,
  }) => ActivityEntry(
    time: time,
    client: client ?? this.client,
    action: action,
    place: place,
    path: path ?? this.path,
    toPlace: toPlace,
    toPath: toPath ?? this.toPath,
    others: others ?? this.others,
    note: note ?? this.note,
    allowed: allowed,
    outcome: outcome,
    error: error,
    looking: looking,
    dryRun: dryRun,
    count: count,
    ms: ms,
    repeats: repeats ?? this.repeats,
  );
}

/// Two lists, so that looking around never pushes a change out of sight.
class ActivityLog {
  ActivityLog(this.file);

  /// `assistant.jsonl`: one entry a line, the last one at the end.
  final File file;

  static const kept = 500;

  final _looks = <String, ActivityEntry>{};
  final _rest = <String, ActivityEntry>{};
  var _lines = 0;

  /// Those that are only in memory yet. A command that waits for a copy asks once
  /// a second, and that is not worth writing down each time. They go to the file
  /// with whatever comes next.
  final _waiting = <String, ActivityEntry>{};
  late final Future<void> _read = _load();
  Future<void> _last = Future.value();

  /// Counts up with every change, for a page that shows the lists.
  final revision = ValueNotifier(0);

  /// The newest first.
  Future<List<ActivityEntry>> looks() async {
    await _read;
    return [..._looks.values.toList().reversed];
  }

  /// Changes, refusals and questions; the newest first.
  Future<List<ActivityEntry>> changes() async {
    await _read;
    return [..._rest.values.toList().reversed];
  }

  Future<void> _load() async {
    try {
      // One that was cut off in the middle of a letter must not lose the others.
      final lines = const LineSplitter().convert(
        utf8.decode(await file.readAsBytes(), allowMalformed: true),
      );
      for (final line in lines) {
        try {
          _put(ActivityEntry.fromJson(jsonDecode(line)));
        } catch (_) {
          // A line that was cut off, or not ours.
        }
      }
      _lines = lines.length;
    } on FileSystemException {
      // There is none yet.
    }
  }

  static ActivityEntry _joined(ActivityEntry? same, ActivityEntry entry) =>
      same == null ? entry : entry._with(repeats: same.repeats + entry.repeats);

  void _put(ActivityEntry entry) {
    final list = entry.looking ? _looks : _rest;
    final same = list.remove(entry._key);
    list[entry._key] = _joined(same, entry);
    if (list.length <= kept) return;
    // What came to nothing goes before a change does, or many of those would
    // hide it.
    final idle = list.entries.where(
      (e) => e.value.outcome != Outcome.done && !e.value.allowed,
    );
    list.remove((idle.firstOrNull ?? list.entries.first).key);
  }

  Future<void> add(ActivityEntry entry) async {
    await _read;
    final clean = entry._with(
      client: redacted(entry.client),
      path: redacted(entry.path),
      toPath: redacted(entry.toPath),
      others: [for (final path in entry.others) redacted(path)],
      note: redacted(entry.note),
    );
    final again = clean.looking && _looks.containsKey(clean._key);
    _put(clean);
    revision.value++;
    if (again && clean.action == 'transfers') {
      _waiting[clean._key] = _joined(_waiting.remove(clean._key), clean);
      return;
    }
    return _inTurn(() async {
      if (_lines == 0 || _lines > 4 * kept) return _rewrite();
      final all = [..._waiting.values, clean];
      _waiting.clear();
      await file.writeAsString(
        [for (final e in all) '${jsonEncode(e.toJson())}\n'].join(),
        mode: FileMode.append,
        flush: true,
      );
      _lines += all.length;
    });
  }

  Future<void> clear() async {
    await _read;
    _looks.clear();
    _rest.clear();
    revision.value++;
    return _inTurn(_rewrite);
  }

  Future<void> _rewrite() async {
    final all = [..._looks.values, ..._rest.values];
    _waiting.clear();
    await writeOwnerOnly(
      file,
      [for (final e in all) '${jsonEncode(e.toJson())}\n'].join(),
    );
    _lines = all.length;
  }

  Future<void> _inTurn(Future<void> Function() write) =>
      _last = _last.then((_) => write()).catchError((Object e) {
        // The list goes on in memory.
        logDiagnostic(
          DiagLevel.error,
          'assistant',
          'The list of what the assistant did could not be stored.',
          detail: e,
        );
      });
}
