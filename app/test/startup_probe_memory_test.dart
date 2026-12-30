import 'dart:io';

import 'package:airclone/src/rclone/startup_probe_memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory temp;
  late SharedPreferences prefs;
  late StartupProbeMemory memory;
  late File program;
  late File config;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('airclone-startup-');
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    memory = StartupProbeMemory(prefs);
    program = await File('${temp.path}/engine').writeAsString('one');
    config = await File(
      '${temp.path}/settings.conf',
    ).writeAsString('[Sample]\n');
  });

  tearDown(() => temp.delete(recursive: true));

  test('remembers only a valid version for this exact binary', () async {
    var probes = 0;
    Future<String?> probe() async => 'rclone v1.76.${++probes}';

    expect(await memory.version(program.path, probe), 'rclone v1.76.1');
    expect(await memory.version(program.path, probe), 'rclone v1.76.1');

    final other = await program.copy('${temp.path}/other');
    expect(await memory.version(other.path, probe), 'rclone v1.76.2');

    final key = 'rclone_start_version_v1.${program.path}';
    final record = prefs.getStringList(key)!;
    record[0] = 'unknown program';
    await prefs.setStringList(key, record);
    expect(await memory.version(program.path, probe), 'rclone v1.76.3');

    await program.writeAsString('replacement binary');
    expect(await memory.version(program.path, probe), 'rclone v1.76.4');

    await program.setLastModified(DateTime.utc(2024));
    expect(await memory.version(program.path, probe), 'rclone v1.76.5');
  });

  test(
    'start attempts are kept per process and only the own key is removed',
    () async {
      final a = StartupAttempt(
        pid: 1,
        startedAt: 10,
        kind: 'library',
        version: 'v1.75.2',
        path: '/x',
        failures: 1,
      );
      final b = StartupAttempt(
        pid: 2,
        startedAt: 20,
        kind: 'program',
        version: 'v1.77.0-beta.1.a',
        path: '/y',
        failures: 2,
      );
      final ka = await memory.starting(a);
      final kb = await memory.starting(b);
      expect(ka, isNotNull);
      expect(kb, isNot(ka));
      final found = await memory.attempts();
      expect(found, hasLength(2));
      expect(found.firstWhere((e) => e.key == kb).attempt.failures, 2);
      await memory.started(ka!);
      final left = await memory.attempts();
      expect(left.map((e) => e.key), [kb]);
      await memory.started(kb!);
      expect(await memory.attempts(), isEmpty);
    },
  );

  test('negative version results are never remembered', () async {
    expect(await memory.version(program.path, () async => null), isNull);
    expect(
      await memory.version(program.path, () async => 'rclone v1.76.1'),
      'rclone v1.76.1',
    );
  });

  test('a cached path is re-read after the config becomes encrypted', () async {
    var probes = 0;
    Future<bool?> lookup() => memory.configEncryption(
      program.path,
      {'RCLONE_CONFIG': config.path},
      () async {
        probes++;
        return config.path;
      },
      standardUnixSearch: false,
    );

    expect(await lookup(), isFalse);
    expect(await lookup(), isFalse);
    expect(probes, 1);

    await config.writeAsString('; comment\r\n\r\n RCLONE_ENCRYPT_V0:\r\n');
    expect(await lookup(), isTrue);
    expect(probes, 1);

    await config.delete();
    expect(await lookup(), isNull);
    expect(probes, 2);
  });

  test(
    'path cache misses for a different binary or config environment',
    () async {
      var probes = 0;
      Future<bool?> lookup(File exe, File file) => memory.configEncryption(
        exe.path,
        {'RCLONE_CONFIG': file.path},
        () async {
          probes++;
          return file.path;
        },
        standardUnixSearch: false,
      );

      expect(await lookup(program, config), isFalse);
      expect(await lookup(program, config), isFalse);
      final other = await program.copy('${temp.path}/other');
      expect(await lookup(other, config), isFalse);
      final encrypted = await File(
        '${temp.path}/other.conf',
      ).writeAsString('RCLONE_ENCRYPT_V0:\n');
      expect(await lookup(program, encrypted), isTrue);
      expect(probes, 3);

      await program.writeAsString('replacement binary');
      expect(await lookup(program, encrypted), isTrue);
      expect(probes, 4);
    },
  );

  test(
    'a wrong cached config path never overrides rclone resolution',
    () async {
      final encrypted = await File(
        '${temp.path}/other.conf',
      ).writeAsString('RCLONE_ENCRYPT_V0:\n');
      final environment = {'RCLONE_CONFIG': config.path};
      final key = 'rclone_start_config_v1.${program.path}';
      Future<bool?> lookup(File resolved) => memory.configEncryption(
        program.path,
        environment,
        () async => resolved.path,
        standardUnixSearch: false,
      );

      expect(await lookup(config), isFalse);
      final record = prefs.getStringList(key)!;
      record[0] = encrypted.path;
      await prefs.setStringList(key, record);
      expect(await lookup(config), isFalse);
    },
  );

  test('a new portable config displaces the remembered home config', () async {
    final home = await Directory('${temp.path}/home').create();
    final oldConfig = await File(
      '${home.path}/.rclone.conf',
    ).writeAsString('[Sample]\n');
    final env = {'HOME': home.path};
    Future<bool?> lookup(File resolved) => memory.configEncryption(
      program.path,
      env,
      () async => resolved.path,
      standardUnixSearch: true,
    );

    expect(await lookup(oldConfig), isFalse);
    final portable = await File(
      '${temp.path}/rclone.conf',
    ).writeAsString('RCLONE_ENCRYPT_V0:\n');
    expect(await lookup(portable), isTrue);
  }, skip: Platform.isWindows);
}
