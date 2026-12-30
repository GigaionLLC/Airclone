@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:test/test.dart';

/// Live integration against a real `rclone` binary — the spawned-engine half of
/// this package, and the counterpart of `librclone_integration_test.dart`.
/// OPT-IN: set `AIRCLONE_RCLONE` to the absolute path of an `rclone`
/// executable. Skipped when the var is unset, so the pure suite stays green on
/// a machine that has no binary.
///
/// Run locally, e.g.:
///   $env:AIRCLONE_RCLONE = "C:\Program Files\Airclone\rclone.exe"
///   dart test test/rcd_integration_test.dart
///
/// Every client here gets its own `--config` inside a temp directory, so the
/// test never reads, writes or locks the config of whoever is running it.
void main() {
  final rclonePath = Platform.environment['AIRCLONE_RCLONE'];
  // A path that leads nowhere is a mistake, not a reason to skip.
  if (rclonePath != null &&
      rclonePath.isNotEmpty &&
      !File(rclonePath).existsSync()) {
    throw StateError('AIRCLONE_RCLONE: no rclone at $rclonePath');
  }
  final skip = (rclonePath == null || rclonePath.isEmpty)
      ? 'set AIRCLONE_RCLONE to an rclone binary to run'
      : null;

  // Never 'airclone': the reaper kills by tag, and a test run must not be able
  // to reach an Airclone engine running on the same machine. This is the rule
  // the README states, exercised here.
  const tag = 'rctest';

  String sep(String dir, String name) => '$dir${Platform.pathSeparator}$name';

  group('HttpRcloneClient (live rclone rcd)', () {
    late Directory home;
    late HttpRcloneClient client;

    setUp(() async {
      home = await Directory.systemTemp.createTemp('airclone-rc-rcd');
      client = HttpRcloneClient(
        instanceTag: tag,
        rclonePath: rclonePath ?? 'rclone',
        configPath: sep(home.path, 'rclone.conf'),
      );
    });

    tearDown(() async {
      await client.quit();
      try {
        await home.delete(recursive: true);
      } catch (_) {
        // Windows can still hold the config open for a beat after the child
        // exits; a leftover temp dir is not a test failure.
      }
    });

    test('start() spawns the engine and reports a version', () async {
      await client.start();
      final st = await client.status();
      expect(st.state, EngineState.running);
      // Shape, not a pinned version — same reasoning as the librclone test:
      // ci.yml's rclone-pin job owns the pin, and asserting a minor here just
      // breaks on every bump.
      expect(st.version, matches(RegExp(r'^v?\d+\.\d+\.\d+')));
    });

    test('the child really got our --config, not the caller\'s', () async {
      await client.start();
      final path = await client.engineConfigPath();
      expect(path, sep(home.path, 'rclone.conf'));

      // And it is an empty config, which is the proof that this run cannot see
      // the remotes of whoever is running the test.
      final remotes = await client.rpc('config/listremotes');
      expect(remotes['remotes'], anyOf(isNull, isEmpty));
    });

    // The search and the duplicate finder delete by these paths. Joining the
    // listed folder on again points at another file.
    test('a listing of a folder gives paths from the top of the fs', () async {
      File(sep(home.path, 'top/Holiday/Holiday/a.jpg'))
        ..createSync(recursive: true)
        ..writeAsStringSync('deeper');
      File(sep(home.path, 'top/Holiday/a.jpg')).writeAsStringSync('meant');
      await client.start();
      final listed = await RcApi(client).operations.list(
        '${home.path.replaceAll(Platform.pathSeparator, '/')}/top',
        'Holiday',
        opt: const {'recurse': true, 'noModTime': true},
      );
      expect(listed.map((f) => f.path).toSet(), {
        'Holiday/Holiday',
        'Holiday/Holiday/a.jpg',
        'Holiday/a.jpg',
      });
    });

    test('rpc round-trips: core/version, rc/noop echo', () async {
      await client.start();

      final version = await client.rpc('core/version');
      expect(version['version'], isNotNull);

      final echo = await client.rpc('rc/noop', {'ping': 'pong'});
      expect(echo['ping'], 'pong');
    });

    test(
      'a bad method surfaces as an RcloneException with a status code',
      () async {
        await client.start();
        await expectLater(
          client.rpc('no/suchmethod'),
          throwsA(
            isA<RcloneException>().having(
              (e) => e.statusCode,
              'statusCode',
              isNot(anyOf(200, isNull)),
            ),
          ),
        );
      },
    );

    test('restart() kills the child and brings a fresh one up', () async {
      await client.start();
      await client.restart();
      final st = await client.status();
      expect(st.state, EngineState.running);
    });

    test(
      '_async sync/copy round-trips: jobid → job/status → the file lands',
      () async {
        final src = await Directory.systemTemp.createTemp('airclone-rcd-src');
        final dst = await Directory.systemTemp.createTemp('airclone-rcd-dst');
        await File(sep(src.path, 'hello.txt')).writeAsString('spawned');
        try {
          await client.start();
          final res = await client.rpc('sync/copy', {
            'srcFs': src.path,
            'dstFs': dst.path,
            '_async': true,
            '_group': 'rctest/copy',
          });
          final jobid = res['jobid'];
          expect(jobid, isA<num>(), reason: '_async must return a jobid');

          // Poll the way JobsController does.
          Map<String, dynamic> status = const {};
          final deadline = DateTime.now().add(const Duration(seconds: 20));
          while (DateTime.now().isBefore(deadline)) {
            status = await client.rpc('job/status', {'jobid': jobid});
            if (status['finished'] == true) break;
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
          expect(status['finished'], true, reason: 'job never finished');
          expect(status['success'], true, reason: 'job/status.success');

          final stats = await client.rpc('core/stats', {
            'group': 'rctest/copy',
          });
          expect(stats, isA<Map<String, dynamic>>());

          expect(File(sep(dst.path, 'hello.txt')).existsSync(), isTrue);
        } finally {
          await src.delete(recursive: true);
          await dst.delete(recursive: true);
        }
      },
    );

    test(
      'objectRef serves bytes over loopback — full, Range, and no auth',
      () async {
        final srcDir = await Directory.systemTemp.createTemp(
          'airclone-rcd-obj',
        );
        final data = List<int>.generate(5000, (i) => i % 256);
        await File(sep(srcDir.path, 'blob.bin')).writeAsBytes(data);
        final http = HttpClient();
        try {
          await client.start();
          final ref = client.objectRef(srcDir.path, 'blob.bin');

          Future<(int, List<int>)> get(String? range) async {
            final req = await http.getUrl(Uri.parse(ref.url));
            ref.headers.forEach(req.headers.set);
            if (range != null) req.headers.set(HttpHeaders.rangeHeader, range);
            final resp = await req.close();
            final bytes = await resp.fold<List<int>>(
              [],
              (a, b) => a..addAll(b),
            );
            return (resp.statusCode, bytes);
          }

          final (fullStatus, fullBytes) = await get(null);
          expect(fullStatus, 200);
          expect(fullBytes, equals(data));

          final (rangeStatus, rangeBytes) = await get('bytes=100-199');
          expect(rangeStatus, 206);
          expect(rangeBytes, equals(data.sublist(100, 200)));

          // The rc listener is on loopback, but loopback is not a permission:
          // without the per-session Basic credentials it answers 401.
          final bare = await http.getUrl(Uri.parse(ref.url));
          final bareResp = await bare.close();
          await bareResp.drain<void>();
          expect(bareResp.statusCode, HttpStatus.unauthorized);
        } finally {
          http.close(force: true);
          await srcDir.delete(recursive: true);
        }
      },
    );

    test(
      'putObject streams an upload through the hand-built multipart body',
      () async {
        final dst = await Directory.systemTemp.createTemp('airclone-rcd-up');
        final data = List<int>.generate(70000, (i) => (i * 7) % 256);
        try {
          await client.start();
          await client.putObject(
            dst.path,
            'sub/uploaded.bin',
            Stream<List<int>>.fromIterable([data]),
            length: data.length,
          );
          final landed = File(sep(sep(dst.path, 'sub'), 'uploaded.bin'));
          expect(landed.existsSync(), isTrue, reason: 'upload did not land');
          expect(await landed.readAsBytes(), equals(data));
        } finally {
          await dst.delete(recursive: true);
        }
      },
    );

    test('commandStream pipes core/command output line by line', () async {
      await client.start();
      final lines = await (await client.commandStream(
        'version',
        const [],
      )).take(4).toList();
      expect(
        lines.join('\n'),
        contains('rclone v'),
        reason: 'core/command STREAM must reach us as lines',
      );
    });

    test('at -vv the rc password never reaches the output', () async {
      // The leak this guards against is not hypothetical, and it is more
      // direct than the Authorization header everyone expects: at -vv rclone
      // echoes the password it read out of RCLONE_RC_PASS, in three separate
      // lines, before it has served a single request. Without redaction this
      // test prints the real token - it was written by watching it happen.
      // echoEngineLines is the loudest path there is, so if anything is
      // redacted, it is redacted here.
      final printed = <String>[];
      final loud = HttpRcloneClient(
        instanceTag: tag,
        rclonePath: rclonePath ?? 'rclone',
        configPath: sep(home.path, 'loud.conf'),
        extraArgs: const ['-vv', '--dump', 'headers'],
        echoEngineLines: true,
      );
      await runZoned(
        () async {
          await loud.start();
          await loud.rpc('rc/noop', {'ping': 'pong'});
          await loud.rpc('core/version');
          // The child writes on its own schedule; give it a moment to drain.
          await Future<void>.delayed(const Duration(milliseconds: 600));
          await loud.quit();
        },
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => printed.add(line),
        ),
      );

      final all = printed.join('\n');
      expect(
        printed,
        isNotEmpty,
        reason: '-vv produced no output at all - the test proves nothing',
      );
      // What rclone actually echoes is not the Authorization header (rcd
      // dumps its OUTBOUND backend traffic, not the rc calls made to it) but
      // something more direct: the password it reads out of the environment,
      // three times, at DEBUG and INFO. Those lines are the leak, and their
      // redacted form is what must appear.
      expect(
        all,
        contains('--pass <redacted>'),
        reason:
            'the authenticated-user line did not appear, so this test is '
            'not exercising what it claims',
      );
      // NOT the `Setting rc_pass="..."` line: rclone prints that on Windows
      // and not on Linux, so asserting it made this a platform check. The
      // environment variable's line appears on both. Up to 1.76.0 rclone
      // printed the value (`RCLONE_RC_PASS="<value>"`) and our redaction
      // replaced it; from 1.76.1 ("fs: Fix secrets appearing in the debug
      // log") rclone masks it itself as `RCLONE_RC_PASS=XXX`. Either form
      // proves the line was reached and hidden.
      expect(
        all,
        anyOf(
          contains('RCLONE_RC_PASS="<redacted>"'),
          contains('RCLONE_RC_PASS=XXX'),
        ),
      );
      // And the token itself is nowhere: _randomToken is 24 random bytes as
      // base64url, so anything that long in a password position is the real
      // one having walked straight through.
      expect(
        RegExp(
          r'(rc_pass="|--pass |--rc-pass |RCLONE_RC_PASS="?)[A-Za-z0-9_-]{12,}',
        ).hasMatch(all),
        isFalse,
        reason: 'an un-redacted rc password reached the output',
      );
    });

    test('a start that never becomes ready leaves nothing behind', () async {
      // `rcd --version` starts, prints and exits without ever serving the rc
      // API, which is the shape of every real failure here: a child that runs
      // and does not answer.
      final doomed = HttpRcloneClient(
        instanceTag: tag,
        rclonePath: rclonePath ?? 'rclone',
        configPath: sep(home.path, 'doomed.conf'),
        extraArgs: const ['--version'],
      );
      await expectLater(doomed.start(), throwsA(isA<RcloneException>()));

      // No marker: a failed start must not leave a PID for a later reap.
      expect(
        File(
          // Where the client writes it: per-user XDG_RUNTIME_DIR on Linux.
          sep(reapMarkerDir().path, '${tag}_rcd_$pid.pid'),
        ).existsSync(),
        isFalse,
        reason: 'a failed start left its reap marker behind',
      );

      // STOPPED, not error: the state was rolled back rather than left holding
      // a dead process. This is the assertion that fails without the teardown
      // - `_process` stays set, so the object reports a broken engine forever
      // and the next start() returns immediately without doing anything.
      expect((await doomed.status()).state, EngineState.stopped);

      // And the machine is fine - a client with ordinary arguments starts,
      // so the failure above was the arguments and nothing else.
      final ok = HttpRcloneClient(
        instanceTag: tag,
        rclonePath: rclonePath ?? 'rclone',
        configPath: sep(home.path, 'ok.conf'),
      );
      await ok.start();
      expect((await ok.status()).state, EngineState.running);
      await ok.quit();
    });

    test(
      'requestTimeout is the caller\'s to set',
      () async {
        // Duration.zero cannot be beaten by any round trip, warm loopback
        // included - which a 1ms timeout can, and did, quietly passing while
        // proving nothing. Readiness polls with rpc, so a client that cannot
        // complete a single call cannot start.
        final impatient = HttpRcloneClient(
          instanceTag: tag,
          rclonePath: rclonePath ?? 'rclone',
          configPath: sep(home.path, 'impatient.conf'),
          requestTimeout: Duration.zero,
        );
        await expectLater(
          impatient.start(),
          throwsA(isA<RcloneException>()),
          reason: 'the configured timeout was not the one applied',
        );
        await impatient.quit();

        // The default value on the same machine, in the same test, starts -
        // so the failure above is the timeout and not the engine.
        final patient = HttpRcloneClient(
          instanceTag: tag,
          rclonePath: rclonePath ?? 'rclone',
          configPath: sep(home.path, 'patient.conf'),
        );
        await patient.start();
        expect((await patient.status()).state, EngineState.running);
        await patient.quit();
      },
      // The readiness loop gives rclone 15 seconds to answer, and this test
      // deliberately spends all of them.
      timeout: const Timeout(Duration(minutes: 1)),
    );

    test(
      'RemoteRcloneClient drives the very same engine, owning nothing',
      () async {
        // The web/self-hosted case, proven against a real engine: one client
        // spawns rclone and another - the kind a browser would use - talks to
        // the same endpoint over HTTP with the same credentials.
        await client.start();
        final ref = client.objectRef('x:', 'y');
        final root = Uri.parse(ref.url);
        final remote = RemoteRcloneClient(
          baseUrl: Uri.parse('http://127.0.0.1:${root.port}/'),
          authorization: ref.headers['Authorization'],
        );
        try {
          await remote.start();
          expect((await remote.status()).state, EngineState.running);
          expect(
            await RcApi(remote).core.version(),
            matches(RegExp(r'^v?\d+\.\d+\.\d+')),
          );

          final dir = await Directory.systemTemp.createTemp('airclone-remote');
          await File(sep(dir.path, 'shared.txt')).writeAsString('hello');
          final listed = await RcApi(remote).operations.list(dir.path, '');
          expect(listed.map((f) => f.name), ['shared.txt']);
          await dir.delete(recursive: true);

          // quit() on the remote client must NOT take the engine down: the
          // process belongs to the client that spawned it.
          await remote.quit();
          expect((await client.status()).state, EngineState.running);
        } finally {
          await remote.quit();
        }
      },
    );

    test('quit() leaves no reap marker behind for the next launch', () async {
      await client.start();
      final marker = File(
        // Where the client writes it: per-user XDG_RUNTIME_DIR on Linux.
        sep(reapMarkerDir().path, '${tag}_rcd_$pid.pid'),
      );
      expect(
        marker.existsSync(),
        isTrue,
        reason: 'a running engine must be reapable after a hard exit',
      );
      final markerPid = int.parse((await marker.readAsString()).trim());
      expect(markerPid, greaterThan(0));

      await client.quit();
      expect(
        marker.existsSync(),
        isFalse,
        reason: 'a clean shutdown must not leave a PID for a future reap',
      );
      // And the PID it named is gone: no orphaned rcd is still listening.
      expect(_processAlive(markerPid), isFalse, reason: 'rcd outlived quit()');
    });
  }, skip: skip);
}

/// True when [processPid] still exists. Dart has no signal 0, so each platform
/// gets asked the way it answers: `tasklist` on Windows, `/proc` on Linux,
/// `kill -0` on anything else.
bool _processAlive(int processPid) {
  if (Platform.isWindows) {
    final res = Process.runSync('tasklist', [
      '/FI',
      'PID eq $processPid',
      '/NH',
    ], stdoutEncoding: utf8);
    return '${res.stdout}'.contains('$processPid');
  }
  if (Platform.isLinux) return Directory('/proc/$processPid').existsSync();
  final res = Process.runSync('kill', ['-0', '$processPid']);
  return res.exitCode == 0;
}
