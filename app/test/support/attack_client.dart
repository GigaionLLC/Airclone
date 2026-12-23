/// For the tests that use a layout at random: a remote that does what it is told
/// and has every change checked first, and a log of what was done.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone_rc/airclone_rc.dart' show ObjectRef;

import 'mac_columns_rig.dart' show ColumnClient;

const kAttackTree = {
  '': ['A/', 'B/', 'C/', '.h.bin', 'a.bin', 'b.bin', 'p.jpg'],
  'A': ['A/', 'B/', 'a.bin', 'b.bin', 'p.jpg', 'q.jpg'],
  'A/A': ['A/', 'a.bin', 'b.bin', 'c.bin'],
  'A/A/A': ['a.bin'],
  'A/B': ['a.bin', 'b.bin'],
  'B': ['A/', '.h.bin', 'a.bin', 'p.jpg'],
  'B/A': ['a.bin', 'b.bin'],
  'C': <String>[],
};

/// A remote that does what it is told, and has every change checked first.
class CheckedClient extends ColumnClient {
  /// Why the call must not come now, or null.
  String? Function(String method, Map<String, dynamic> p) check = (m, _) =>
      'nobody asked for $m';
  final wrong = <String>[];

  static bool changes(String m) =>
      m.startsWith('sync/') ||
      const {
        'operations/deletefile',
        'operations/purge',
        'operations/copyfile',
        'operations/movefile',
        'operations/mkdir',
      }.contains(m);

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) {
    final p = params ?? const <String, dynamic>{};
    // Finds out whether two places are one, and is taken away again.
    final probe = '${p['remote']}'.contains('airclone-check-');
    if (changes(method) && !probe) {
      if (check(method, p) case final why?) wrong.add('$why: $method $p');
      final at = '${p['remote'] ?? p['srcRemote'] ?? ''}';
      final list = engine.folders[parentOf(at)];
      switch (method) {
        case 'operations/deletefile':
          list?.remove(leafOf(at));
        case 'operations/purge':
          list?.remove('${leafOf(at)}/');
          engine.folders.removeWhere((f, _) => f == at || f.startsWith('$at/'));
        case 'operations/movefile' when p['srcFs'] == p['dstFs']:
          final i = list?.indexOf(leafOf(at)) ?? -1;
          if (i >= 0) list![i] = leafOf('${p['dstRemote']}');
      }
    }
    return super.rpc(method, params);
  }

  @override
  ObjectRef objectRef(String fs, String remote) =>
      ObjectRef('http://127.0.0.1:1/$remote', const {});
}

/// With `--dart-define=SAY=true` every step is printed as it is made.
class AttackLog {
  final _lines = <String>[];
  int get length => _lines.length;
  String get last => _lines.last;
  Iterable<String> skip(int n) => _lines.skip(n);
  void add(String line) {
    // ignore: avoid_print
    if (const bool.fromEnvironment('SAY')) print(line);
    _lines.add(line);
  }
}
