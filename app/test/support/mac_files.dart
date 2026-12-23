/// A remote with more in it than the one of the shell's own tests, which can be
/// slow, fail, and be changed.
library;

import 'package:airclone/src/ui/mac/mac_entries.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'shell_harness.dart';

Map<String, dynamic> file(
  String path, {
  bool dir = false,
  int size = 2048,
  String? time = '2026-03-04T05:06:00Z',
}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : size,
  'ModTime': ?time,
};

class FilesClient extends ShellClient {
  FilesClient() {
    folders = {
      '': [
        file('Photos', dir: true),
        file('Archive', dir: true),
        file('Photo 10.txt', size: 10),
        file('Photo 2.txt', size: 5000),
        file('alpha.pdf', size: 300, time: '2026-05-01T00:00:00Z'),
        file('beta.txt', size: 20, time: '2025-01-01T00:00:00Z'),
        file('unknown.bin', size: -1, time: null),
      ],
      'Photos': [
        file('Photos/two.jpg'),
        file('Photos/one.jpg'),
        file('Photos/2025', dir: true),
      ],
      'Photos/2025': [file('Photos/2025/beach.jpg')],
      'Archive': [],
    };
  }

  /// How long every call takes.
  Duration? wait;

  /// Folders that cannot be listed, and why.
  Map<String, String> failList = {};
  String? failRename;

  static String _parent(String path) =>
      path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (wait case final wait?) await Future<void>.delayed(wait);
    final p = params ?? const <String, dynamic>{};
    switch (method) {
      case 'operations/list':
        // Asked as a remote of its own, before a folder is renamed.
        final below = '${p['fs']}'.split(':').last;
        if (below.isNotEmpty &&
            below != '/p/' &&
            !folders!.containsKey(below.replaceAll(RegExp(r'/$'), ''))) {
          calls.add((method, p));
          throw RcloneException(method, 'directory not found');
        }
        if (failList[p['remote']] case final why?) {
          calls.add((method, p));
          throw RcloneException(method, why);
        }
        if ((p['opt'] as Map?)?['recurse'] == true) {
          calls.add((method, p));
          // What is below the folder asked for, with paths from the top.
          final asked = p['remote'] as String? ?? '';
          return {
            'list': [
              for (final MapEntry(:key, :value) in folders!.entries)
                if (asked.isEmpty || key == asked || key.startsWith('$asked/'))
                  ...value,
            ],
          };
        }
      case 'operations/mkdir':
        final path = p['remote'] as String;
        folders![_parent(path)]!.add(file(path, dir: true));
        folders![path] = [];
      case 'operations/movefile':
        if (failRename case final why?) {
          calls.add((method, p));
          throw RcloneException(method, why);
        }
        _renamed(p['srcRemote'] as String, p['dstRemote'] as String);
      case 'operations/purge':
        folders![_parent(p['remote'] as String)]!.removeWhere(
          (e) => e['Path'] == p['remote'],
        );
      case 'sync/move':
        // A folder is renamed with this, its two ends written as remotes.
        String path(Object? fs) =>
            '$fs'.split(':').last.replaceAll(RegExp(r'/$'), '');
        _renamed(path(p['srcFs']), path(p['dstFs']));
    }
    return super.rpc(method, params);
  }

  void _renamed(String from, String to) {
    final list = folders![_parent(from)]!;
    final i = list.indexWhere((e) => e['Path'] == from);
    if (i < 0) return;
    list[i] = {...list[i], 'Path': to, 'Name': to.split('/').last};
    if (folders!.remove(from) case final inside?) folders![to] = inside;
  }

  @override
  ObjectRef objectRef(String fs, String remote) =>
      ObjectRef('http://127.0.0.1:1/$remote', const {});
}

/// The items that are drawn, by their names.
List<String> namesOf(WidgetTester t) => [
  for (final e in find.byType(MacItemSemantics).evaluate())
    (e.widget as MacItemSemantics).item.file.name,
];

/// The item called [name], in any of the views.
Finder rowOf(String name) => find.byWidgetPredicate(
  (w) => w is MacItemSemantics && w.item.file.name == name,
);

/// Its name in there. The path bar has the name of what is selected too.
Finder rowText(String name) =>
    find.descendant(of: rowOf(name), matching: find.text(name));

/// A click of a mouse on the name of a file.
Future<void> clickFile(
  WidgetTester t,
  String name, {
  bool ctrl = false,
  bool shift = false,
  bool right = false,
}) async {
  final held = [
    if (ctrl) LogicalKeyboardKey.controlLeft,
    if (shift) LogicalKeyboardKey.shiftLeft,
  ];
  for (final k in held) {
    await t.sendKeyDownEvent(k);
  }
  // Its text can be wider than the letters in it.
  final text = t.getRect(rowText(name));
  final at = text.centerLeft + const Offset(4, 0);
  final mouse = await t.createGesture(
    kind: PointerDeviceKind.mouse,
    buttons: right ? kSecondaryButton : kPrimaryButton,
  );
  // A test sends every event at the same moment otherwise.
  final now = Duration(
    microseconds: t.binding.clock.now().microsecondsSinceEpoch,
  );
  await mouse.down(at, timeStamp: now);
  await mouse.up(timeStamp: now);
  for (final k in held) {
    await t.sendKeyUpEvent(k);
  }
  await t.pumpAndSettle();
}
