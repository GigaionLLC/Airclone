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

  test('parses /proc stat start ticks past a name with spaces and parens', () {
    const stat =
        '123 (my (odd) proc) S 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 '
        '999999 20';
    expect(procStartTicksFromStat(stat), 999999);
    expect(procStartTicksFromStat('not a stat line'), isNull);
  });

  test('the process start token is the /proc start time and is stable', () {
    final self = File('/proc/self/stat').readAsStringSync();
    final ticks = procStartTicksFromStat(self);
    expect(ticks, isNotNull);
    expect(StartupProbeMemory.currentProcessStartedAt, ticks);
    expect(
      StartupProbeMemory.currentProcessStartedAt,
      StartupProbeMemory.currentProcessStartedAt,
    );
  }, skip: !(Platform.isLinux || Platform.isAndroid));

  group('process liveness', () {
    StartupAttempt attempt({
      int pid = 7,
      int startedAt = 100,
      int createdAt = 0,
    }) => StartupAttempt(
      pid: pid,
      startedAt: startedAt,
      kind: 'library',
      version: 'v1.75.2',
      path: '/x',
      createdAt: createdAt,
    );

    late String Function() oldPlatform;
    setUp(() {
      oldPlatform = StartupProbeMemory.platformName;
      StartupProbeMemory.processAliveCheck = null;
    });
    tearDown(() {
      StartupProbeMemory.platformName = oldPlatform;
      StartupProbeMemory.processAliveCheck = null;
      StartupProbeMemory.canLockFile = null;
      StartupProbeMemory.lockFolder = null;
    });

    test('iOS: only this exact (pid, startedAt) is alive', () async {
      StartupProbeMemory.platformName = () => 'ios';
      expect(
        await StartupProbeMemory.processAlive(
          attempt(pid: 7, startedAt: 100),
          currentPid: 7,
          currentStartedAt: 100,
        ),
        isTrue,
      );
      expect(
        await StartupProbeMemory.processAlive(
          attempt(pid: 7, startedAt: 99),
          currentPid: 7,
          currentStartedAt: 100,
        ),
        isFalse,
        reason: 'same pid after a restart is dead',
      );
      expect(
        await StartupProbeMemory.processAlive(
          attempt(pid: 8, startedAt: 100),
          currentPid: 7,
          currentStartedAt: 100,
        ),
        isFalse,
      );
    });

    test(
      'Linux/Android: /proc start time decides, including a reused pid',
      () async {
        final selfStart = StartupProbeMemory.currentProcessStartedAt;
        expect(
          await StartupProbeMemory.processAlive(
            attempt(pid: pid, startedAt: selfStart),
            currentPid: pid,
            currentStartedAt: selfStart,
          ),
          isTrue,
        );
        expect(
          await StartupProbeMemory.processAlive(
            attempt(pid: pid, startedAt: selfStart + 1),
            currentPid: pid,
            currentStartedAt: selfStart,
          ),
          isFalse,
          reason: 'same pid with another start time is dead',
        );
        expect(
          await StartupProbeMemory.processAlive(
            attempt(pid: 999999, startedAt: selfStart),
            currentPid: pid,
            currentStartedAt: selfStart,
          ),
          isFalse,
        );
        final otherStat = File('/proc/1/stat');
        if (otherStat.existsSync()) {
          final ticks = procStartTicksFromStat(otherStat.readAsStringSync());
          if (ticks != null) {
            expect(
              await StartupProbeMemory.processAlive(
                attempt(pid: 1, startedAt: ticks),
                currentPid: pid,
                currentStartedAt: selfStart,
              ),
              isTrue,
            );
            expect(
              await StartupProbeMemory.processAlive(
                attempt(pid: 1, startedAt: ticks + 1),
                currentPid: pid,
                currentStartedAt: selfStart,
              ),
              isFalse,
            );
          }
        }
      },
      skip: !(Platform.isLinux || Platform.isAndroid),
    );

    test(
      'Windows/macOS: an exclusive lock decides; missing lock waits 10 min',
      () async {
        StartupProbeMemory.platformName = () => 'macos';
        StartupProbeMemory.lockFolder = temp.path;
        final fixed = DateTime.utc(2026, 12, 30, 12);
        StartupProbeMemory.now = () => fixed;
        addTearDown(() => StartupProbeMemory.now = DateTime.now);
        final fresh = attempt(createdAt: fixed.microsecondsSinceEpoch);
        final lock = File(StartupProbeMemory.lockPathFor(fresh.key));
        await lock.writeAsString('');
        // Held by a living process: cannot lock it.
        StartupProbeMemory.canLockFile = (_) async => false;
        expect(
          await StartupProbeMemory.processAlive(
            fresh,
            currentPid: 1,
            currentStartedAt: 1,
          ),
          isTrue,
        );
        // Unlocked now: the process is gone even though the marker is young.
        StartupProbeMemory.canLockFile = null;
        // But never this very start: a process can lock its own file twice.
        expect(
          await StartupProbeMemory.processAlive(
            fresh,
            currentPid: fresh.pid,
            currentStartedAt: fresh.startedAt,
          ),
          isTrue,
        );
        expect(
          await StartupProbeMemory.processAlive(
            fresh,
            currentPid: 1,
            currentStartedAt: 1,
          ),
          isFalse,
        );
        expect(
          await StartupProbeMemory.processAlive(
            attempt(
              createdAt:
                  fixed.microsecondsSinceEpoch -
                  const Duration(minutes: 11).inMicroseconds,
            ),
            currentPid: 1,
            currentStartedAt: 1,
          ),
          isFalse,
        );
        // No lock file could be made: young is alive, 11 min old is dead.
        await lock.delete();
        expect(
          await StartupProbeMemory.processAlive(
            fresh,
            currentPid: 1,
            currentStartedAt: 1,
          ),
          isTrue,
        );
        expect(
          await StartupProbeMemory.processAlive(
            attempt(
              createdAt:
                  fixed.microsecondsSinceEpoch -
                  const Duration(minutes: 11).inMicroseconds,
            ),
            currentPid: 1,
            currentStartedAt: 1,
          ),
          isFalse,
        );
      },
      skip: Platform.isWindows ? 'lock file names' : false,
    );
  });
}
