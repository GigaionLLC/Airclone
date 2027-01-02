/// The pinned older rclone program download: progress, failures, cancellation,
/// integrity, and that a successful download works offline.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/rclone/beta_engine.dart';
import 'package:airclone/src/rclone/engine_versions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/beta_harness.dart';
import 'support/older_download_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory support;
  late Directory root;
  late OlderProgramServer server;
  final pin = olderEngineVersion;

  setUp(() {
    fakePrograms();
    support = useSupportFolder();
    root = Directory('${support.path}/engine-beta');
    server = OlderProgramServer()..install();
  });

  BetaEngines engines() => BetaEngines(root);

  test(
    'downloads with the size and progress, verifies, and then works offline',
    () async {
      final statuses = <String>[];
      final betas = engines();
      await betas.installStable(pin, onStatus: statuses.add);

      expect(server.asked, hasLength(1));
      expect(
        server.asked.single.url.toString(),
        'https://downloads.rclone.org/${pin.version}/'
        'rclone-${pin.version}-${server.triple}.zip',
      );
      expect(statuses.first, contains('Downloading rclone ${pin.version}'));
      expect(statuses.first, contains(kOlderProgramDownloadSize));
      expect(
        statuses.any((s) => s.contains('MB') && s.contains(' of ')),
        isTrue,
        reason: statuses.join('\n'),
      );
      final path = betas.stableProgramPath(pin);
      expect(await betas.installedProgram(pin), path);
      expect(File(path).readAsStringSync(), 'rclone ${pin.version}');
      expect(
        Directory('${root.path}/stable-${pin.version}.part').existsSync(),
        isFalse,
      );
      expect(await betas.intact(path), isTrue);

      // Once there it starts with no internet and asks the server nothing.
      server.offline = true;
      final again = engines();
      expect(await again.worksStable(pin), isTrue);
      await again.installStable(pin);
      expect(server.asked, hasLength(1));
    },
  );

  test('a wrong archive or program checksum leaves nothing behind', () async {
    server.acceptArchive = false;
    await expectLater(
      engines().installStable(pin),
      throwsA(
        isA<BetaEngineError>().having(
          (e) => e.message,
          'message',
          contains('download failed the pinned SHA256 check'),
        ),
      ),
    );
    expect(
      Directory('${root.path}/stable-${pin.version}').existsSync(),
      isFalse,
    );
    expect(
      Directory('${root.path}/stable-${pin.version}.part').existsSync(),
      isFalse,
    );

    server.acceptArchive = true;
    server.acceptProgram = false;
    await expectLater(
      engines().installStable(pin),
      throwsA(
        isA<BetaEngineError>().having(
          (e) => e.message,
          'message',
          contains('program failed the pinned SHA256 check'),
        ),
      ),
    );
    expect(
      Directory('${root.path}/stable-${pin.version}').existsSync(),
      isFalse,
    );
    expect(
      Directory('${root.path}/stable-${pin.version}.part').existsSync(),
      isFalse,
    );
  });

  test('a download that says another version is not used', () async {
    final other = olderProgramZip(says: 'v1.75.1');
    server.zip = other;
    server.program = utf8.encode('rclone v1.75.1');
    await expectLater(
      engines().installStable(pin),
      throwsA(
        isA<BetaEngineError>().having(
          (e) => e.message,
          'message',
          contains('reports rclone v1.75.1, not ${pin.version}'),
        ),
      ),
    );
    expect(
      Directory('${root.path}/stable-${pin.version}').existsSync(),
      isFalse,
    );
  });

  test(
    'no internet is a clear failure and leaves the old state alone',
    () async {
      server.offline = true;
      await expectLater(
        engines().installStable(pin),
        throwsA(
          isA<BetaEngineError>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('server could not be reached'),
              contains('internet connection'),
            ),
          ),
        ),
      );
      expect(await engines().installedProgram(pin), isNull);
      expect(
        Directory('${root.path}/stable-${pin.version}.part').existsSync(),
        isFalse,
      );
    },
  );

  test('cancelling removes the partial download and changes nothing', () async {
    final half = server.zip.length ~/ 2;
    server.reply = (request) async => http.StreamedResponse(
      Stream.fromIterable([
        server.zip.sublist(0, half),
        server.zip.sublist(half),
      ]),
      200,
      contentLength: server.zip.length,
    );
    final control = BetaDownloadControl();
    String? error;
    var cancelled = false;
    try {
      await engines().installStable(
        pin,
        control: control,
        onStatus: (message) {
          if (message.contains(' of ') && !control.isCancelled) {
            control.cancel();
          }
        },
      );
    } on BetaEngineError catch (e) {
      error = e.message;
      cancelled = e.cancelled;
    }
    expect(cancelled, isTrue);
    expect(error, kDownloadCancelled);
    expect(await engines().installedProgram(pin), isNull);
    expect(
      Directory('${root.path}/stable-${pin.version}').existsSync(),
      isFalse,
    );
    expect(
      Directory('${root.path}/stable-${pin.version}.part').existsSync(),
      isFalse,
    );
  });

  test(
    'a Mac download uses the architecture zip, not the universal app build',
    () async {
      for (final triple in ['osx-arm64', 'osx-amd64']) {
        final macRoot = Directory(
          '${support.path}/eng-beta-${triple.replaceAll('-', '_')}',
        );
        final mac = OlderProgramServer(triple: triple)..install();
        await BetaEngines(macRoot, triple: triple).installStable(pin);
        expect(
          mac.asked.single.url.toString(),
          'https://downloads.rclone.org/${pin.version}/'
          'rclone-${pin.version}-$triple.zip',
        );
        expect(mac.asked.single.url.path, isNot(contains('osx-universal')));
        expect(
          File(
            '${macRoot.path}${Platform.pathSeparator}stable-${pin.version}'
            '${Platform.pathSeparator}$programName',
          ).existsSync(),
          isTrue,
        );
      }
    },
  );

  test('cancelling while the server is silent stops at once', () async {
    final started = Completer<void>();
    final silent = StreamController<List<int>>();
    addTearDown(silent.close);
    server.reply = (request) async {
      started.complete();
      return http.StreamedResponse(silent.stream, 200, contentLength: 1000000);
    };
    final control = BetaDownloadControl();
    final future = engines().installStable(pin, control: control);
    await started.future.timeout(const Duration(seconds: 2));
    control.cancel();
    await expectLater(
      future.timeout(const Duration(seconds: 2)),
      throwsA(
        isA<BetaEngineError>()
            .having((e) => e.cancelled, 'cancelled', isTrue)
            .having((e) => e.message, 'message', kDownloadCancelled),
      ),
    );
    expect(await engines().installedProgram(pin), isNull);
    expect(
      Directory('${root.path}/stable-${pin.version}.part').existsSync(),
      isFalse,
    );
  });

  test('a failed write leaves no partial engine to start', () async {
    if (Platform.isWindows) return; // chmod is POSIX only
    final locked = Directory('${support.path}/locked');
    locked.createSync();
    final data = olderProgramZip();
    server.zip = data;
    // Make the root read-only after it exists: creating the .part folder fails
    // like a full disk, with the clear message and nothing half-written used.
    Process.runSync('chmod', ['500', locked.path]);
    try {
      await expectLater(
        BetaEngines(locked).installStable(pin),
        throwsA(
          isA<BetaEngineError>().having(
            (e) => e.message,
            'message',
            contains('could not be saved'),
          ),
        ),
      );
      expect(
        Directory('${locked.path}/stable-${pin.version}').existsSync(),
        isFalse,
      );
      expect(
        Directory('${locked.path}/stable-${pin.version}.part').existsSync(),
        isFalse,
      );
      expect(await BetaEngines(locked).installedProgram(pin), isNull);
    } finally {
      Process.runSync('chmod', ['700', locked.path]);
    }
  });
}
