/// The real older-program download from rclone.org, for CI only.
///
/// Skipped unless AIRCLONE_REAL_DOWNLOAD=1. No fakes: the real server, the
/// pinned archive and program SHA-256 values, a temporary application-support
/// folder, then the downloaded program is started as the rcd engine and asked
/// for core/version.
@TestOn('vm')
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';
import 'dart:isolate';

import 'package:airclone/src/rclone/beta_engine.dart';
import 'package:airclone/src/rclone/engine_versions.dart';
import 'package:airclone/src/rclone/rclone_engine.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

final _real = Platform.environment['AIRCLONE_REAL_DOWNLOAD'] == '1';

class _CountingClient extends http.BaseClient {
  _CountingClient(this._inner, this._onSend);
  final http.Client _inner;
  final void Function() _onSend;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    _onSend();
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}

bool _isNetworkOrServerFailure(String message) {
  if (message.contains('server could not be reached') ||
      message.contains('sent Airclone in circles')) {
    return true;
  }
  final match = RegExp(r'answered with an error \((\d+)\)').firstMatch(message);
  if (match == null) return false;
  final code = int.tryParse(match.group(1)!) ?? 0;
  return code == 429 || code >= 500;
}

/// Up to 3 tries only when rclone.org or the network is unavailable. Any
/// checksum, pin or version failure is rethrown at once and never retried.
Future<void> _installWithNetworkRetries(
  BetaEngines betas,
  PinnedEngineVersion pin, {
  void Function(String message)? onStatus,
  BetaDownloadControl? control,
}) async {
  for (var attempt = 1; attempt <= 3; attempt++) {
    try {
      await betas.installStable(pin, onStatus: onStatus, control: control);
      return;
    } on BetaEngineError catch (e) {
      if (!_isNetworkOrServerFailure(e.message)) rethrow;
      if (attempt == 3) {
        fail(
          'Could not download rclone ${pin.version} from downloads.rclone.org '
          'after 3 attempts. This is a third-party server or network problem, '
          'not a failed checksum or an Airclone code fault. '
          'Last error: ${e.message}',
        );
      }
      // ignore: avoid_print
      print(
        'rclone.org or the network was unavailable on attempt $attempt; '
        'retrying: ${e.message}',
      );
      await Future<void>.delayed(Duration(seconds: attempt * 2));
    }
  }
}

/// On the Mac, show what the downloaded file really is: its xattrs (no
/// quarantine), its code signature, and the machine architecture.
Future<void> _printMacProof(String path) async {
  final commands = <(String, String, List<String>)>[
    ('uname -m', 'uname', ['-m']),
    ('xattr -l', 'xattr', ['-l', path]),
    ('codesign -dv', 'codesign', ['-dv', path]),
  ];
  for (final (label, executable, args) in commands) {
    final result = await Process.run(executable, args);
    final out = '${result.stdout}${result.stderr}'.trim();
    // ignore: avoid_print
    print(
      'MAC PROOF $label $path (exit ${result.exitCode}): '
      '${out.isEmpty ? "(no output)" : out}',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'downloads the real older program, verifies its pinned hash and runs it',
    () async {
      // Flutter's test binding otherwise replaces HttpClient with a 400 stub.
      HttpOverrides.global = null;
      final pin = olderEngineVersion;
      final temp = await Directory.systemTemp.createTemp(
        'airclone-real-download-',
      );
      addTearDown(() async {
        try {
          await temp.delete(recursive: true);
        } catch (_) {}
      });

      final originalNewClient = BetaEngines.newClient;
      var requests = 0;
      BetaEngines.newClient = () =>
          _CountingClient(http.Client(), () => requests++);
      addTearDown(() => BetaEngines.newClient = originalNewClient);

      final betas = BetaEngines(temp);
      final statusPort = ReceivePort();
      final cancelPort = ReceivePort();
      addTearDown(() {
        statusPort.close();
        cancelPort.close();
      });
      var statusUpdates = 0;
      final control = BetaDownloadControl()
        ..onCancel = () {
          if (identical(statusPort, cancelPort)) cancelPort.close();
        };
      await _installWithNetworkRetries(
        betas,
        pin,
        control: control,
        onStatus: (message) {
          statusUpdates++;
          if (identical(statusPort, cancelPort)) statusPort.close();
        },
      );
      expect(statusUpdates, greaterThan(0), reason: 'status was reported');
      expect(requests, greaterThan(0), reason: 'the real server was asked');

      final path = await betas.installedProgram(pin);
      expect(path, isNotNull, reason: 'the downloaded program is in its place');
      final file = File(path!);
      expect(file.existsSync(), isTrue);
      expect(await betas.intact(path), isTrue, reason: 'pinned hash check');
      final expected = pin.programSha256[RcloneEngine.targetTriple()];
      expect(expected, isNotNull, reason: 'the app pins this platform');
      expect(
        sha256.convert(await file.readAsBytes()).toString(),
        expected,
        reason: 'the program bytes match the pinned SHA-256',
      );
      final says = await BetaEngines.askVersion(
        path,
        timeout: const Duration(seconds: 60),
      );
      expect(says, 'rclone ${pin.version}');
      expect(await betas.worksStable(pin), isTrue);

      if (Platform.isMacOS) await _printMacProof(path);

      final before = requests;
      await betas.installStable(pin);
      expect(
        requests,
        before,
        reason: 'already downloaded: a second call makes no request',
      );

      final config = File('${temp.path}${Platform.pathSeparator}rclone.conf')
        ..writeAsStringSync('');
      final engine = HttpRcloneClient(
        instanceTag: 'realdl',
        rclonePath: path,
        configPath: config.path,
      );
      await engine.start();
      addTearDown(engine.quit);
      final version = await engine.rpc('core/version');
      expect(version['version'], pin.version);
    },
    skip: _real ? false : 'Set AIRCLONE_REAL_DOWNLOAD=1',
  );
}
