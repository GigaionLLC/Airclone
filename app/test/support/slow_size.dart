/// An engine that needs longer to add up a folder than one answer may take, as
/// it does with a big folder in a cloud.
library;

import 'dart:async';

import 'shell_harness.dart';

mixin SlowSize on ShellClient {
  /// Folder, as its whole address, to the number of its count.
  final counting = <String, int>{};
  final stopped = <String>{};
  final _answers = <int, Map<String, dynamic>>{};

  /// The count of [folder] comes to its end.
  void counted(String folder, {int count = 3, int bytes = 4096}) =>
      _answers[counting[folder]!] = {'count': count, 'bytes': bytes};

  void forget() {
    counting.clear();
    stopped.clear();
    _answers.clear();
  }

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    switch (method) {
      case 'operations/size':
        calls.add((method, p));
        if (p['_async'] != true) {
          throw TimeoutException('', const Duration(seconds: 30));
        }
        return {'jobid': counting['${p['fs']}'] = 9000 + counting.length};
      case 'job/status' when counting.containsValue(p['jobid']):
        final answer = _answers[p['jobid']];
        final off = stopped.any((f) => counting[f] == p['jobid']);
        return {
          'finished': answer != null || off,
          'success': !off,
          'error': off ? 'context canceled' : '',
          'output': ?answer,
        };
      case 'job/stop' when counting.containsValue(p['jobid']):
        stopped.add(
          counting.entries.firstWhere((e) => e.value == p['jobid']).key,
        );
        return {};
    }
    return super.rpc(method, params);
  }
}
