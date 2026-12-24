/// Starting with a settings file that is damaged, or cannot be opened.
///
/// These run the preferences plugin's own code for Linux over a real file in a
/// temp folder. The one for Windows is the same code with another folder.
library;

import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/engine_mode.dart';
import 'package:airclone/src/state/external_config_backup.dart';
import 'package:airclone/src/state/look_intro.dart';
import 'package:airclone/src/state/scheduler_registration.dart';
import 'package:airclone/src/state/settings_controller.dart';
import 'package:airclone/src/state/settings_copy.dart';
import 'package:airclone/src/state/scheduler_pause.dart';
import 'package:airclone/src/state/settings_file.dart';
import 'package:airclone/src/state/tasks_controller.dart';
import 'package:airclone/src/state/windows_task_scheduler.dart';
import 'package:airclone/src/webui/webui_controller.dart';
import 'package:flutter/foundation.dart' show Uint8List, debugPrint;
import 'package:flutter/material.dart' show ThemeMode, SelectableText;
import 'package:flutter/services.dart' show LogicalKeyboardKey, MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_linux/path_provider_linux.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_linux/shared_preferences_linux.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'support/shell_harness.dart';

class _Folder extends PathProviderLinux {
  _Folder(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

const _secret = 'hunter2-not-for-logs';

/// What a user had: a task, a dark theme, and engine flags with a password.
final String _healthy = jsonEncode({
  'flutter.themeMode': 'dark',
  'flutter.engineMode': 'binary',
  'flutter.engine_flags': '--http-proxy http://me:$_secret@proxy',
});

final _damaged = <String, List<int>>{
  'empty': const [],
  'cut off': utf8.encode(_healthy.substring(0, _healthy.length - 9)),
  'zero bytes': List.filled(200, 0),
  'not text': const [0xff, 0xfe, 0x00, 0xc3, 0x28],
  'a list': utf8.encode('["$_secret"]'),
  'a number': utf8.encode('5'),
  'an entry without a value': utf8.encode('{"flutter.themeMode":null}'),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late File file;
  // The copy it makes is in `settings_copy_test.dart`.
  late SettingsCopy settings;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('airclone_settings_');
    file = File('${folder.path}/shared_preferences.json');
    settings = SettingsCopy(file);
    SharedPreferences.resetStatic();
    SharedPreferencesStorePlatform.instance = SharedPreferencesLinux()
      ..pathProvider = _Folder(folder.path);
  });
  tearDown(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.keep();
    folder.deleteSync(recursive: true);
  });

  ProviderContainer app() {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    return c;
  }

  group('the settings the engine waits for', () {
    for (final MapEntry(key: what, value: bytes) in _damaged.entries) {
      test('are there when the file is $what', () async {
        file.writeAsBytesSync(bytes);
        final c = app();
        await c.read(settingsControllerProvider.notifier).ensureLoaded();
        expect(c.read(settingsControllerProvider).themeMode, ThemeMode.system);
      });
    }

    test('are there when one of them has another type', () async {
      file.writeAsStringSync(
        '{"flutter.themeMode":5,"flutter.rclonePath":[1],'
        '"flutter.configPath":true,"flutter.engineMode":"binary"}',
      );
      final c = app();
      await c.read(settingsControllerProvider.notifier).ensureLoaded();
      final s = c.read(settingsControllerProvider);
      expect(s.themeMode, ThemeMode.system);
      expect(s.rclonePathOverride, '');
      expect(s.configPathOverride, isNull);
      expect(s.engineMode, EngineMode.binary, reason: 'the others are kept');
    });
  });

  List<File> files() => [
    for (final f in folder.listSync().whereType<File>())
      if (!RegExp(r'(-last-good\.json|\.new)$').hasMatch(f.path)) f,
  ];
  Future<SettingsStart> open({ReadFile? read}) => read == null
      ? openSettings(settings: settings, pause: Duration.zero)
      : openSettings(settings: settings, pause: Duration.zero, read: read);

  group('opening the settings', () {
    test('that are fine changes nothing', () async {
      file.writeAsStringSync(_healthy);
      final start = await open();
      expect(start.trouble, isNull);
      expect(start.stored, isTrue);
      expect(file.readAsStringSync(), _healthy);
      expect(files(), hasLength(1));
      final p = await SharedPreferences.getInstance();
      expect(p.getString('themeMode'), 'dark');
    });

    test('for the first time says nothing', () async {
      final start = await open();
      expect(start.trouble, isNull);
      expect(files(), isEmpty);
    });

    for (final MapEntry(key: what, value: bytes) in _damaged.entries) {
      test('from a file that is $what keeps it as a copy, once', () async {
        file.writeAsBytesSync(bytes);
        final start = await open();
        expect(start.trouble, SettingsTrouble.setAside);
        expect(start.stored, isTrue);
        final copy = File(start.path!);
        expect(copy.parent.path, file.parent.path);
        expect(copy.path, isNot(file.path));
        expect(copy.readAsBytesSync(), bytes);

        // Changes are stored again, and the copy stays as it is.
        final p = await SharedPreferences.getInstance();
        await p.setString('themeMode', 'light');
        expect(jsonDecode(file.readAsStringSync()), {
          'flutter.themeMode': 'light',
          'flutter.$kDamagedSettingsKey': copy.path,
        });
        expect(copy.readAsBytesSync(), bytes);

        // Ended before it was read: said again. After that, never.
        expect((await open()).path, copy.path);
        await settingsTroubleTold();
        expect((await open()).trouble, isNull);
        expect(files(), hasLength(2));
      });
    }

    test('damaged twice in a second keeps both copies', () async {
      for (var i = 0; i < 2; i++) {
        SharedPreferences.resetStatic();
        SharedPreferencesStorePlatform.instance = SharedPreferencesLinux()
          ..pathProvider = _Folder(folder.path);
        file.writeAsStringSync('broken $i');
        await open();
      }
      final kept = [
        for (final f in files())
          if (f.path.contains('-damaged-')) f.readAsStringSync(),
      ];
      expect(kept, unorderedEquals(['broken 0', 'broken 1']));
    });

    test('while another Airclone writes them waits for the end', () async {
      file.writeAsStringSync(_healthy);
      var reads = 0;
      final start = await open(
        read: (f) async => ++reads < 3
            ? utf8.encode(_healthy.substring(0, 40 * (reads - 1)))
            : f.readAsBytes(),
      );
      expect(start.trouble, isNull);
      expect(files(), hasLength(1));
    });

    test('that are locked for a moment waits', () async {
      file.writeAsStringSync(_healthy);
      var reads = 0;
      final start = await open(
        read: (f) async => ++reads < 3
            ? throw const FileSystemException('busy')
            : f.readAsBytes(),
      );
      expect(start.trouble, isNull);
      final p = await SharedPreferences.getInstance();
      expect(p.getString('themeMode'), 'dark');
    });

    test('that are half written when the lock ends are not damaged', () async {
      file.writeAsStringSync(_healthy);
      var reads = 0;
      final start = await open(
        read: (_) async => ++reads < 5
            ? throw const FileSystemException('busy')
            : Uint8List(0),
      );
      expect(start.trouble, SettingsTrouble.unreadable);
      expect(file.readAsStringSync(), _healthy);
      expect(files(), hasLength(1));
    });

    test('that another program is still writing are not damaged', () async {
      file.writeAsStringSync(_healthy);
      var reads = 0;
      final start = await open(
        read: (_) async => utf8.encode(_healthy.substring(0, 9 * ++reads)),
      );
      expect(start.trouble, SettingsTrouble.unreadable);
      expect(file.readAsStringSync(), _healthy);
      expect(files(), hasLength(1));
    });

    test('that were emptied just before the plugin read them', () async {
      file.writeAsStringSync(_healthy);
      final start = await open(
        read: (f) async {
          final bytes = await f.readAsBytes();
          f.writeAsBytesSync(const []);
          return bytes;
        },
      );
      expect(start.trouble, SettingsTrouble.unreadable);
      // The other program writes the rest, and this run does not undo that.
      file.writeAsStringSync(_healthy);
      final p = await SharedPreferences.getInstance();
      await p.setString('themeMode', 'light');
      expect(file.readAsStringSync(), _healthy);
    });

    test('says where the copy is when the new store fails too', () async {
      SharedPreferencesStorePlatform.instance = _Broken();
      file.writeAsStringSync('broken');
      final start = await open();
      expect(start.trouble, SettingsTrouble.setAside);
      expect(File(start.path!).readAsStringSync(), 'broken');
    });

    Future<void> isLeftAlone(SettingsStart start) async {
      expect(start.trouble, SettingsTrouble.unreadable);
      expect(start.path, file.path);
      expect(start.stored, isFalse);
      final p = await SharedPreferences.getInstance();
      expect(p.getKeys(), isEmpty);
      await p.setString('themeMode', 'light');
      expect(p.getString('themeMode'), 'light');
    }

    test('that stay locked starts without, and never writes', () async {
      file.writeAsStringSync(_healthy);
      await isLeftAlone(
        await open(read: (_) => throw const FileSystemException('locked')),
      );
      expect(file.readAsStringSync(), _healthy);
      expect(files(), hasLength(1));
    });

    test('that Windows has locked, for real', () async {
      file.writeAsStringSync(_healthy);
      final other = file.openSync(mode: FileMode.append);
      other.lockSync(FileLock.exclusive);
      await isLeftAlone(await open());
      other.closeSync();
      expect(file.readAsStringSync(), _healthy);
      expect(files(), hasLength(1));
    }, skip: !Platform.isWindows);

    test('from a store the system owns and cannot read', () async {
      SharedPreferencesStorePlatform.instance = _Broken();
      final start = await openSettings();
      expect(start.trouble, SettingsTrouble.unreadable);
      expect(start.path, isNull);
      final p = await SharedPreferences.getInstance();
      expect(p.getKeys(), isEmpty);
    });

    test('puts nothing that was in them into the log', () async {
      final said = <String?>[];
      final before = debugPrint;
      debugPrint = (m, {wrapWidth}) => said.add(m);
      addTearDown(() => debugPrint = before);
      for (final bytes in _damaged.values) {
        file.writeAsBytesSync(bytes);
        final start = await open();
        expect('${start.path}', isNot(contains(_secret)));
        expect(
          await settingsProblemUnattended(file: file, pause: Duration.zero),
          isNot(contains(_secret)),
        );
      }
      expect(said, isEmpty);
    });
  });

  test(
    'a run with nobody watching does not start, and changes nothing',
    () async {
      Future<String?> problem({ReadFile? read}) => read == null
          ? settingsProblemUnattended(file: file, pause: Duration.zero)
          : settingsProblemUnattended(
              file: file,
              pause: Duration.zero,
              read: read,
            );
      expect(await problem(), isNull);
      for (final bytes in _damaged.values) {
        file.writeAsBytesSync(bytes);
        expect(await problem(), contains('damaged'));
        expect(file.readAsBytesSync(), bytes);
      }
      file.writeAsStringSync(_healthy);
      expect(
        await problem(read: (_) => throw const FileSystemException('locked')),
        contains('cannot be opened'),
      );
      // The next run, which has read nothing yet.
      SharedPreferences.resetStatic();
      SharedPreferencesStorePlatform.instance = SharedPreferencesLinux()
        ..pathProvider = _Folder(folder.path);
      expect(await problem(), isNull);
      expect(files(), hasLength(1));
    },
  );

  test(
    'nor when the file is emptied just before the plugin reads it',
    () async {
      file.writeAsStringSync(_healthy);
      final problem = await settingsProblemUnattended(
        file: file,
        pause: Duration.zero,
        read: (f) async {
          final bytes = await f.readAsBytes();
          f.writeAsBytesSync(const []);
          return bytes;
        },
      );
      expect(problem, contains('cannot be read'));
    },
  );

  test('after damage nothing starts by itself', () async {
    file.writeAsBytesSync(_damaged['cut off']!);
    await open();
    final c = app();
    await c.read(tasksProvider.notifier).ready;
    await c.read(webUiControllerProvider.notifier).ensureLoaded();
    expect(c.read(tasksProvider), isEmpty);
    expect(c.read(webUiControllerProvider).running, isFalse);
    expect(c.read(webUiControllerProvider).options.isLoopback, isTrue);
    expect(c.read(externalBackupProvider).enabled, isFalse);
  });

  group('the scheduled tasks Windows has', () {
    Future<List<List<String>>> asked(SettingsStart start) async {
      SharedPreferences.setMockInitialValues({});
      final calls = <List<String>>[];
      final c = ProviderContainer(
        overrides: [settingsStartProvider.overrideWithValue(start)],
      );
      addTearDown(c.dispose);
      await reconcileRegistrations(
        notifier: c.read(tasksProvider.notifier),
        readTasks: () => c.read(tasksProvider),
        os: WindowsTaskScheduler(
          runner: (_, args) async {
            calls.add(args);
            return ProcessResult(0, 1, '', '');
          },
        ),
        pollMinutes: 15,
      );
      return calls;
    }

    test('are left alone while the settings cannot be read', () async {
      expect(
        await asked(const SettingsStart(trouble: SettingsTrouble.unreadable)),
        isEmpty,
      );
      expect(await asked(const SettingsStart()), isNotEmpty);
    }, skip: !Platform.isWindows);
  });

  group('the user', () {
    testWidgets('is told what happened and where the copy is', (tester) async {
      await pumpApp(
        tester,
        prefs: {kDamagedSettingsKey: '/data/copy.json'},
        overrides: [
          settingsStartProvider.overrideWithValue(
            const SettingsStart(
              trouble: SettingsTrouble.setAside,
              path: '/data/copy.json',
            ),
          ),
        ],
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Airclone started with default settings'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(SelectableText, '/data/copy.json'),
        findsOneWidget,
      );
      final p = await SharedPreferences.getInstance();
      // A click beside it must not count as read: it is said only once.
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(find.text('OK'), findsOneWidget);
      expect(p.containsKey(kDamagedSettingsKey), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(p.containsKey(kDamagedSettingsKey), isFalse);
    }, variant: shellPlatform);

    for (final look in [true, false]) {
      testWidgets('can go from there to the paused tasks: $look', (t) async {
        final from = DateTime(2026, 1, 5, 14, 20);
        await pumpApp(
          t,
          prefs: {
            kPutBackSettingsKey: '${from.toIso8601String()}|/data/x.json',
            kSchedulerPausedKey: jsonEncode(
              SchedulerPause.putBack(from).toJson(),
            ),
          },
          overrides: [
            settingsStartProvider.overrideWithValue(
              SettingsStart(
                trouble: SettingsTrouble.putBack,
                path: '/data/x.json',
                copyFrom: from,
                tasksWait: true,
              ),
            ),
          ],
        );
        await t.pumpAndSettle();
        expect(
          find.textContaining('scheduled tasks are paused'),
          findsOneWidget,
        );
        await t.tap(find.text(look ? 'Show my tasks' : 'Later'));
        await t.pumpAndSettle();
        expect(
          find.text('Scheduling is paused'),
          look ? findsOneWidget : findsNothing,
        );
        final p = await SharedPreferences.getInstance();
        expect(p.containsKey(kPutBackSettingsKey), isFalse);
        expect(p.containsKey(kSchedulerPausedKey), isTrue);
      }, variant: shellPlatform);
    }

    testWidgets('is told before the look page, which comes after it', (
      tester,
    ) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('airclone/window'),
        (call) async => call.method == 'startedHidden' ? false : null,
      );
      await pumpApp(
        tester,
        overrides: [
          lookSystemProvider.overrideWithValue(LookSystem.linux),
          deviceFormProvider.overrideWith(_Desktop.new),
          // Nobody is asked before Windows Style is finished.
          layoutStatusProvider.overrideWithValue(
            (_, _) => LayoutStatus.confirmed,
          ),
          lookStartProvider.overrideWithValue(
            const LookStart(isNew: false, seen: 0),
          ),
          settingsStartProvider.overrideWithValue(
            const SettingsStart(trouble: SettingsTrouble.unreadable),
          ),
        ],
      );
      await tester.pumpAndSettle();
      final notice = find.text('Your settings could not be opened');
      final page = find.byTooltip('Close without changing anything');
      expect(notice, findsOneWidget);
      expect(page, findsNothing);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(notice, findsNothing);
      expect(page, findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('hears nothing when all is well', (tester) async {
      await pumpApp(tester);
      await tester.pumpAndSettle();
      expect(find.text('OK'), findsNothing);
    }, variant: shellPlatform);
  });
}

class _Desktop extends DeviceFormController {
  @override
  DeviceForm build() => DeviceForm.desktop;
}

class _Broken extends SharedPreferencesStorePlatform {
  @override
  Future<Map<String, Object>> getAll() => throw StateError(_secret);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
