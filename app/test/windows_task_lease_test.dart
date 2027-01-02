import 'dart:convert' show jsonEncode;
import 'dart:io' show File, Platform, ProcessResult;

import 'package:airclone/src/headless/headless_runner.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/registration_policy.dart';
import 'package:airclone/src/state/scheduler_pause.dart';
import 'package:airclone/src/state/scheduler_registration.dart';
import 'package:airclone/src/state/task_schedule.dart';
import 'package:airclone/src/state/tasks_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/state/windows_task_scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What is left in Windows after Airclone is removed, and what must never go
/// while it is still used: the end date of an entry, who renews it, and which
/// copy of Airclone an entry belongs to.
const _daily = TaskSchedule(kind: ScheduleKind.daily, hour: 9, minute: 0);
const _interval = TaskSchedule(
  kind: ScheduleKind.interval,
  intervalMinutes: 120,
);

const _family = 'Example.Airclone_abcdefghjkmnp';
const _alias =
    r'C:\Users\me\AppData\Local\Microsoft\WindowsApps'
    '\\$_family\\airclone.exe';
const _versioned =
    r'C:\Program Files\WindowsApps'
    r'\Example.Airclone_1.2.0.0_x64__abcdefghjkmnp\airclone.exe';

const _portable = WindowsCopy(command: r'D:\Tools\Airclone\airclone.exe');
const _installed = WindowsCopy(
  command: r'C:\Users\me\AppData\Local\Programs\Airclone\airclone.exe',
  leased: false,
);
const _store = WindowsCopy(command: _alias, packageFamily: _family);

final _today = DateTime(2027, 3, 1, 12);

TransferTask _task(String id, TaskSchedule schedule, {bool closed = true}) =>
    TransferTask(
      id: id,
      name: id,
      srcFs: 'a:',
      srcLabel: 'a:',
      dstFs: 'b:',
      dstLabel: 'b:',
      options: const TransferOptions(mode: TransferMode.copy),
      schedule: schedule,
      runWhileClosed: closed,
    );

/// A Task Scheduler that keeps what it is given, by full name.
class _FakeWindows {
  _FakeWindows([Map<String, String>? entries]) : entries = {...?entries};
  final Map<String, String> entries;
  final writes = <String>[];
  bool refuseWrites = false;

  Future<ProcessResult> run(String exe, List<String> args) async {
    ProcessResult ok([String out = '']) => ProcessResult(0, 0, out, '');
    ProcessResult no() => ProcessResult(0, 1, '', 'ERROR');
    if (args.first == '/Query' && !args.contains('/TN')) {
      return ok(entries.keys.map((n) => '"\\$n","","Ready"').join('\r\n'));
    }
    final name = args[args.indexOf('/TN') + 1];
    switch (args.first) {
      case '/Query':
        final xml = entries[name];
        return xml == null ? no() : ok(xml);
      case '/Delete':
        return entries.remove(name) == null ? no() : ok();
      case '/Create':
        if (refuseWrites) return no();
        final bytes = File(args[args.indexOf('/XML') + 1]).readAsBytesSync();
        entries[name] = String.fromCharCodes([
          for (var i = 2; i < bytes.length; i += 2)
            bytes[i] | (bytes[i + 1] << 8),
        ]);
        writes.add(name);
        return ok();
    }
    return no();
  }

  /// Deletes what Windows would have deleted by [now].
  void expire(DateTime now) => entries.removeWhere((_, xml) {
    final end = RegExp('<EndBoundary>(.*?)<').firstMatch(xml)?.group(1);
    return end != null &&
        xml.contains('<DeleteExpiredTaskAfter>') &&
        DateTime.parse(end).isBefore(now);
  });
}

WindowsTaskScheduler _scheduler(
  _FakeWindows windows,
  WindowsCopy copy, {
  DateTime? now,
  bool storeInstalled = true,
}) => WindowsTaskScheduler(
  runner: windows.run,
  copy: copy,
  now: () => now ?? _today,
  packageInstalled: (family) => storeInstalled && family == _family,
);

/// What Windows stores when the user picks Disable, for the entry
/// ("Settings") or for its trigger ("Triggers").
String _switchedOff(String xml, {String section = 'Settings'}) =>
    xml.replaceFirstMapped(
      RegExp('<$section>.*?</$section>', dotAll: true),
      (m) => m[0]!.replaceFirst('<Enabled>true<', '<Enabled>false<'),
    );

/// The two switches of an entry: its trigger's, then its own.
List<String?> _switches(String xml) => [
  for (final m in RegExp('<Enabled>(.*?)</Enabled>').allMatches(xml)) m[1],
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => EngineController.unattended = false);
  final notWindows = Platform.isWindows ? false : 'schtasks is Windows-only';

  group('the definition', () {
    String exact(DateTime? end, [TaskSchedule schedule = _daily]) =>
        buildTaskXml(
          schedule: schedule,
          id: 'n',
          exePath: _alias,
          leaseEnd: end,
        );
    String poller(DateTime? end) =>
        buildDueRunnerXml(intervalMinutes: 15, exePath: _alias, leaseEnd: end);
    const weekly = TaskSchedule(kind: ScheduleKind.weekly, weekdays: [1]);

    test('a leased entry ends, and Windows deletes it then', () {
      final end = DateTime(2027, 8, 28, 12, 30);
      for (final xml in [
        exact(end),
        exact(end, weekly),
        exact(end, _interval),
        poller(end),
      ]) {
        // The schema's order inside a trigger: start, end, enabled.
        expect(
          xml,
          matches(
            RegExp(
              '</StartBoundary><EndBoundary>2027-08-28T00:00:00</EndBoundary>'
              '<Enabled>',
            ),
          ),
        );
        expect(xml, contains('<DeleteExpiredTaskAfter>PT0S<'));
        expect(xml, isNot(contains('%AIRCLONE')));
      }
    });

    test('without a lease nothing about an entry changes', () {
      for (final xml in [exact(null), poller(null)]) {
        expect(xml, isNot(contains('EndBoundary')));
        expect(xml, isNot(contains('DeleteExpiredTaskAfter')));
        expect(xml, isNot(contains('%AIRCLONE')));
      }
    });

    test('the fingerprint knows the lease but not its date', () {
      final a = definitionFingerprint(exact(DateTime(2027, 8, 28)));
      expect(definitionFingerprint(exact(DateTime(2028, 1, 1))), a);
      expect(definitionFingerprint(exact(null)), isNot(a));
    });

    test('a lease is renewed below five months, or when it is not there', () {
      bool due(int days) =>
          leaseNeedsRenewal(exact(_today.add(Duration(days: days))), _today);
      expect(due(180), isFalse);
      expect(due(151), isFalse);
      expect(due(149), isTrue);
      expect(due(-3), isTrue);
      expect(leaseNeedsRenewal(exact(null), _today), isTrue);
      expect(
        leaseNeedsRenewal('<EndBoundary>soon</EndBoundary>', _today),
        isTrue,
      );
      // A clock that is wrong and too early must not shorten it.
      expect(
        leaseNeedsRenewal(
          exact(_today.add(const Duration(days: 180))),
          DateTime(2009),
        ),
        isFalse,
      );
    });
  });

  group('which copy an entry belongs to', () {
    String entry(String command) =>
        buildTaskXml(schedule: _daily, id: 'n', exePath: command);

    test('the alias and the versioned path name the same package', () {
      expect(packageFamilyOfEntry(entry(_alias)), _family);
      expect(packageFamilyOfEntry(entry(_versioned)), _family);
      expect(packageFamilyOfEntry(entry(_portable.command)), isNull);
      expect(packageFamilyOfEntry(entry(_installed.command)), isNull);
      expect(packageFamilyOfEntry(''), isNull);
    });

    test('the Store copy starts its alias, if Windows has it', () {
      String command({String? family = _family, bool there = true}) =>
          storeCommand(
            family: family,
            localAppData: r'C:\Users\me\AppData\Local',
            program: _versioned,
            exists: (path) => there && path == _alias,
          );
      expect(command(), _alias);
      expect(command(there: false), _versioned);
      expect(command(family: null), _versioned);
    });

    test('two shared jobs never wake in the same minute', () {
      for (final a in kPollMinuteChoices) {
        for (final b in kPollMinuteChoices) {
          final portable = {
            for (var m = _portable.pollStartMinute; m < 1440; m += a) m,
          };
          final store = {
            for (var m = _store.pollStartMinute; m < 1440; m += b) m,
          };
          expect(portable.intersection(store), isEmpty, reason: '$a and $b');
        }
      }
    });

    test('the uninstaller never puts its folder between quotes', () {
      // A quote in the folder's name, straight or curly, would end the string
      // and the command would remove nothing.
      final script = File(
        'windows/installer/airclone.iss',
      ).readAsStringSync().replaceAll('\r\n', '\n');
      for (final (name, next) in [
        (
          'procedure TerminateProcessesInAppDir;',
          'function InitializeUninstall',
        ),
        (
          'procedure RemoveScheduledTasks;',
          'procedure CurUninstallStepChanged',
        ),
      ]) {
        final all = script.substring(
          script.indexOf(name),
          script.indexOf(next),
        );
        final body = all.replaceAll(RegExp(r'^ *//.*$', multiLine: true), '');
        expect(
          body,
          contains(
            ".StartsWith(' +\n    PowerShellText(ExpandConstant('{app}\\')) +",
          ),
          reason: name,
        );
        expect('{app}'.allMatches(body), hasLength(1), reason: name);
        // By its whole path: this can run as administrator.
        expect(body, contains('Exec(PowerShellExe,'), reason: name);
      }
      expect(script, isNot(contains("Exec('powershell")));
    });

    test('the alias in the package has the name the code looks for', () {
      expect(
        File('pubspec.yaml').readAsStringSync(),
        contains(RegExp(r'^  execution_alias: airclone$', multiLine: true)),
      );
    });
  });

  group('while Airclone is used', () {
    final tasks = [_task('nightly', _daily), _task('often', _interval)];

    test('a used entry never runs out, an unused one does', () async {
      final w = _FakeWindows();
      await _scheduler(w, _portable).reconcile(tasks: tasks, pollMinutes: 15);
      expect(w.entries, hasLength(2));

      // Two years in which only the daily entry runs, and nobody opens the
      // app. The shared job stands for the one that is never started again.
      var now = _today;
      for (var day = 0; day < 730; day++) {
        now = now.add(const Duration(days: 1));
        w.expire(now);
        await _scheduler(
          w,
          _portable,
          now: now,
        ).renewLease('nightly', tasks: tasks, pollMinutes: 15);
      }
      expect(w.entries.keys, [r'Airclone\nightly']);
      // About once a month, not every day.
      expect(w.writes.length, inInclusiveRange(24, 28));
    }, skip: notWindows);

    test('five months switched off are survived', () async {
      final w = _FakeWindows();
      await _scheduler(w, _store).reconcile(tasks: tasks, pollMinutes: 15);
      // The worst case: the last run was just before a renewal.
      final lastRun = _today.add(const Duration(days: 29));
      await _scheduler(
        w,
        _store,
        now: lastRun,
      ).renewLease('nightly', tasks: tasks, pollMinutes: 15);
      w.expire(lastRun.add(const Duration(days: 149)));
      expect(w.entries, hasLength(2));
    }, skip: notWindows);

    test('opening the app brings back an entry that did run out', () async {
      final w = _FakeWindows();
      await _scheduler(w, _store).reconcile(tasks: tasks, pollMinutes: 15);
      final later = _today.add(const Duration(days: 400));
      w.expire(later);
      expect(w.entries, isEmpty);
      await _scheduler(
        w,
        _store,
        now: later,
      ).reconcile(tasks: tasks, pollMinutes: 15);
      expect(w.entries, hasLength(2));
    }, skip: notWindows);

    test('opening the app renews only a lease that runs down', () async {
      final w = _FakeWindows();
      Future<void> open(int days) => _scheduler(
        w,
        _portable,
        now: _today.add(Duration(days: days)),
      ).reconcile(tasks: tasks, pollMinutes: 15);
      await open(0);
      w.writes.clear();
      await open(20);
      expect(w.writes, isEmpty);
      await open(40);
      expect(w.writes, hasLength(2));
    }, skip: notWindows);

    test('a background run renews even while schedules are paused', () async {
      final pause = SchedulerPause(
        at: _today,
        taskId: 'often',
        taskName: 'a: to b:',
        reason: 'too many deletes',
      );
      SharedPreferences.setMockInitialValues({
        'transfer_tasks': jsonEncode([for (final t in tasks) t.toJson()]),
        'scheduler_paused': jsonEncode(pause.toJson()),
        'scheduler_poll_minutes': 30,
      });
      const poller = 'Airclone\\$kDueRunnerTaskName';
      final w = _FakeWindows({poller: '<Task/>'});
      final out = await runHeadlessInProcess(
        ['--run-due'],
        testContainer: ProviderContainer(
          overrides: [
            windowsTaskSchedulerProvider.overrideWithValue(
              _scheduler(w, _portable),
            ),
          ],
        ),
      );
      expect(out.summary.join(), contains('paused'));
      expect(w.writes, [poller]);
      expect(leaseNeedsRenewal(w.entries[poller]!, _today), isFalse);
      expect(w.entries[poller], contains('<Interval>PT30M<'));
    }, skip: notWindows);

    test('a run renews nothing that is not wanted or not there', () async {
      final off = [_task('nightly', _daily, closed: false)];
      final w = _FakeWindows();
      await _scheduler(
        w,
        _portable,
      ).renewLease('nightly', tasks: tasks, pollMinutes: 15);
      expect(w.entries, isEmpty, reason: 'started by hand, never registered');
      w.entries[r'Airclone\nightly'] = '<Task/>';
      await _scheduler(
        w,
        _portable,
      ).renewLease('nightly', tasks: off, pollMinutes: 15);
      await _scheduler(
        w,
        _portable,
      ).renewLease('nightly', tasks: const [], pollMinutes: 15);
      expect(w.writes, isEmpty);
    }, skip: notWindows);

    test(
      'the installed copy has no lease: its uninstaller cleans up',
      () async {
        final w = _FakeWindows();
        final s = _scheduler(w, _installed);
        await s.reconcile(tasks: tasks, pollMinutes: 15);
        await s.renewLease('nightly', tasks: tasks, pollMinutes: 15);
        expect(w.writes, hasLength(2));
        expect(w.entries.values.join(), isNot(contains('EndBoundary')));
      },
      skip: notWindows,
    );
  });

  group('an entry the user disabled in Task Scheduler', () {
    final tasks = [_task('nightly', _daily), _task('often', _interval)];
    const nightly = r'Airclone\nightly';
    const poller = 'Airclone\\$kDueRunnerTaskName';
    final later = _today.add(const Duration(days: 40));

    /// Both kinds of entry, written today and then switched off.
    Future<_FakeWindows> disabled(String section) async {
      final w = _FakeWindows();
      await _scheduler(w, _portable).reconcile(tasks: tasks, pollMinutes: 15);
      w.entries.updateAll((_, xml) => _switchedOff(xml, section: section));
      w.writes.clear();
      return w;
    }

    for (final (section, switches) in [
      ('Settings', ['true', 'false']),
      ('Triggers', ['false', 'true']),
    ]) {
      test('is renewed and stays off ($section)', () async {
        final w = await disabled(section);
        await _scheduler(
          w,
          _portable,
          now: later,
        ).reconcile(tasks: tasks, pollMinutes: 15);
        expect(w.writes.toSet(), {nightly, poller});
        for (final xml in w.entries.values) {
          expect(_switches(xml), switches);
          expect(leaseNeedsRenewal(xml, later), isFalse);
        }
      }, skip: notWindows);
    }

    test('stays off when a run started by hand renews it', () async {
      final w = await disabled('Triggers');
      await _scheduler(
        w,
        _portable,
        now: later,
      ).renewLease('nightly', tasks: tasks, pollMinutes: 15);
      expect(w.writes, [nightly]);
      expect(_switches(w.entries[nightly]!), ['false', 'true']);
    }, skip: notWindows);

    test('stays off when an update writes it differently', () async {
      final w = _FakeWindows({
        nightly: _switchedOff(
          buildTaskXml(
            schedule: _daily,
            id: 'nightly',
            exePath: _portable.command,
          ),
        ),
      });
      await _scheduler(
        w,
        _portable,
      ).reconcile(tasks: [_task('nightly', _daily)], pollMinutes: 15);
      expect(w.writes, [nightly]);
      expect(_switches(w.entries[nightly]!), ['true', 'false']);
    }, skip: notWindows);

    test('stays off when the Store copy moves it to its own folder', () async {
      final w = _FakeWindows({
        nightly: _switchedOff(
          buildTaskXml(schedule: _daily, id: 'nightly', exePath: _versioned),
        ),
        poller: _switchedOff(
          buildDueRunnerXml(intervalMinutes: 15, exePath: _versioned),
        ),
      });
      await _scheduler(w, _store).reconcile(tasks: tasks, pollMinutes: 15);
      expect(w.entries.keys.toSet(), {
        r'Airclone Store\nightly',
        'Airclone Store\\$kDueRunnerTaskName',
      });
      for (final xml in w.entries.values) {
        expect(_switches(xml), ['true', 'false']);
      }
    }, skip: notWindows);

    test('is switched on again by saving its schedule in Airclone', () async {
      final w = await disabled('Settings');
      await _scheduler(
        w,
        _portable,
      ).reconcile(tasks: tasks, pollMinutes: 15, refresh: {'nightly'});
      expect(w.writes, [nightly]);
      expect(_switches(w.entries[nightly]!), ['true', 'true']);
    }, skip: notWindows);
  });

  group('an update from 1.2.0', () {
    /// What 1.2.0 wrote: one folder for every copy, no end date.
    Map<String, String> old(String command) => {
      r'Airclone\nightly': buildTaskXml(
        schedule: _daily,
        id: 'nightly',
        exePath: command,
      ),
      'Airclone\\$kDueRunnerTaskName': buildDueRunnerXml(
        intervalMinutes: 15,
        exePath: command,
      ),
    };
    final tasks = [_task('nightly', _daily), _task('often', _interval)];

    test('portable: the entries get an end date', () async {
      final w = _FakeWindows(old(_portable.command));
      await _scheduler(w, _portable).reconcile(tasks: tasks, pollMinutes: 15);
      expect(w.entries, hasLength(2));
      for (final xml in w.entries.values) {
        expect(leaseNeedsRenewal(xml, _today), isFalse);
      }
    }, skip: notWindows);

    test('portable: a background run alone does it too', () async {
      final w = _FakeWindows(old(_portable.command));
      await _scheduler(
        w,
        _portable,
      ).renewLease('nightly', tasks: tasks, pollMinutes: 15);
      expect(w.writes, [r'Airclone\nightly']);
    }, skip: notWindows);

    test('installed: nothing is written at all', () async {
      final w = _FakeWindows(old(_installed.command));
      await _scheduler(w, _installed).reconcile(tasks: tasks, pollMinutes: 15);
      expect(w.writes, isEmpty);
      expect(w.entries, hasLength(2));
    }, skip: notWindows);

    test('Store: they move to its folder and start the alias', () async {
      final w = _FakeWindows(old(_versioned));
      await _scheduler(w, _store).reconcile(tasks: tasks, pollMinutes: 15);
      expect(w.entries.keys.toSet(), {
        r'Airclone Store\nightly',
        'Airclone Store\\$kDueRunnerTaskName',
      });
      for (final xml in w.entries.values) {
        expect(xml, contains('<Command>$_alias</Command>'));
      }
    }, skip: notWindows);

    test('Store: a refused write keeps the old entries', () async {
      final before = old(_versioned);
      final w = _FakeWindows(before)..refuseWrites = true;
      final r = await _scheduler(
        w,
        _store,
      ).reconcile(tasks: tasks, pollMinutes: 15);
      expect(r.ok, isFalse);
      expect(w.entries, before);
    }, skip: notWindows);

    test(
      'Store: an entry in the old folder still counts as opted in',
      () async {
        SharedPreferences.setMockInitialValues({});
        final c = ProviderContainer();
        addTearDown(c.dispose);
        final notifier = c.read(tasksProvider.notifier);
        await notifier.ready;
        await notifier.replaceAll([_task('nightly', _daily, closed: false)]);
        final w = _FakeWindows(old(_versioned));
        await reconcileRegistrations(
          notifier: notifier,
          readTasks: () => c.read(tasksProvider),
          os: _scheduler(w, _store),
          pollMinutes: 15,
          seed: true,
        );
        expect(c.read(tasksProvider).single.runWhileClosed, isTrue);
        expect(w.entries.keys, [r'Airclone Store\nightly']);
      },
      skip: notWindows,
    );
  });

  group('the Store copy beside a portable one', () {
    test('neither takes the other\'s entries for leftovers', () async {
      final w = _FakeWindows();
      final storeTasks = [
        _task('s-daily', _daily),
        _task('s-often', _interval),
      ];
      final portableTasks = [_task('p-daily', _daily)];
      for (var i = 0; i < 2; i++) {
        await _scheduler(
          w,
          _store,
        ).reconcile(tasks: storeTasks, pollMinutes: 15);
        await _scheduler(
          w,
          _portable,
        ).reconcile(tasks: portableTasks, pollMinutes: 15);
      }
      expect(w.entries.keys.toSet(), {
        r'Airclone Store\s-daily',
        'Airclone Store\\$kDueRunnerTaskName',
        r'Airclone\p-daily',
      });
      expect(w.writes, hasLength(3), reason: 'and they do not take turns');
    }, skip: notWindows);

    test('a Store copy that is still 1.2.0 keeps its entries', () async {
      final entry = buildTaskXml(
        schedule: _daily,
        id: 's-daily',
        exePath: _versioned,
      );
      for (final copy in [_portable, _installed]) {
        final w = _FakeWindows({r'Airclone\s-daily': entry});
        await _scheduler(w, copy).reconcile(tasks: const [], pollMinutes: 15);
        expect(w.entries, {r'Airclone\s-daily': entry});
      }
    }, skip: notWindows);

    test('entries of a Store 1.2.0 that is gone are deleted', () async {
      for (final copy in [_portable, _installed]) {
        final w = _FakeWindows({
          r'Airclone\s-daily': buildTaskXml(
            schedule: _daily,
            id: 's-daily',
            exePath: _versioned,
          ),
        });
        await _scheduler(
          w,
          copy,
          storeInstalled: false,
        ).reconcile(tasks: const [], pollMinutes: 15);
        expect(w.entries, isEmpty);
      }
    }, skip: notWindows);

    test('switched off in one copy, the other one\'s job skips it', () async {
      final w = _FakeWindows();
      Future<String> storeWakes({required bool closed}) async {
        final tasks = [
          _task('often', _interval, closed: closed),
          _task('hourly', _interval, closed: closed),
        ];
        await _scheduler(w, _portable).reconcile(tasks: tasks, pollMinutes: 15);
        SharedPreferences.setMockInitialValues({
          'transfer_tasks': jsonEncode([for (final t in tasks) t.toJson()]),
        });
        final out = await runHeadlessInProcess(
          ['--run-due'],
          testContainer: ProviderContainer(
            overrides: [
              windowsTaskSchedulerProvider.overrideWithValue(
                _scheduler(w, _store),
              ),
            ],
          ),
        );
        return out.summary.join('\n');
      }

      await _scheduler(
        w,
        _store,
      ).reconcile(tasks: [_task('often', _interval)], pollMinutes: 15);
      expect(await storeWakes(closed: true), contains('2 due'));
      expect(await storeWakes(closed: false), contains('0 due'));
      expect(w.entries.keys, ['Airclone Store\\$kDueRunnerTaskName']);
    }, skip: notWindows);

    test('the very same task runs once: the copy opened last has it', () async {
      final tasks = [_task('nightly', _daily)];
      final w = _FakeWindows();
      await _scheduler(w, _portable).reconcile(tasks: tasks, pollMinutes: 15);
      await _scheduler(w, _store).reconcile(tasks: tasks, pollMinutes: 15);
      expect(w.entries.keys, [r'Airclone Store\nightly']);
      await _scheduler(w, _portable).reconcile(tasks: tasks, pollMinutes: 15);
      expect(w.entries.keys, [r'Airclone\nightly']);
    }, skip: notWindows);

    test('a deleted task goes from the folder it is in', () async {
      final w = _FakeWindows();
      final s = _scheduler(w, _store);
      await s.reconcile(tasks: [_task('nightly', _daily)], pollMinutes: 15);
      await s.unregister('nightly');
      expect(w.entries, isEmpty);
    }, skip: notWindows);
  });
}
