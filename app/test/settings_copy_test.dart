/// The last good copy of the settings file, for when a power cut or a full disk
/// has damaged the file itself.
///
/// As in `settings_file_test.dart`, the plugin's own code for Linux runs over a
/// real file in a temp folder.
library;

import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/headless/headless_runner.dart';
import 'package:airclone/src/state/engine_controller.dart' as engine;
import 'package:airclone/src/state/scheduler_controller.dart';
import 'package:airclone/src/state/scheduler_pause.dart';
import 'package:airclone/src/state/settings_copy.dart';
import 'package:airclone/src/state/settings_file.dart';
import 'package:airclone/src/state/task_run_gate.dart';
import 'package:airclone/src/state/task_schedule.dart';
import 'package:airclone/src/state/tasks_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone/src/state/windows_task_scheduler.dart';
import 'package:airclone/src/ui/settings_notice.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart' show RcloneClient;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_linux/path_provider_linux.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_linux/shared_preferences_linux.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _Folder extends PathProviderLinux {
  _Folder(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

/// An engine that is ready, with something in the source of every task.
class _Client implements RcloneClient {
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async => {
    'list': [
      {'Name': 'a.jpg', 'Path': 'a.jpg', 'IsDir': false, 'Size': 1},
    ],
  };
  @override
  noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Engine extends engine.EngineController {
  @override
  engine.EngineUi build() =>
      engine.EngineUi(phase: engine.EnginePhase.ready, client: _Client());
}

/// Notes what is started instead of starting it.
class _Transfers implements TransferService {
  final started = <String>[];
  @override
  Future<int> transferAdvancedRaw({
    required String srcFs,
    required String dstFs,
    required String srcLabel,
    required String dstLabel,
    required TransferOptions options,
    bool forceResync = false,
    bool inBackground = false,
    Future<bool> Function()? mayStart,
    Future<void> Function(String folder)? keeping,
  }) async {
    started.add('${options.mode.name} $srcFs -> $dstFs');
    return started.length;
  }

  @override
  noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// An hourly one-way sync, which is due.
final _sync = TransferTask(
  id: 'nightly',
  name: 'nightly',
  srcFs: 'photos:',
  srcLabel: 'photos:',
  dstFs: 'backup:',
  dstLabel: 'backup:',
  options: const TransferOptions(mode: TransferMode.sync),
  schedule: const TaskSchedule(
    kind: ScheduleKind.interval,
    intervalMinutes: 60,
  ),
);

const _secret = 'hunter2-not-for-logs';

final _mine = <String, Object>{
  'flutter.themeMode': 'dark',
  'flutter.transfer_tasks': '[{"id":"nightly"}]',
  'flutter.engine_flags': '--http-proxy http://me:$_secret@proxy',
};
final String _healthy = jsonEncode(_mine);

final _damaged = <String, List<int>>{
  'empty': const [],
  'cut off': utf8.encode(_healthy.substring(0, _healthy.length - 9)),
  'zero bytes': List.filled(200, 0),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late File file;
  late SettingsCopy settings;

  /// The next run of the app.
  void restart() {
    SharedPreferences.resetStatic();
    SharedPreferencesStorePlatform.instance = SharedPreferencesLinux()
      ..pathProvider = _Folder(folder.path);
    settings = SettingsCopy(file, wait: const Duration(milliseconds: 20));
  }

  setUp(() {
    folder = Directory.systemTemp.createTempSync('airclone_settings_copy_');
    file = File('${folder.path}/shared_preferences.json');
    restart();
  });
  tearDown(() async {
    engine.EngineController.unattended = false;
    SharedPreferences.setMockInitialValues({});
    await Future<void>.delayed(const Duration(milliseconds: 40));
    await settings.keep();
    folder.deleteSync(recursive: true);
  });

  Future<SettingsStart> open() async {
    final start = await openSettings(settings: settings, pause: Duration.zero);
    // What was begun for the copy is done then.
    if (start.stored && start.trouble != SettingsTrouble.putBack) {
      await settings.keep();
    }
    return start;
  }

  List<String> names() =>
      [for (final f in folder.listSync()) f.uri.pathSegments.last]..sort();

  /// Something that keeps the new file from being written, as a full disk does.
  Directory block() =>
      Directory('${file.path}.$pid.new/x')..createSync(recursive: true);

  group('it is made', () {
    test('at a start with good settings, the same to the byte', () async {
      file.writeAsStringSync(_healthy);
      expect((await open()).trouble, isNull);
      expect(settings.copy.readAsStringSync(), _healthy);
      expect(file.readAsStringSync(), _healthy);
      expect(names(), [
        'shared_preferences-last-good.json',
        'shared_preferences.json',
      ]);
    });

    test('again soon after a change, and only then', () async {
      file.writeAsStringSync(_healthy);
      await open();
      final long = DateTime(2026, 1, 5);
      settings.copy.setLastModifiedSync(long);
      await settings.keep();
      expect(settings.copy.lastModifiedSync(), long, reason: 'nothing new');
      final p = await SharedPreferences.getInstance();
      await p.setString('themeMode', 'light');
      await p.remove('engine_flags');
      expect(settings.copy.readAsStringSync(), _healthy, reason: 'not yet');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await settings.keep();
      expect(settings.copy.readAsBytesSync(), file.readAsBytesSync());
      expect(settings.copy.readAsStringSync(), isNot(contains(_secret)));
      expect(settings.copy.lastModifiedSync(), isNot(long));
    });

    test('from the file, not from what this run remembers', () async {
      file.writeAsStringSync(_healthy);
      await open();
      final other = jsonEncode({..._mine, 'flutter.skin': 'windows'});
      file.writeAsStringSync(other);
      await settings.keep();
      expect(settings.copy.readAsStringSync(), other);
    });

    test('never from a damaged or an empty one', () async {
      file.writeAsStringSync(_healthy);
      await open();
      for (final bytes in [..._damaged.values, utf8.encode('{}')]) {
        file.writeAsBytesSync(bytes);
        await settings.keep();
        expect(settings.copy.readAsStringSync(), _healthy);
      }
      file.deleteSync();
      await settings.keep();
      expect(settings.copy.readAsStringSync(), _healthy);
    });

    test('and one that cannot be written leaves the one before', () async {
      file.writeAsStringSync(_healthy);
      await open();
      block();
      file.writeAsStringSync('{"flutter.themeMode":"light"}');
      await settings.keep();
      expect(settings.copy.readAsStringSync(), _healthy);
    });

    test('also when the new one is locked for a moment', () async {
      file.writeAsStringSync(_healthy);
      final locked = block();
      final done = settings.keep();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      locked.parent.deleteSync(recursive: true);
      await done;
      expect(settings.copy.readAsStringSync(), _healthy);
    });

    test('whole at any moment, with two at work', () async {
      file.writeAsStringSync(_healthy);
      await settings.keep();
      final other = SettingsCopy(file, wait: Duration.zero);
      bool whole() {
        try {
          return settingsIn(settings.copy.readAsBytesSync()) != null;
        } on FileSystemException {
          // Windows: just being renamed. [openSettings] looks again then.
          return Platform.isWindows;
        }
      }

      for (var i = 0; i < 40; i++) {
        file.writeAsStringSync(jsonEncode({..._mine, 'flutter.n': i}));
        settings.changed();
        final work = other.keep();
        expect(whole(), isTrue);
        await work;
        expect(whole(), isTrue);
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await settings.keep();
      expect(settings.copy.readAsBytesSync(), file.readAsBytesSync());
    });

    test('for nobody else to read', () async {
      file.writeAsStringSync(_healthy);
      for (final rights in ['600', '640']) {
        Process.runSync('chmod', [rights, file.path]);
        settings.copy.existsSync() ? settings.copy.deleteSync() : null;
        await settings.keep();
        expect(
          settings.copy.statSync().mode & 0x1ff,
          int.parse(rights, radix: 8),
        );
      }
      // Also the file it is put back as.
      Process.runSync('chmod', ['600', file.path]);
      file.writeAsStringSync('');
      restart();
      expect((await open()).trouble, SettingsTrouble.putBack);
      expect(file.statSync().mode & 0x1ff, 0x180);
    }, skip: !Platform.isLinux);
  });

  group('it takes the place of a file', () {
    for (final MapEntry(key: what, value: bytes) in _damaged.entries) {
      test('that is $what, and that is said once', () async {
        file.writeAsStringSync(_healthy);
        await open();
        final long = DateTime.utc(2026, 1, 5, 8);
        settings.copy.setLastModifiedSync(long);
        file.writeAsBytesSync(bytes);

        restart();
        var start = await open();
        expect(start.trouble, SettingsTrouble.putBack);
        expect(start.stored, isTrue);
        expect(start.copyFrom, long);
        final aside = File(start.path!);
        expect(aside.readAsBytesSync(), bytes);
        expect(aside.uri.pathSegments.last, contains('-damaged-'));
        final p = await SharedPreferences.getInstance();
        expect(p.getString('themeMode'), 'dark');
        expect(p.getString('transfer_tasks'), '[{"id":"nightly"}]');
        expect(settings.copy.readAsStringSync(), _healthy);

        // Ended before it was read: said again. After that, never.
        restart();
        start = await open();
        expect(
          (start.trouble, start.path),
          (SettingsTrouble.putBack, aside.path),
        );
        await settingsTroubleTold();
        restart();
        expect((await open()).trouble, isNull);
        expect(jsonDecode(file.readAsStringSync()), _mine);
        expect(names(), hasLength(3));
      });
    }

    test('but not of a good one, however old that is', () async {
      settings.copy.writeAsStringSync(_healthy);
      const now = '{"flutter.themeMode":"light"}';
      file.writeAsStringSync(now);
      file.setLastModifiedSync(DateTime(2020));
      expect((await open()).trouble, isNull);
      expect(file.readAsStringSync(), now);
      expect(settings.copy.readAsStringSync(), now);
    });

    test('nor of one that another Airclone has repaired meanwhile', () async {
      settings.copy.writeAsStringSync(_healthy);
      const now = '{"flutter.themeMode":"light"}';
      file.writeAsStringSync(now);
      expect(
        await settings.putBack('${folder.path}/aside.json', (_) {}),
        isTrue,
      );
      expect(file.readAsStringSync(), now);
      expect(names(), [
        'shared_preferences-last-good.json',
        'shared_preferences.json',
      ]);
    });

    test('nor of one that is gone: that is how one starts afresh', () async {
      settings.copy.writeAsStringSync(_healthy);
      expect((await open()).trouble, isNull);
      expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
    });

    test('and with a damaged copy it is as without one', () async {
      settings.copy.writeAsStringSync('{"flutter.');
      file.writeAsStringSync('');
      final start = await open();
      expect(start.trouble, SettingsTrouble.setAside);
      expect(File(start.path!).lengthSync(), 0);
    });
  });

  group('scheduled tasks wait after that', () {
    final before = jsonEncode({
      ..._mine,
      'flutter.transfer_tasks': jsonEncode([_sync.toJson()]),
    });

    /// What the scheduler of the opened app starts now.
    Future<(ProviderContainer, List<String>)> tick() async {
      final transfers = _Transfers();
      final c = ProviderContainer(
        overrides: [
          engine.engineControllerProvider.overrideWith(_Engine.new),
          transferServiceProvider.overrideWithValue(transfers),
          taskRunLocksProvider.overrideWithValue(
            TaskRunLocks(baseDir: () async => folder, useNameServer: false),
          ),
          windowsTaskSchedulerProvider.overrideWithValue(
            WindowsTaskScheduler(
              runner: (_, _) async => ProcessResult(0, 1, '', ''),
            ),
          ),
        ],
      );
      addTearDown(c.dispose);
      c.read(schedulerPausedProvider);
      await c.read(tasksProvider.notifier).ready;
      c.read(schedulerProvider.notifier).tick();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      return (c, transfers.started);
    }

    test('until somebody has looked: one can have been deleted', () async {
      file.writeAsStringSync(before);
      await open();
      // Deleted, and the power is gone before the copy is renewed.
      await (await SharedPreferences.getInstance()).setString(
        'transfer_tasks',
        '[]',
      );
      file.writeAsBytesSync(List.filled(200, 0));

      restart();
      final start = await open();
      expect(start.trouble, SettingsTrouble.putBack);
      expect(start.tasksWait, isTrue);
      expect((await tick()).$2, isEmpty);
      final alone = await runHeadlessInProcess(['--run-due']);
      expect(alone.summary.join(), contains('settings put back from a copy'));

      // Closing the message is not yet looking at the tasks.
      await settingsTroubleTold();
      restart();
      expect((await open()).trouble, isNull);
      final (c, started) = await tick();
      expect(started, isEmpty);
      expect(
        c.read(schedulerPausedProvider)!.copyFrom,
        start.copyFrom!.toLocal(),
      );
    });

    test('and run again after Resume', () async {
      settings.copy.writeAsStringSync(before);
      file.writeAsStringSync('');
      await open();
      final (c, started) = await tick();
      expect(started, isEmpty);
      await c.read(schedulerPausedProvider.notifier).resume();
      c.read(schedulerProvider.notifier).tick();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(started, ['sync photos: -> backup:']);
    });

    test('with the reason they already had, if they did', () async {
      final cap = SchedulerPause(
        at: DateTime(2026, 1, 4),
        taskId: 'nightly',
        taskName: 'photos: -> backup:',
        reason: 'too many deletes',
      );
      for (final (stored, name) in [
        (jsonEncode(cap.toJson()), cap.taskName),
        ('not json', 'settings put back from a copy'),
      ]) {
        settings.copy.writeAsStringSync(
          jsonEncode({
            ...jsonDecode(before) as Map<String, dynamic>,
            'flutter.scheduler_paused': stored,
          }),
        );
        file.writeAsStringSync('');
        restart();
        expect((await open()).tasksWait, isTrue);
        final (c, started) = await tick();
        expect(started, isEmpty);
        expect(c.read(schedulerPausedProvider)!.taskName, name);
      }
    });

    test('but with nothing scheduled there is nothing to wait for', () async {
      settings.copy.writeAsStringSync(_healthy);
      file.writeAsStringSync('');
      expect((await open()).tasksWait, isFalse);
      final p = await SharedPreferences.getInstance();
      expect(p.containsKey(kSchedulerPausedKey), isFalse);
    });
  });

  // An Airclone older than 1.3.0 does not know the copy.
  group('when an older Airclone went on with default settings', () {
    final from = DateTime.utc(2026, 1, 5, 8);
    final before = jsonEncode({
      ..._mine,
      'flutter.transfer_tasks': jsonEncode([_sync.toJson()]),
    });
    final defaults = jsonEncode({
      'flutter.$kDamagedSettingsKey': '/data/damaged.json',
      'flutter.themeMode': 'light',
    });
    setUp(() {
      settings.copy.writeAsStringSync(before);
      settings.copy.setLastModifiedSync(from);
      file.writeAsStringSync(defaults);
    });
    List<String> earlier() => [
      for (final n in names())
        if (n.startsWith('shared_preferences-last-good-')) n,
    ];

    test('the copy from before is kept, and named until it is read', () async {
      var start = await open();
      for (var i = 0; i < 2; i++) {
        expect(start.trouble, SettingsTrouble.earlierCopy);
        expect(start.stored, isTrue);
        expect(start.copyFrom, from);
        expect(start.path, endsWith(earlier().single));
        // Nothing is put back unasked, and the copy goes on as always.
        final p = await SharedPreferences.getInstance();
        expect(p.getString('themeMode'), 'light');
        expect(p.getString('transfer_tasks'), isNull);
        expect(settings.copy.readAsBytesSync(), file.readAsBytesSync());
        restart();
        start = await open();
      }
      await settingsTroubleTold();
      restart();
      expect((await open()).trouble, isNull);
      expect(earlier(), hasLength(1));
    });

    test('and put in place by hand it is like one put back', () async {
      File((await open()).path!).renameSync(file.path);
      restart();
      final start = await open();
      expect(start.trouble, SettingsTrouble.putBack);
      expect((start.copyFrom, start.path), (from, '/data/damaged.json'));
      expect(start.tasksWait, isTrue);
      final p = await SharedPreferences.getInstance();
      expect(p.getString('themeMode'), 'dark');
    });

    test('and is not lost when that does not work', () async {
      final full = block();
      expect((await open()).trouble, isNull);
      final p = await SharedPreferences.getInstance();
      await p.setString('themeMode', 'dark');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(settings.copy.readAsStringSync(), before);
      full.parent.deleteSync(recursive: true);
      restart();
      expect((await open()).trouble, SettingsTrouble.earlierCopy);
    });

    test('but one made since then is not from before', () async {
      settings.copy.writeAsStringSync(defaults);
      expect((await open()).trouble, SettingsTrouble.setAside);
      expect(earlier(), isEmpty);
    });
  });

  test('when that does not work both are kept for the next start', () async {
    settings.copy.writeAsStringSync(_healthy);
    file.writeAsStringSync('');
    final full = block();
    final start = await open();
    expect(start.trouble, SettingsTrouble.notPutBack);
    expect(start.stored, isFalse);
    expect(start.path, settings.copy.path);
    expect(start.copyFrom, settings.copy.lastModifiedSync());
    // Nothing of this run is stored.
    final p = await SharedPreferences.getInstance();
    await p.setString('themeMode', 'light');
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(file.lengthSync(), 0);
    expect(settings.copy.readAsStringSync(), _healthy);
    expect(names(), hasLength(3), reason: 'no half of anything');

    full.parent.deleteSync(recursive: true);
    restart();
    expect((await open()).trouble, SettingsTrouble.putBack);
    final then = await SharedPreferences.getInstance();
    expect(then.getString('themeMode'), 'dark');
  });

  test('a copy that is locked is not taken for none', () async {
    settings.copy.writeAsStringSync(_healthy);
    file.writeAsStringSync('');
    final start = await openSettings(
      settings: settings,
      pause: Duration.zero,
      read: (f) => f.path == settings.copy.path
          ? throw const FileSystemException('locked')
          : f.readAsBytes(),
    );
    expect(start.trouble, SettingsTrouble.notPutBack);
    expect(file.lengthSync(), 0);
    expect(settings.copy.readAsStringSync(), _healthy);
  });

  // Windows has no file under a name for the moment in which another is given
  // that name, and a second Airclone can start just then.
  for (final (what, lost) in [
    ('settings file', () => file),
    ('copy', () => settings.copy),
  ]) {
    test('a $what that is gone for a moment is not taken for none', () async {
      settings.copy.writeAsStringSync(_healthy);
      file.writeAsStringSync(what == 'copy' ? '' : _healthy);
      final at = lost().path;
      final away = lost().renameSync('${folder.path}/away');
      var looks = 0;
      final start = await openSettings(
        settings: settings,
        pause: Duration.zero,
        read: (f) async {
          // Back when it is looked for a second time.
          if (f.path == at && ++looks == 2) away.renameSync(at);
          return f.readAsBytesSync();
        },
      );
      expect(start.trouble, what == 'copy' ? SettingsTrouble.putBack : null);
      final p = await SharedPreferences.getInstance();
      expect(p.getString('transfer_tasks'), '[{"id":"nightly"}]');
    });
  }

  test('a run with nobody watching names it and changes nothing', () async {
    settings.copy.writeAsStringSync(_healthy);
    file.writeAsStringSync('');
    final problem = await settingsProblemUnattended(
      file: file,
      pause: Duration.zero,
    );
    expect(problem, contains(settings.copy.path));
    expect(problem, isNot(contains(_secret)));
    expect(file.lengthSync(), 0);
    expect(names(), hasLength(2));
  });

  test('what a run that was cut off has left is removed', () async {
    file.writeAsStringSync(_healthy);
    File left(String name, {int minutes = 0}) => File('${folder.path}/$name')
      ..writeAsStringSync('x')
      ..setLastModifiedSync(
        DateTime.now().subtract(Duration(minutes: minutes)),
      );
    left('shared_preferences.json.12.new', minutes: 60);
    left('shared_preferences.json.34.new');
    left('mine.new', minutes: 60);
    left('shared_preferences.json.new', minutes: 60);
    await settings.tidy();
    expect(names(), [
      'mine.new',
      'shared_preferences.json',
      'shared_preferences.json.34.new',
      'shared_preferences.json.new',
    ]);
  });

  test('nothing that is in it gets into the log', () async {
    final said = <String?>[];
    final before = debugPrint;
    debugPrint = (m, {wrapWidth}) => said.add(m);
    addTearDown(() => debugPrint = before);
    file.writeAsStringSync(_healthy);
    await open();
    file.writeAsStringSync(_healthy.substring(3));
    restart();
    final start = await open();
    expect('${start.path} ${start.copyFrom}', isNot(contains(_secret)));
    expect(said, isEmpty);
  });

  for (final (trouble, title) in [
    (SettingsTrouble.putBack, 'Your settings are back from a copy'),
    (SettingsTrouble.notPutBack, 'Your settings file is damaged'),
    (SettingsTrouble.earlierCopy, 'Airclone started with default settings'),
  ]) {
    testWidgets('the user hears of it: ${trouble.name}', (t) async {
      await t.pumpWidget(
        MaterialApp(theme: AppTheme.light(), home: const Scaffold()),
      );
      showSettingsNotice(
        t.element(find.byType(Scaffold)),
        SettingsStart(
          trouble: trouble,
          path: '/data/x.json',
          copyFrom: DateTime(2026, 1, 5, 14, 20),
        ),
      ).ignore();
      await t.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      // Written as this computer writes dates.
      expect(find.textContaining(RegExp(r'copy.* from .*26')), findsOneWidget);
      expect(find.text('/data/x.json'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
