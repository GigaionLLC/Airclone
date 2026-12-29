// A link to a folder that is deleted for good takes nothing from the folder it
// leads to. The second half needs an engine: set AIRCLONE_RCLONE to an rclone
// executable. It runs with a config of its own, in a temp folder.
import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

class _Ready extends EngineController {
  _Ready(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

class _Client implements RcloneClient {
  final asked = <String>[];

  /// What a removal as an empty folder fails with, if it does.
  String? rmdirFails;
  bool isDir = false;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'core/version') return {'version': 'v1.76.1'};
    asked.add('$method ${params?['fs']}');
    switch (method) {
      case 'operations/rmdir' when rmdirFails != null:
        throw RcloneException(method, rmdirFails!);
      case 'operations/stat':
        return {
          'item': {'Name': 'a', 'Path': 'a', 'IsDir': isDir, 'Size': 0},
        };
    }
    return {};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

FileOps _ops(RcloneClient client) {
  final c = ProviderContainer(
    overrides: [engineControllerProvider.overrideWith(() => _Ready(client))],
  );
  addTearDown(c.dispose);
  return c.read(fileOpsProvider);
}

RcloneFile _entry(String name, {bool isDir = true}) =>
    RcloneFile(name: name, path: name, size: 0, isDir: isDir);

void main() {
  const disk = Remote(name: 'D', type: 'local', fs: 'D:/', isLocal: true);
  const own = ':local,copy_links=false:D:/';

  test('a link is only removed itself', () async {
    final client = _Client();
    await _ops(client).deleteEntry(disk, _entry('a'), '');
    expect(client.asked, ['operations/rmdir $own']);
  });

  test('a folder with something in it is emptied', () async {
    final client = _Client()..rmdirFails = 'remove a: directory not empty';
    await _ops(client).deleteEntry(disk, _entry('a'), '');
    expect(client.asked, ['operations/rmdir $own', 'operations/purge $own']);
  });

  test('another answer: only what is a folder for certain', () async {
    final client = _Client()..rmdirFails = 'access is denied';
    await expectLater(
      _ops(client).deleteEntry(disk, _entry('a'), ''),
      throwsA(isA<RcloneException>()),
    );
    expect(client.asked, ['operations/rmdir $own', 'operations/stat $own']);
    client
      ..asked.clear()
      ..isDir = true;
    await _ops(client).deleteEntry(disk, _entry('a'), '');
    expect(client.asked.last, 'operations/purge $own');
  });

  test('a disk with a name of its own is one too, a cloud is not', () async {
    final client = _Client();
    final ops = _ops(client);
    const named = Remote(name: 'usb', type: 'local', fs: 'usb:');
    await ops.deleteEntry(named, _entry('a'), '');
    expect(client.asked, ['operations/rmdir usb,copy_links=false:']);
    client.asked.clear();
    // What it is made of is looked up first, for links on a server behind it.
    const cloud = Remote(name: 'work', type: 'drive', fs: 'work:');
    await ops.deleteEntry(cloud, _entry('a'), '');
    expect(
      client.asked.where((a) => !a.startsWith('config/')).skip(1).first,
      'operations/purge work:',
    );
  });

  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';
  group('the real engine', skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false, () {
    late Directory home;
    late String root;
    late Remote here;

    setUp(() {
      home = Directory.systemTemp.createTempSync('airclone-links');
      root = home.path.replaceAll(r'\', '/');
      File('$root/disk/target/precious.txt')
        ..createSync(recursive: true)
        ..writeAsStringSync('airclone');
      here = Remote(name: 'd', type: 'local', fs: '$root/disk/', isLocal: true);
    });
    tearDown(() => home.deleteSync(recursive: true));

    void link(String name, String to) {
      if (!Platform.isWindows) return Link(name).createSync(to);
      // A junction, which needs no rights.
      final made = Process.runSync('cmd', [
        ...['/c', 'mklink', '/J'],
        ...[
          for (final p in [name, to]) p.replaceAll('/', r'\'),
        ],
      ]);
      expect(made.exitCode, 0, reason: '${made.stderr}');
    }

    // Also when the user has told the engine to follow links.
    for (final args in const [
      <String>[],
      ['--copy-links'],
    ]) {
      test('links go, what they lead to stays $args', () async {
        final client = HttpRcloneClient(
          instanceTag: 'linktest',
          rclonePath: exe,
          configPath: (File('$root/r.conf')..createSync()).path,
          extraArgs: args,
        );
        await client.start();
        addTearDown(client.quit);
        final ops = _ops(client);
        link('$root/disk/link', '$root/disk/target');
        Directory('$root/disk/full/sub').createSync(recursive: true);
        File('$root/disk/full/sub/a.txt').writeAsStringSync('a');
        Directory('$root/disk/mixed').createSync();
        link('$root/disk/mixed/inner', '$root/disk/target');

        final listed = await RcApi(client).operations.list(here.listFs, '');
        expect({for (final f in listed) f.name}, contains('link'));
        // What tidies up after a folder was replaced.
        link('$root/disk/tidied', '$root/disk/target');
        await ops.removeFolder(here, 'tidied');
        expect(File('$root/disk/target/precious.txt').existsSync(), isTrue);
        final left = Link('$root/disk/tidied');
        if (left.existsSync()) left.deleteSync();
        await ops.deleteEntry(here, _entry('link'), '');
        await ops.deleteEntry(here, _entry('full'), '');
        // The engine leaves the link in it, and says that it could not finish.
        await expectLater(
          ops.deleteEntry(here, _entry('mixed'), ''),
          throwsA(isA<RcloneException>()),
        );
        expect(
          {
            for (final e in Directory(
              '$root/disk',
            ).listSync(followLinks: false))
              e.path.split(RegExp(r'[/\\]')).last,
          },
          {'target', 'mixed'},
        );
        expect(
          File('$root/disk/target/precious.txt').readAsStringSync(),
          'airclone',
        );
      });
    }
  });
}
