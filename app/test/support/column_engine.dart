import 'dart:async';

import 'package:airclone/src/state/undecryptable_names.dart';
import 'package:airclone_rc/airclone_rc.dart';

/// An engine whose folders can be slow, fail, or never answer, and which runs
/// listings as jobs the way rclone does.
class ColumnEngine implements RcloneClient {
  /// Folder path to what is in it. Names ending in `/` are folders.
  final folders = <String, List<String>>{};

  /// How long a folder takes. Null: it never answers.
  Duration? Function(String folder) takes = (_) => Duration.zero;

  /// Folders that cannot be listed, and what the engine says about it.
  final errors = <String, String>{};

  /// How many names of a folder cannot be decrypted.
  final unreadable = <String, int>{};

  /// Folders whose provider finishes the request although it was stopped.
  final deaf = <String>{};

  /// Answers without the list, as a broken engine would.
  bool noList = false;

  final calls = <(String, Map<String, dynamic>)>[];

  /// Every folder a listing was started for, in order.
  final listed = <String>[];
  final stopped = <String>[];
  int now = 0;
  int peak = 0;

  final _jobs = <int, _Job>{};

  bool hasJob(Object? id) => _jobs.containsKey(id);

  void reset() {
    listed.clear();
    stopped.clear();
    calls.clear();
    peak = now;
  }

  Map<String, dynamic> _answer(String folder) {
    for (var i = 0; i < (unreadable[folder] ?? 0); i++) {
      noteUndecryptableName();
    }
    if (noList) return const {};
    return {
      'list': [
        for (final name in folders[folder] ?? const <String>[])
          _entry(folder, name),
      ],
    };
  }

  static Map<String, dynamic> _entry(String folder, String name) {
    final dir = name.endsWith('/');
    final leaf = dir ? name.substring(0, name.length - 1) : name;
    return {
      'Name': leaf,
      'Path': folder.isEmpty ? leaf : '$folder/$leaf',
      'IsDir': dir,
      'Size': dir ? -1 : 7,
    };
  }

  /// Answers a listing at once, without a job or a timer to wait for.
  Map<String, dynamic> answerNow(String folder) {
    _begin(folder);
    now--;
    final error = errors[folder];
    if (error != null) throw RcloneException('operations/list', error);
    return _answer(folder);
  }

  void _begin(String folder) {
    listed.add(folder);
    now++;
    if (now > peak) peak = now;
  }

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    calls.add((method, p));
    switch (method) {
      case 'operations/list':
        final folder = p['remote'] as String;
        _begin(folder);
        if (p['_async'] == true) {
          final job = _Job(folder);
          _jobs[_jobs.length + 1] = job;
          final time = takes(folder);
          if (time != null) job.timer = Timer(time, () => _end(job));
          return {'jobid': _jobs.length};
        }
        final time = takes(folder);
        if (time == null) return Completer<Map<String, dynamic>>().future;
        await Future<void>.delayed(time);
        now--;
        final error = errors[folder];
        if (error != null) throw RcloneException(method, error);
        return _answer(folder);
      case 'job/status':
        final job = _jobs[p['jobid']]!;
        return {
          'finished': job.finished,
          'success': job.finished && job.error == null,
          'error': job.error ?? '',
          'output': job.output,
        };
      case 'job/stop':
        final job = _jobs[p['jobid']]!;
        if (job.finished) throw RcloneException(method, 'job not running');
        stopped.add(job.folder);
        if (!deaf.contains(job.folder)) {
          job
            ..timer?.cancel()
            ..error = 'context canceled'
            ..finished = true;
          now--;
        }
        return const {};
    }
    return const {};
  }

  void _end(_Job job) {
    now--;
    job
      ..error = errors[job.folder]
      ..output = errors[job.folder] == null ? _answer(job.folder) : null
      ..finished = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Job {
  _Job(this.folder);
  final String folder;
  Timer? timer;
  bool finished = false;
  String? error;
  Map<String, dynamic>? output;
}
