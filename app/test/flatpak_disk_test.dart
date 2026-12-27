import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/flatpak_disk.dart';
import 'package:airclone/src/state/remote_about.dart';
import 'package:airclone/src/state/windows_disks.dart';
import 'package:airclone/src/ui/layout_kit/storage.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

const _root = Remote(name: 'Computer', type: 'local', fs: '/', isLocal: true);
const _home = Remote(
  name: 'Home',
  type: 'local',
  fs: '/home/me/',
  isLocal: true,
);
const _cloud = Remote(name: 'Box', type: 'dropbox', fs: 'box:');
const _flatpak = {'FLATPAK_ID': 'com.gigaionllc.airclone'};

String _info(String filesystems) => '[Context]\nfilesystems=$filesystems;\n';

bool Function(String) _present(Set<String> paths) => paths.contains;

void main() {
  group('which path gives the disk size of "Computer"', () {
    test('outside a Flatpak every place keeps its own path', () {
      for (final remote in [_root, _home, _cloud]) {
        expect(
          diskAboutFsFor(
            remote: remote,
            environment: const {},
            flatpakInfo: _info('host'),
            isDirectory: _present({'/run/host/etc'}),
          ),
          remote.fs,
        );
      }
    });

    test('a folder in a Flatpak keeps its own path', () {
      expect(
        diskAboutFsFor(
          remote: _home,
          environment: _flatpak,
          flatpakInfo: _info('home'),
          isDirectory: _present({'/run/host/etc'}),
        ),
        _home.fs,
      );
    });

    test('a remote is untouched', () {
      expect(
        diskAboutFsFor(
          remote: _cloud,
          environment: _flatpak,
          flatpakInfo: _info('host'),
          isDirectory: _present({'/run/host/etc'}),
        ),
        _cloud.fs,
      );
    });

    test('a Flatpak with all host files uses the host root mount', () {
      for (final grant in ['host', 'host:ro', 'host;home', 'home;host']) {
        expect(
          diskAboutFsFor(
            remote: _root,
            environment: _flatpak,
            flatpakInfo: _info(grant),
            isDirectory: _present({'/run/host/etc'}),
          ),
          '/run/host/etc',
          reason: grant,
        );
      }
    });

    test('a Flatpak with only some folders has no honest number', () {
      for (final grant in ['home', '/home/me', '/mnt/data', '', '!host']) {
        expect(
          diskAboutFsFor(
            remote: _root,
            environment: _flatpak,
            flatpakInfo: _info(grant),
            isDirectory: _present({'/run/host/etc'}),
          ),
          isNull,
          reason: grant,
        );
      }
    });

    test('no filesystems line or no flatpak info hides the number', () {
      expect(
        diskAboutFsFor(
          remote: _root,
          environment: _flatpak,
          flatpakInfo: '',
          isDirectory: _present({'/run/host/etc'}),
        ),
        isNull,
      );
      expect(
        diskAboutFsFor(
          remote: _root,
          environment: _flatpak,
          flatpakInfo: '[Context]\nshared=network;\n',
          isDirectory: _present({'/run/host/etc'}),
        ),
        isNull,
      );
    });

    test('the host /usr mount is the fallback, and none means no bar', () {
      expect(
        diskAboutFsFor(
          remote: _root,
          environment: _flatpak,
          flatpakInfo: _info('host'),
          isDirectory: _present({'/run/host/usr'}),
        ),
        '/run/host/usr',
      );
      expect(
        diskAboutFsFor(
          remote: _root,
          environment: _flatpak,
          flatpakInfo: _info('host'),
          isDirectory: _present({'/home', '/run/host'}),
        ),
        isNull,
      );
    });

    test('the default probes never use /run/host itself or /home', () {
      expect(flatpakHostDiskProbes, isNot(contains('/run/host')));
      expect(flatpakHostDiskProbes, isNot(contains('/home')));
    });

    test('a grant in the wrong section is not a grant', () {
      expect(
        flatpakHostFilesAllowed(
          '[Application]\nfilesystems=host;\n[Context]\nfilesystems=home;\n',
        ),
        isFalse,
      );
      expect(
        flatpakHostFilesAllowed(
          '[Context]\nfilesystems=host;\n[Session Bus Policy]\n',
        ),
        isTrue,
      );
    });
  });

  group('asking the engine for the size', () {
    void storageTest(
      String name, {
      required Map<String, String> environment,
      required String info,
      required Set<String> folders,
      required Future<void> Function(
        WidgetTester t,
        ProviderContainer c,
        _Client e,
      )
      body,
    }) => testWidgets(name, (t) async {
      final engine = _Client();
      final start = DateTime(2026, 5);
      final clock = t.binding.clock;
      final from = clock.now();
      final c = ProviderContainer(
        overrides: [
          engineControllerProvider.overrideWith(() => _Engine(engine)),
          storageClockProvider.overrideWithValue(
            () => start.add(clock.now().difference(from)),
          ),
          diskBitsProvider.overrideWithValue(() => null),
          diskStatProvider.overrideWithValue((_) async => false),
          flatpakEnvironmentProvider.overrideWithValue(environment),
          flatpakInfoProvider.overrideWithValue(info),
          flatpakDirectoryProbeProvider.overrideWithValue(_present(folders)),
        ],
      );
      final sub = c.listen(placeStorageProvider(_root), (_, _) {});
      await t.pump();
      await t.pump();
      await body(t, c, engine);
      sub.close();
      c.dispose();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump(const Duration(minutes: 2));
    });

    storageTest(
      'outside a Flatpak the root is asked about "/"',
      environment: const {},
      info: '',
      folders: const {},
      body: (t, c, engine) async {
        expect(engine.asked, ['/']);
        expect(
          c.read(placeStorageProvider(_root)).valueOrNull?.free,
          8000000000,
        );
      },
    );

    storageTest(
      'a Flatpak with all host files shows the host disk',
      environment: _flatpak,
      info: _info('host'),
      folders: const {'/run/host/etc'},
      body: (t, c, engine) async {
        expect(engine.asked, ['/run/host/etc']);
        final about = c.read(placeStorageProvider(_root)).valueOrNull;
        expect(about?.total, 102384807936);
        expect(about?.free, 88980832256);
      },
    );

    storageTest(
      'a Flatpak with only some folders shows no number and asks nothing',
      environment: _flatpak,
      info: _info('home'),
      folders: const {'/run/host/etc'},
      body: (t, c, engine) async {
        await t.pump(const Duration(minutes: 10));
        expect(engine.asked, isEmpty);
        final state = c.read(placeStorageProvider(_root));
        expect(state, isA<AsyncData<RemoteAbout?>>());
        expect(state.valueOrNull, isNull);
      },
    );
  });
}

class _Client implements RcloneClient {
  final asked = <String>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method != 'operations/about') return const {};
    final fs = params!['fs'] as String;
    asked.add(fs);
    return switch (fs) {
      '/' => {'total': 8000000000, 'used': 100, 'free': 8000000000},
      '/run/host/etc' => {
        'total': 102384807936,
        'used': 9081966592,
        'free': 88980832256,
      },
      _ => throw Exception("doesn't support about"),
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine extends EngineController {
  _Engine(this.client);
  final RcloneClient client;

  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: client);
}
