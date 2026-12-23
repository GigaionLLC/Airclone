/// An engine whose files can be looked into and measured, for the preview, the
/// properties and the menus of Linux Style.
library;

import 'package:airclone_rc/airclone_rc.dart';

import 'shell_harness.dart';

class LookClient extends ShellClient {
  LookClient([Map<String, List<Map<String, dynamic>>>? tree]) {
    folders =
        tree ??
        {
          '': [
            entry('Photos', dir: true),
            entry('a.txt'),
            entry('b.txt'),
            entry('c.txt'),
            entry('d.bin'),
          ],
          'Photos': [entry('Photos/a.txt'), entry('Photos/two.txt')],
        };
  }

  static Map<String, dynamic> entry(
    String path, {
    bool dir = false,
    int size = 2048,
    String type = '',
  }) => {
    'Name': path.split('/').last,
    'Path': path,
    'IsDir': dir,
    'Size': dir ? -1 : size,
    'ModTime': '2026-03-04T12:06:00Z',
    'MimeType': type,
  };

  /// The files whose contents were wanted, in order.
  final looked = <String>[];

  /// What every folder answers about its size, or an error.
  Map<String, dynamic>? size = {'count': 3, 'bytes': 4096, 'sizeless': 0};

  /// What is kept about an item beside its listing.
  Map<String, dynamic>? kept;

  /// Files that cannot be deleted.
  final stuck = <String>{};

  @override
  ObjectRef objectRef(String fs, String remote) {
    if (looked.lastOrNull != remote) looked.add(remote);
    return ObjectRef('http://127.0.0.1:1/$remote', const {});
  }

  /// What was deleted, with the remote it was on.
  List<String> get deleted => [
    for (final (m, p) in calls)
      if (m == 'operations/deletefile' || m == 'operations/purge')
        '${p['fs']}${p['remote']}',
  ];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    switch (method) {
      case 'operations/size':
        calls.add((method, p));
        return size ?? (throw RcloneException(method, 'quota exceeded'));
      case 'operations/stat' when kept != null:
        calls.add((method, p));
        return {
          'item': {'Metadata': kept},
        };
      case 'operations/deletefile' || 'operations/purge':
        if (stuck.contains(p['remote'])) {
          calls.add((method, p));
          throw RcloneException(method, 'it is in use');
        }
        // The next listing is without it.
        for (final rows in folders!.values) {
          rows.removeWhere((e) => e['Path'] == p['remote']);
        }
    }
    return super.rpc(method, p);
  }
}
