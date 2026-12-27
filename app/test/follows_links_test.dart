import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/engine_flags.dart';
import 'package:airclone/src/state/follows_links.dart';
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

class _Flags extends EngineFlags {
  _Flags(this.value);
  final String value;
  @override
  String build() => value;
}

class _Fake implements RcloneClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _follows = Provider<bool?>((ref) => followsLinks(ref));

void main() {
  ProviderContainer box({
    String flags = '',
    Map<String, String> env = const {},
    RcloneClient? client,
  }) {
    final container = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => _Ready(client ?? _Fake())),
        engineFlagsProvider.overrideWith(() => _Flags(flags)),
        hostEnvironmentProvider.overrideWithValue(env),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('no flag and no environment means links are not followed', () {
    expect(box().read(_follows), isFalse);
  });

  for (final flags in [
    '--copy-links',
    '-L',
    '--local-copy-links',
    '--copy-links=true',
    '--transfers 4 --copy-links',
  ]) {
    test('flags "$flags" say links are followed', () {
      expect(box(flags: flags).read(_follows), isTrue, reason: flags);
    });
  }

  test('unrelated flags do not', () {
    expect(box(flags: '--transfers 4 --fast-list').read(_follows), isFalse);
  });

  test('RCLONE_COPY_LINKS in the environment says links are followed', () {
    expect(box(env: const {'RCLONE_COPY_LINKS': '1'}).read(_follows), isTrue);
    expect(
      box(env: const {'rclone_copy_links': 'true'}).read(_follows),
      isTrue,
    );
  });

  test('the spawned engine\'s own extra args and environment count too', () {
    expect(
      box(
        client: HttpRcloneClient(
          instanceTag: 'follows-test',
          rclonePath: '/bin/false',
          extraArgs: const ['--copy-links'],
        ),
      ).read(_follows),
      isTrue,
    );
    expect(
      box(
        client: HttpRcloneClient(
          instanceTag: 'follows-test',
          rclonePath: '/bin/false',
          extraEnv: const {'RCLONE_COPY_LINKS': '1'},
        ),
      ).read(_follows),
      isTrue,
    );
  });

  test('an engine Airclone did not start is unknown', () {
    final remote = RemoteRcloneClient(
      baseUrl: Uri.parse('http://127.0.0.1:5572/'),
    );
    expect(box(flags: '--copy-links', client: remote).read(_follows), isNull);
  });
}
