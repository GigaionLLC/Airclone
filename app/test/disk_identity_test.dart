/// Which folder of which disk a path leads to: what the app remembers about two
/// places holds only as long as that stays the same.
library;

import 'dart:io';

import 'package:airclone/src/state/disk_identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a folder is known again, and is not another one', () async {
    final home = Directory.systemTemp.createTempSync('airclone-identity');
    addTearDown(() => home.deleteSync(recursive: true));
    final root = home.path.replaceAll(r'\', '/');
    for (final name in ['one', 'two']) {
      Directory('$root/$name').createSync();
    }
    Future<void> lead(String to) async {
      final link = Directory('$root/link');
      if (link.existsSync()) link.deleteSync();
      final made = Platform.isWindows
          ? await Process.run('cmd', [
              ...['/c', 'mklink', '/J'],
              for (final p in ['link', to]) '$root/$p'.replaceAll('/', r'\'),
            ])
          : await Process.run('ln', ['-s', '$root/$to', '$root/link']);
      expect(made.exitCode, 0, reason: '${made.stderr}');
    }

    final one = await diskIdentity('$root/one');
    final two = await diskIdentity('$root/two/');
    if (Platform.isLinux && one == null) {
      return markTestSkipped('This file system does not say when it was made.');
    }
    expect(one, isNotNull);
    expect(two, isNotNull);
    expect(one, isNot(two));
    File('$root/one/f').writeAsStringSync('more in it');
    expect(await diskIdentity('$root/one/'), one);
    await lead('one');
    expect(await diskIdentity('$root/link'), one);
    await lead('two');
    expect(await diskIdentity('$root/link'), two);
    expect(await diskIdentity('$root/none'), isNull);
    if (Platform.isWindows) Directory('$root/link').deleteSync();
    // The top of a disk has one as well.
    if (Platform.isWindows) expect(await diskIdentity('C:/'), isNotNull);
  }, testOn: 'windows || mac-os || linux');
}
