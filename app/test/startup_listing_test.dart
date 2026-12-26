// A folder of this device read before the engine runs. What is listed has to be
// what rclone lists afterwards, or rows would appear and vanish. The last test
// needs an engine: set AIRCLONE_RCLONE to an rclone executable.
@TestOn('linux || mac-os')
library;

import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/startup_browsing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temp;
  late Remote folder;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('airclone-listing-');
    folder = Remote(
      name: 'Sample',
      type: 'local',
      fs: temp.path,
      isLocal: true,
    );
  });
  tearDown(() => temp.deleteSync(recursive: true));

  /// Everything that can make a difference.
  Future<ServerSocket> fill() async {
    File('${temp.path}/plain.txt').writeAsStringSync('12345');
    File('${temp.path}/50% #1?.txt').writeAsStringSync('1');
    File('${temp.path}/.hidden').writeAsStringSync('');
    Directory('${temp.path}/sub').createSync();
    Link('${temp.path}/to file').createSync('plain.txt');
    Link('${temp.path}/to folder').createSync('sub');
    Link('${temp.path}/dead').createSync('nowhere');
    Link('${temp.path}/round').createSync('round');
    return ServerSocket.bind(
      InternetAddress('${temp.path}/socket', type: InternetAddressType.unix),
      0,
    );
  }

  test('links are followed, and dead ones and sockets left out', () async {
    final socket = await fill();
    addTearDown(socket.close);
    final rows = (await listBeforeEngine(folder, ''))!;
    expect(
      {for (final f in rows) f.name: (f.isDir, f.isDir ? 0 : f.size)},
      {
        'plain.txt': (false, 5),
        '50% #1?.txt': (false, 1),
        '.hidden': (false, 0),
        'sub': (true, 0),
        'to file': (false, 5),
        'to folder': (true, 0),
      },
    );
  });

  test('ten thousand files are all there, once', () async {
    for (var i = 0; i < 10000; i++) {
      File('${temp.path}/$i').createSync();
    }
    Link('${temp.path}/dead').createSync('nowhere');
    final rows = (await listBeforeEngine(folder, ''))!;
    expect(rows, hasLength(10000));
    expect({for (final f in rows) f.name}, hasLength(10000));
  });

  test('rclone lists the same rows', () async {
    final socket = await fill();
    addTearDown(socket.close);
    final rclone = Platform.environment['AIRCLONE_RCLONE']!;
    final out = await Process.run(rclone, [
      ...['--config', '${temp.path}/sub/none.conf'],
      ...['lsjson', folder.listFs],
    ]);
    // It says so about a dead link, and lists the rest.
    final theirs = {
      for (final f in (jsonDecode(out.stdout as String) as List).cast<Map>())
        f['Name']: (f['IsDir'], f['Size']),
    };
    final ours = {
      for (final f in (await listBeforeEngine(folder, ''))!)
        f.name: (f.isDir, f.size),
    };
    expect(ours, theirs);
  }, skip: Platform.environment['AIRCLONE_RCLONE'] == null);
}
