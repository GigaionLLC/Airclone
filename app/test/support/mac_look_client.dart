/// An engine whose files can be asked for, for Quick Look, the preview pane and
/// Get Info.
library;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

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
          'Photos': [entry('Photos/one.txt'), entry('Photos/two.txt')],
        };
  }

  static Map<String, dynamic> entry(
    String path, {
    bool dir = false,
    int size = 2048,
  }) => {
    'Name': path.split('/').last,
    'Path': path,
    'IsDir': dir,
    'Size': dir ? -1 : size,
    'ModTime': '2026-03-04T05:06:00Z',
  };

  /// The files whose contents were wanted, in order.
  final looked = <String>[];

  /// How many bytes [folder] has, and in how many files.
  Map<String, dynamic> size = {'count': 3, 'bytes': 4096, 'sizeless': 0};

  @override
  ObjectRef objectRef(String fs, String remote) {
    if (looked.lastOrNull != remote) looked.add(remote);
    return ObjectRef('http://127.0.0.1:1/$remote', const {});
  }

  /// A delete takes the file away, so that the next listing is without it.
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    if (method == 'operations/size') {
      calls.add((method, p));
      return size;
    }
    if (method == 'operations/deletefile' || method == 'operations/purge') {
      for (final rows in folders!.values) {
        rows.removeWhere((e) => e['Path'] == p['remote']);
      }
    }
    return super.rpc(method, p);
  }
}

/// Takes the keyboard out of every row and button, which have keys of their own:
/// it is in the window, as after a dialog.
Future<void> keyboardInWindow(WidgetTester t) async {
  final node = FocusManager.instance.primaryFocus;
  if (node is! FocusScopeNode) node?.unfocus();
  await t.pumpAndSettle();
}
