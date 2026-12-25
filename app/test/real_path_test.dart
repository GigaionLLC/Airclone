/// Where a path is once every link on the way is followed.
library;

import 'dart:io';

import 'package:airclone/src/state/disk_identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('links are followed, what is not there keeps its name', () async {
    final home = Directory.systemTemp.createTempSync('airclone-real');
    final root = home.resolveSymbolicLinksSync().replaceAll(r'\', '/');
    addTearDown(() => home.deleteSync(recursive: true));
    Directory('$root/a/b').createSync(recursive: true);
    // On Windows a junction, which needs no rights, but a full path.
    void link(String name, String to) {
      if (!Platform.isWindows) return Link('$root/$name').createSync(to);
      final made = Process.runSync('cmd', [
        ...['/c', 'mklink', '/J'],
        ...[
          for (final p in ['$root/$name', to]) p.replaceAll('/', r'\'),
        ],
      ]);
      expect(made.exitCode, 0, reason: '${made.stderr}');
    }

    link('to a', '$root/a');
    link('a/nothing', '$root/gone');
    expect(await realPath('$root/to a'), '$root/a');
    expect(await realPath('$root/to a/'), '$root/a');
    expect(await realPath('$root/to a/b/c/d'), '$root/a/b/c/d');
    expect(await realPath('$root/a/nothing'), null);
    expect(await realPath('$root/a/nothing/more'), null);
    expect(await realPath('a/b'), null);
    expect(await realPath(''), null);
    final top = Platform.isWindows ? root.substring(0, 2) : '';
    expect(await realPath('$top/'), top.isEmpty ? '/' : top);
    expect(await realPath('$top/not there'), '$top/not there');
  });
}
