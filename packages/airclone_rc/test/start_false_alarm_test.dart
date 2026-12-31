// The stand-in for rclone is a shell script, which Windows cannot start. What is
// tested is the same code on every system.
@TestOn('!windows')
library;

import 'dart:convert';
import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:test/test.dart';

/// An engine needs a moment to listen. The polls of the start meet a refused
/// connection until then, which used to leave "no answer from the engine for
/// core/version" in every problem report from a phone.
void main() {
  late Directory dir;
  late File argsFile;
  late List<(RcloneLogLevel, String, Object?)> log;
  HttpServer? server;
  final grace = HttpRcloneClient.exitGracePeriod;
  final ready = HttpRcloneClient.readyTimeout;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('airclone_start_');
    argsFile = File('${dir.path}/args');
    log = [];
    HttpRcloneClient.exitGracePeriod = const Duration(milliseconds: 100);
  });

  tearDown(() async {
    HttpRcloneClient.exitGracePeriod = grace;
    HttpRcloneClient.readyTimeout = ready;
    await server?.close(force: true);
    server = null;
    await dir.delete(recursive: true);
  });

  /// A stand-in for rclone that runs [body] and listens on nothing.
  Future<HttpRcloneClient> client(String body) async {
    final script = File(
      '${dir.path}/fake-rclone',
    )..writeAsStringSync('#!/bin/sh\necho "\$@" > "${argsFile.path}"\n$body\n');
    expect((await Process.run('chmod', ['755', script.path])).exitCode, 0);
    final c = HttpRcloneClient(
      instanceTag: 'airclone-start-test',
      rclonePath: script.path,
      logSink: (level, source, message, {detail}) =>
          log.add((level, message, detail)),
    );
    addTearDown(c.quit);
    return c;
  }

  /// Listens where the stand-in was told to, some polls after it started.
  Future<void> listenLate() async {
    while (!argsFile.existsSync() || argsFile.lengthSync() == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final port = int.parse(
      RegExp(
        r'--rc-addr 127\.0\.0\.1:(\d+)',
      ).firstMatch(argsFile.readAsStringSync())!.group(1)!,
    );
    await Future<void>.delayed(const Duration(milliseconds: 400));
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    server!.listen((request) async {
      await request.drain<void>();
      request.response.write(jsonEncode({'version': 'v1.0.0'}));
      await request.response.close();
    });
  }

  Future<void> started(Future<void> start) =>
      Future.wait([start, listenLate()]);

  Iterable<String> messages() => log.map((e) => e.$2);

  test('a slow start and a slow restart leave no warning', () async {
    final c = await client('exec sleep 30');
    await started(c.start());
    await server!.close(force: true);
    argsFile.deleteSync();
    await started(c.restart());
    // Past the time a warning is held back for.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(messages(), isEmpty);
  });

  test('a failure after the start is reported as before', () async {
    final c = await client('exec sleep 30');
    await started(c.start());
    await server!.close(force: true);
    await expectLater(c.rpc('core/version'), throwsA(isA<RcloneException>()));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(messages(), ['no answer from the engine for core/version']);
  });

  test('a start that never gets ready is reported with its cause', () async {
    HttpRcloneClient.readyTimeout = const Duration(milliseconds: 500);
    final c = await client('exec sleep 30');
    await expectLater(c.start(), throwsA(isA<RcloneException>()));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(messages(), ['the engine did not become ready']);
    expect(log.single.$1, RcloneLogLevel.warning);
    expect(log.single.$3, contains('Connection refused'));
  });

  test('an engine that exits during the start is reported once', () async {
    final c = await client('sleep 0.2; exit 3');
    await expectLater(c.start(), throwsA(isA<RcloneException>()));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(messages(), ['the engine exited unexpectedly']);
  });
}
