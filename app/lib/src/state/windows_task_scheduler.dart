import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../native/native_probes.dart' as native;
import 'build_kind.dart' show windowsInstallerPresent;
import 'host_platform.dart';
import 'install_source.dart' show windowsPackageFamilyName;
import 'registration_policy.dart';
import 'task_schedule.dart';
import 'tasks_controller.dart';

/// Spawns a process, so [WindowsTaskScheduler]'s `schtasks` calls are injectable
/// in a test without actually shelling out. Mirrors `OsIntegration`'s seam.
typedef ProcessRunner =
    Future<ProcessResult> Function(String exe, List<String> args);

/// Outcome of [WindowsTaskScheduler.register]. On failure [ok] is false and
/// [error] carries a short `schtasks` message the schedule editor surfaces inline
/// under the checkbox (never thrown — the dialog must not crash on a bad exit).
typedef RegisterResult = ({bool ok, String? error});

const RegisterResult _ok = (ok: true, error: null);

/// Task Scheduler's v1.2 task schema namespace. A definition handed to
/// `schtasks /Create /XML` in any other namespace is rejected by the parser.
const _taskXmlns = 'http://schemas.microsoft.com/windows/2004/02/mit/task';

/// A fixed, safely-in-the-past start-boundary DATE. Calendar triggers use only
/// the boundary's TIME-of-day for each daily/weekly fire, and an interval
/// TimeTrigger just needs a boundary already elapsed so `StartWhenAvailable`
/// runs it right away — so the date is arbitrary as long as it isn't in the
/// future. A constant (rather than `DateTime.now()`) keeps [buildTaskXml] pure
/// and its output deterministic for the unit tests.
const _boundaryDate = '2024-01-01';

/// How long a leased entry lives without Airclone running once.
///
/// Nothing of ours runs when a Store package or a portable folder is removed,
/// so their entries carry an end date and Windows deletes them after it. Half a
/// year, because the end date also passes on a PC that was only switched off.
const kLeaseLength = Duration(days: 180);

/// A lease is renewed once less than this is left: about once a month, so a
/// used Airclone always has at least five months in hand.
const kLeaseRenewBelow = Duration(days: 150);

/// Maps a Dart `DateTime.weekday` (Mon=1 … Sun=7 — the convention
/// [TaskSchedule.weekdays] stores) to its Task Scheduler `DaysOfWeek` child
/// element name.
const _dayOfWeekElements = <int, String>{
  1: 'Monday',
  2: 'Tuesday',
  3: 'Wednesday',
  4: 'Thursday',
  5: 'Friday',
  6: 'Saturday',
  7: 'Sunday',
};

String _two(int n) => n.toString().padLeft(2, '0');

/// A `YYYY-MM-DDThh:mm:00` start boundary at [hour]:[minute] on [_boundaryDate].
String _boundary(int hour, int minute) =>
    '${_boundaryDate}T${_two(hour)}:${_two(minute)}:00';

/// Escapes the five XML metacharacters. `&` MUST be replaced first, otherwise a
/// subsequently-inserted `&lt;`/`&amp;` would itself be double-escaped. Applied
/// to the executable path (which can hold `&`, spaces, etc.) so a path like
/// `C:\Air & Clone\airclone.exe` produces valid XML.
String _xmlEscape(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

/// The single `<Trigger>` element for [s]. Child-element order follows Task
/// Scheduler's own exported-task shape (its parser is order-sensitive):
/// - interval → a [TimeTrigger] that repeats every `intervalMinutes` minutes
///   indefinitely. `<Repetition>` precedes `<StartBoundary>`/`<Enabled>` as in a
///   real export; omitting `<Duration>` is the schema's way of saying "repeat
///   forever"; the boundary sits in the past so the first fire is immediate.
/// - daily → a `CalendarTrigger`/`ScheduleByDay` at the boundary's time-of-day.
/// - weekly → a `CalendarTrigger`/`ScheduleByWeek` at that time on the selected
///   `DaysOfWeek` (weekdays sorted for a stable, readable definition).
///
/// [end] is the `<EndBoundary>` element of a leased entry, or empty.
String _triggerXml(TaskSchedule s, String end) {
  switch (s.kind) {
    case ScheduleKind.interval:
      return '<TimeTrigger>'
          '<Repetition>'
          '<Interval>PT${s.intervalMinutes}M</Interval>'
          '<StopAtDurationEnd>false</StopAtDurationEnd>'
          '</Repetition>'
          '<StartBoundary>${_boundaryDate}T00:00:00</StartBoundary>$end'
          '<Enabled>true</Enabled>'
          '</TimeTrigger>';
    case ScheduleKind.daily:
      return '<CalendarTrigger>'
          '<StartBoundary>${_boundary(s.hour, s.minute)}</StartBoundary>$end'
          '<Enabled>true</Enabled>'
          '<ScheduleByDay><DaysInterval>1</DaysInterval></ScheduleByDay>'
          '</CalendarTrigger>';
    case ScheduleKind.weekly:
      final days = (s.weekdays.toList()..sort())
          .map((d) => _dayOfWeekElements[d])
          .whereType<String>()
          .map((name) => '<$name/>')
          .join();
      return '<CalendarTrigger>'
          '<StartBoundary>${_boundary(s.hour, s.minute)}</StartBoundary>$end'
          '<Enabled>true</Enabled>'
          '<ScheduleByWeek>'
          '<DaysOfWeek>$days</DaysOfWeek>'
          '<WeeksInterval>1</WeeksInterval>'
          '</ScheduleByWeek>'
          '</CalendarTrigger>';
  }
}

/// Builds the Task Scheduler XML definition for a task: [schedule] mapped to a
/// trigger, an `Exec` action of [exePath] `--run-task <id>` (the headless CLI
/// contract), and the settings that make an *unattended* run trustworthy —
/// `StartWhenAvailable` (catch up a run missed while the PC was off/asleep),
/// `DisallowStartIfOnBatteries=false` (laptops on battery still run),
/// `ExecutionTimeLimit=PT72H`, and `MultipleInstancesPolicy=IgnoreNew` (a slow
/// run isn't stacked on by the next slot).
///
/// PT72H is only the outer backstop. The real guard against a hung run is the
/// no-progress watchdog in `recordRunOutcome`, which stops a run that has
/// moved nothing for `kStallWindow`; a long run that keeps moving is allowed
/// to finish, which a fixed six-hour limit used to cut off mid-transfer. The
/// value matches `kMaxSuperviseDuration` and the headless default timeout.
///
/// The Description carries a definition fingerprint (see
/// [definitionFingerprint]), so [WindowsTaskScheduler.reconcile] can tell an
/// entry written by an older build from a current one.
///
/// [leaseEnd] makes it a leased entry: the trigger ends then, and Windows
/// deletes the entry ([kLeaseLength]). Null for one that stays until removed.
///
/// Pure + side-effect free (no clock read, no I/O) so `windows_task_scheduler_test`
/// can assert the schedule→XML mapping directly. [register] handles turning the
/// returned string into the UTF-16 file `schtasks` consumes.
String buildTaskXml({
  required TaskSchedule schedule,
  required String id,
  required String exePath,
  DateTime? leaseEnd,
}) {
  final exe = _xmlEscape(exePath);
  final args = _xmlEscape('--run-task $id');
  // Escape the id in the Description too (not just <Arguments>): today's ids are
  // [0-9a-z-] so it's inert, but a future id source with & < > would otherwise
  // yield well-formed <Arguments> yet malformed <Description> — a latent trap.
  final idEsc = _xmlEscape(id);
  return _stampDefinition(
    '<?xml version="1.0" encoding="UTF-16"?>\n'
    '<Task version="1.2" xmlns="$_taskXmlns">\n'
    '  <RegistrationInfo>\n'
    '    <Author>Airclone</Author>\n'
    '    <Description>Airclone scheduled transfer ($idEsc). Runs in the '
    'background while Airclone is closed.$_defToken</Description>\n'
    '  </RegistrationInfo>\n'
    '  <Triggers>\n'
    '    ${_triggerXml(schedule, _endBoundary(leaseEnd))}\n'
    '  </Triggers>\n'
    '  <Principals>\n'
    '    <Principal id="Author">\n'
    '      <LogonType>InteractiveToken</LogonType>\n'
    '      <RunLevel>LeastPrivilege</RunLevel>\n'
    '    </Principal>\n'
    '  </Principals>\n'
    // Element order follows Task Scheduler's schema sequence (its parser is
    // order-sensitive): batteries settings precede StartWhenAvailable, and
    // Enabled precedes ExecutionTimeLimit.
    '  <Settings>\n'
    '    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>\n'
    '    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>\n'
    '    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>\n'
    '    <StartWhenAvailable>true</StartWhenAvailable>\n'
    '    <Enabled>true</Enabled>\n'
    '    <ExecutionTimeLimit>PT72H</ExecutionTimeLimit>\n'
    '${_deleteWhenExpired(leaseEnd)}'
    '  </Settings>\n'
    '  <Actions Context="Author">\n'
    '    <Exec>\n'
    '      <Command>$exe</Command>\n'
    '      <Arguments>$args</Arguments>\n'
    '    </Exec>\n'
    '  </Actions>\n'
    '</Task>\n',
    leaseEnd,
  );
}

/// Builds the definition for the shared `--run-due` job: one `TimeTrigger`
/// repeating every [intervalMinutes], running the headless entry point that
/// selects and runs whatever is due.
///
/// The counterpart to [buildTaskXml], which builds an EXACT trigger for one
/// task. Which of the two a schedule gets is `registrationShapeFor`'s decision,
/// not this file's — see `state/registration_policy.dart`.
///
/// Settings are deliberately identical to the per-task ones, because the
/// reasons are identical: catch up a run missed while the machine was off, do
/// not skip because a laptop is on battery, and never stack a slow run under
/// the next tick. The one difference is the description, which has to explain a
/// job the user never created by name.
///
/// [startMinute] shifts the wakes away from the full hour; see
/// [WindowsCopy.pollStartMinute].
///
/// Pure and side-effect free, for the same reason as [buildTaskXml].
String buildDueRunnerXml({
  required int intervalMinutes,
  required String exePath,
  DateTime? leaseEnd,
  int startMinute = 0,
}) {
  final exe = _xmlEscape(exePath);
  final minutes = clampPollMinutes(intervalMinutes);
  return _stampDefinition(
    '<?xml version="1.0" encoding="UTF-16"?>\n'
    '<Task version="1.2" xmlns="$_taskXmlns">\n'
    '  <RegistrationInfo>\n'
    '    <Author>Airclone</Author>\n'
    '    <Description>Airclone background scheduler. Wakes every $minutes '
    'minutes and runs any saved task whose schedule is due, while Airclone '
    'is closed.$_defToken</Description>\n'
    '  </RegistrationInfo>\n'
    '  <Triggers>\n'
    '    <TimeTrigger>'
    '<Repetition>'
    '<Interval>PT${minutes}M</Interval>'
    '<StopAtDurationEnd>false</StopAtDurationEnd>'
    '</Repetition>'
    '<StartBoundary>${_boundary(0, startMinute)}</StartBoundary>'
    '${_endBoundary(leaseEnd)}'
    '<Enabled>true</Enabled>'
    '</TimeTrigger>\n'
    '  </Triggers>\n'
    '  <Principals>\n'
    '    <Principal id="Author">\n'
    '      <LogonType>InteractiveToken</LogonType>\n'
    '      <RunLevel>LeastPrivilege</RunLevel>\n'
    '    </Principal>\n'
    '  </Principals>\n'
    '  <Settings>\n'
    '    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>\n'
    '    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>\n'
    '    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>\n'
    '    <StartWhenAvailable>true</StartWhenAvailable>\n'
    '    <Enabled>true</Enabled>\n'
    '    <ExecutionTimeLimit>PT72H</ExecutionTimeLimit>\n'
    '${_deleteWhenExpired(leaseEnd)}'
    '  </Settings>\n'
    '  <Actions Context="Author">\n'
    '    <Exec>\n'
    '      <Command>$exe</Command>\n'
    '      <Arguments>--run-due</Arguments>\n'
    '    </Exec>\n'
    '  </Actions>\n'
    '</Task>\n',
    leaseEnd,
  );
}

/// Where a definition's fingerprint goes, inside its Description. Replaced by
/// [_stampDefinition] before anything is written.
const _defPlaceholder = '%AIRCLONE_DEF%';
const _defToken = ' [airclone-def:$_defPlaceholder]';
final _defPattern = RegExp(r'airclone-def:([0-9a-f]{16})');

/// Stamps [xml] with a fingerprint of itself: the first 16 hex digits of the
/// SHA-256 of the definition as built, placeholder and all. Any change to what
/// a build writes (a new time limit, a moved executable, an edited trigger)
/// changes the fingerprint, with no version number to remember to bump.
///
/// The lease's end date is filled in afterwards, so it is not part of the
/// fingerprint: a renewed entry is still the same definition.
String _stampDefinition(String xml, DateTime? leaseEnd) {
  final digest = sha256.convert(utf8.encode(xml)).toString().substring(0, 16);
  final stamped = xml.replaceFirst(_defPlaceholder, digest);
  if (leaseEnd == null) return stamped;
  final d = leaseEnd;
  return stamped.replaceFirst(
    _leasePlaceholder,
    '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}'
    'T00:00:00',
  );
}

const _leasePlaceholder = '%AIRCLONE_LEASE_END%';
final _endPattern = RegExp('<EndBoundary>([^<]+)</EndBoundary>');

String _endBoundary(DateTime? leaseEnd) =>
    leaseEnd == null ? '' : '<EndBoundary>$_leasePlaceholder</EndBoundary>';

/// Windows deletes a task by itself only with this setting, and only once
/// every trigger of it has passed its end date.
String _deleteWhenExpired(DateTime? leaseEnd) => leaseEnd == null
    ? ''
    : '    <DeleteExpiredTaskAfter>PT0S</DeleteExpiredTaskAfter>\n';

/// Whether the leased entry [xml] has to be written again at [now]. An end
/// date that is missing or unreadable counts as run out.
bool leaseNeedsRenewal(String xml, DateTime now) {
  final text = _endPattern.firstMatch(xml.replaceAll('\u0000', ''))?.group(1);
  final end = text == null ? null : DateTime.tryParse(text.trim());
  return end == null || end.difference(now) < kLeaseRenewBelow;
}

/// [want] with everything switched off that the user has switched off in the
/// stored entry [have]: the entry itself, or its trigger.
///
/// For an entry that is written again without the user asking for it. Writing
/// it as new would start a transfer they stopped on purpose.
String keepSwitchedOff(String want, {required String have}) {
  final stored = have.replaceAll('\u0000', '');
  var out = want;
  for (final name in const ['Triggers', 'Settings']) {
    final section = RegExp('<$name>.*?</$name>', dotAll: true);
    final text = section.stringMatch(stored) ?? '';
    if (!text.contains(RegExp(r'<Enabled>\s*false\s*</Enabled>'))) continue;
    out = out.replaceFirstMapped(
      section,
      (m) => m[0]!.replaceFirst(
        '<Enabled>true</Enabled>',
        '<Enabled>false</Enabled>',
      ),
    );
  }
  return out;
}

/// The package family (`Name_publisherhash`) of the Store copy the entry [xml]
/// starts, or null when it starts an installed or portable one.
///
/// Both forms sit in a `WindowsApps` folder: the alias in one named after the
/// family, the program itself in one named after the full package
/// (`Name_1.2.0.0_x64__publisherhash`). The first and last parts are the same.
String? packageFamilyOfEntry(String xml) {
  final folder = RegExp(
    r'<Command>[^<]*\\WindowsApps\\([^\\<]+)\\',
    caseSensitive: false,
  ).firstMatch(xml.replaceAll('\u0000', ''))?.group(1);
  final parts = folder?.split('_');
  if (parts == null || parts.length < 2) return null;
  return '${parts.first}_${parts.last}';
}

/// The fingerprint stamped into a task definition, or null when there is none
/// (an entry written before fingerprints existed, or not by Airclone at all).
///
/// Reads both a definition this file built and the XML `schtasks /Query /XML`
/// prints back, which may arrive with stray NULs from the UTF-16 round trip.
String? definitionFingerprint(String xml) =>
    _defPattern.firstMatch(xml.replaceAll('\u0000', ''))?.group(1);

/// What Task Scheduler has to know about THIS copy of Airclone.
@immutable
class WindowsCopy {
  const WindowsCopy({
    required this.command,
    this.packageFamily,
    this.leased = true,
  });

  /// The copy that is running.
  factory WindowsCopy.current() {
    final family = windowsPackageFamilyName();
    return WindowsCopy(
      command: storeCommand(
        family: family,
        localAppData: HostPlatform.environment['LOCALAPPDATA'],
        program: Platform.resolvedExecutable,
        exists: _existsUnfollowed,
      ),
      packageFamily: family,
      // The installer's uninstaller removes the entries itself, so they need
      // no end date that could pass while the PC is in a drawer.
      leased: family != null || !windowsInstallerPresent(),
    );
  }

  /// The program an entry starts.
  final String command;

  /// Set for the Microsoft Store (MSIX) copy only.
  final String? packageFamily;

  /// Whether entries carry an end date ([kLeaseLength]).
  final bool leased;

  /// The Task Scheduler folder. The Store copy has its own, because it can
  /// have its own task list too: in one folder, each copy would take the
  /// other's entries for leftovers.
  String get folder => packageFamily == null ? kTaskFolder : kStoreTaskFolder;

  /// The two copies can also share one task list. Then both shared jobs see
  /// the same due task, so they must not wake in the same second: seven
  /// minutes apart is apart at every cadence in [kPollMinuteChoices], and the
  /// second one finds the task already run.
  int get pollStartMinute => packageFamily == null ? 0 : 7;
}

/// The command for a Store copy: its execution alias (`execution_alias` in
/// pubspec.yaml). The program's own path holds the version number and is gone
/// after the next Store update; the alias stays.
///
/// Falls back to [program] for the other copies, and when the user has
/// switched the alias off in Windows' settings.
String storeCommand({
  required String? family,
  required String? localAppData,
  required String program,
  required bool Function(String path) exists,
}) {
  if (family == null || localAppData == null || localAppData.isEmpty) {
    return program;
  }
  final alias = '$localAppData\\Microsoft\\WindowsApps\\$family\\airclone.exe';
  return exists(alias) ? alias : program;
}

/// An alias is a link that cannot be opened like a file, so `File.exists` may
/// say no. Asking for its attributes does not follow it.
bool _existsUnfollowed(String path) {
  final attributes = native.windowsFileAttributes(path);
  return attributes != null && attributes != 0xFFFFFFFF;
}

/// Whether the Store package [family] is installed for this Windows user.
/// Windows keeps its data in this folder and deletes the folder with the
/// package. "Cannot tell" counts as installed: its entries are then left alone.
bool _packageInstalled(String family) {
  final local = HostPlatform.environment['LOCALAPPDATA'] ?? '';
  return local.isEmpty ||
      native.windowsFileAttributes('$local\\Packages\\$family') != 0xFFFFFFFF;
}

/// Registers saved schedules as Windows Scheduled Tasks so they fire with the
/// app CLOSED (the in-app scheduler only ticks while Airclone is open). Each task
/// is named `Airclone\<TransferTask.id>`: the `Airclone\` folder groups them so
/// the uninstaller can find them. The Store copy uses [kStoreTaskFolder], and it
/// and the portable copy have no uninstaller: their entries run out instead
/// ([kLeaseLength]).
///
/// Windows-only — every public method silently no-ops on other platforms (and is
/// only invoked behind a `HostPlatform.isWindows` gate in the UI anyway). The
/// [ProcessRunner] seam exists for testability; production shells out to the
/// in-box `schtasks.exe`.
class WindowsTaskScheduler {
  WindowsTaskScheduler({
    ProcessRunner? runner,
    WindowsCopy? copy,
    DateTime Function()? now,
    bool Function(String family)? packageInstalled,
  }) : _run = runner ?? _runForReal,
       _givenCopy = copy,
       _isPackageInstalled = packageInstalled ?? _packageInstalled,
       _now = now ?? DateTime.now;

  /// Never under `flutter test`. Showing the main screen reconciles the OS
  /// with the saved tasks, and a test's are empty: without this, running the
  /// tests would unregister the developer's own scheduled transfers.
  static Future<ProcessResult> _runForReal(String exe, List<String> args) =>
      HostPlatform.environment.containsKey('FLUTTER_TEST')
      ? Future.value(ProcessResult(0, 1, '', 'Not available in tests'))
      : Process.run(exe, args, runInShell: false);

  final ProcessRunner _run;
  final WindowsCopy? _givenCopy;
  final DateTime Function() _now;
  final bool Function(String family) _isPackageInstalled;

  late final WindowsCopy _copy = _givenCopy ?? WindowsCopy.current();

  /// The folder this copy's entries are in, for the text that names it.
  String get folder => HostPlatform.isWindows ? _copy.folder : kTaskFolder;

  DateTime? get _leaseEnd => _copy.leased ? _now().add(kLeaseLength) : null;

  @visibleForTesting
  Future<ProcessResult> runForTest(String exe, List<String> args) =>
      _run(exe, args);

  /// The Task Scheduler name for [id] under the grouping folder. The backslash
  /// makes [folder] a folder that holds every Airclone task.
  static String taskName(String id, {String folder = kTaskFolder}) =>
      '$folder\\$id';

  /// (Re-)registers [t]'s schedule as a Windows Scheduled Task via
  /// `schtasks /Create /XML … /F` (the `/F` overwrites an existing definition, so
  /// this doubles as an update on an edited schedule). Returns `(ok: false, …)`
  /// with the `schtasks` message on a non-zero exit or a thrown error — never
  /// throws. A no-op success on non-Windows or when [t] has no schedule.
  Future<RegisterResult> register(TransferTask t) async {
    final schedule = t.schedule;
    if (!HostPlatform.isWindows || schedule == null) return _ok;
    return _writeDefinition(t.id, _exactDefinition(t.id, schedule));
  }

  /// Removes the Scheduled Task for [id] via `schtasks /Delete … /F`. Tolerates a
  /// not-found task (best-effort: a task that was never OS-scheduled, or already
  /// removed, is not an error). Never throws.
  Future<void> unregister(String id) => _delete(id, folder);

  Future<void> _delete(String name, String folder) async {
    if (!HostPlatform.isWindows) return;
    try {
      await _run('schtasks', [
        '/Delete',
        '/TN',
        taskName(name, folder: folder),
        '/F',
      ]);
    } catch (_) {
      // best-effort — a missing task is a success from the caller's view
    }
  }

  /// Every entry this copy has in Task Scheduler, by leaf name.
  ///
  /// `schtasks /Query` over the whole machine, filtered by
  /// [parseRegisteredNames] — there is no "list one folder" form, and asking
  /// for a folder that does not exist is an error rather than an empty list.
  /// An empty set on any failure, so a reconcile that cannot see what is there
  /// creates what it needs and deletes nothing.
  Future<Set<String>> listRegistered() async {
    if (!HostPlatform.isWindows) return const {};
    final csv = await _queryAll();
    return {
      ...parseRegisteredNames(csv, folder: folder),
      ...await _leftInSharedFolder(csv),
    };
  }

  /// All entries of the machine as CSV, empty on any failure.
  Future<String> _queryAll() async {
    try {
      final res = await _run('schtasks', ['/Query', '/FO', 'CSV', '/NH']);
      return res.exitCode == 0 ? '${res.stdout}' : '';
    } catch (_) {
      return '';
    }
  }

  /// The Store copy's own entries that are still in the other copies' folder,
  /// where every copy put them up to 1.2.0. Empty for the other copies.
  Future<Set<String>> _leftInSharedFolder(String csv) async {
    final family = _copy.packageFamily;
    if (family == null) return const {};
    return {
      for (final name in parseRegisteredNames(csv))
        if (packageFamilyOfEntry(
              await registeredDefinition(name, folder: kTaskFolder) ?? '',
            )?.toLowerCase() ==
            family.toLowerCase())
          name,
    };
  }

  /// Makes Task Scheduler match [tasks], and returns what it changed.
  ///
  /// Reconciliation rather than register/unregister, because under the hybrid a
  /// single edit is not a single operation: turning a daily schedule into an
  /// interval one must delete that task's exact entry AND create the shared
  /// poller, and neither is a fact about the task being edited.
  ///
  /// [refresh] names entries whose DEFINITION must be rewritten even though they
  /// are already registered — the task whose schedule was just edited, or every
  /// entry when the poll cadence changed. Left empty, an entry that already
  /// exists is not touched at all. That restraint is deliberate: `schtasks
  /// /Create /F` replaces a task, which resets its trigger state, and a
  /// repeating trigger whose start boundary is in the past then fires straight
  /// away. Rewriting everything on every launch would turn opening the app into
  /// a background run.
  ///
  /// The one exception is an entry whose stored definition no longer matches
  /// what this build writes, detected by the fingerprint in its Description
  /// ([definitionFingerprint]). That entry is rewritten once, so an update
  /// that changes the definition (as the PT6H → PT72H change did) reaches
  /// tasks registered by an older build. A rewritten interval entry fires
  /// once straight away, for the reason above; the shared job then runs only
  /// what is due, and the run gate keeps it from starting anything already
  /// running.
  ///
  /// The other exception is a lease that is running down ([kLeaseRenewBelow]).
  ///
  /// In both cases an entry the user has disabled in Task Scheduler stays
  /// disabled ([keepSwitchedOff]). Only [refresh], which is the user saving the
  /// schedule in Airclone, switches it on again.
  ///
  /// Deletes run before creates, so a shape change never leaves both forms
  /// registered at once. What this copy replaces in the OTHER copy's folder
  /// goes last, once the new entries are really there: its own entries from
  /// before the Store copy had a folder, and an entry for the very same task.
  ///
  /// Never throws. A failure is returned with the `schtasks` message, the same
  /// contract [register] has, because the schedule editor surfaces it inline.
  Future<({bool ok, String? error, List<String> created, List<String> deleted})>
  reconcile({
    required List<TransferTask> tasks,
    required int pollMinutes,
    Set<String> refresh = const {},
  }) async {
    if (!HostPlatform.isWindows) {
      return (
        ok: true,
        error: null,
        created: const <String>[],
        deleted: const <String>[],
      );
    }
    final desired = desiredRegistrations(
      tasks: [for (final t in tasks) (id: t.id, schedule: t.schedule)],
      runWhileClosed: {
        for (final t in tasks)
          if (t.runWhileClosed) t.id,
      },
      operatingSystem: HostPlatform.operatingSystem,
    );
    final csv = await _queryAll();
    final existing = parseRegisteredNames(csv, folder: folder);
    final plan = planReconcile(desired: desired, existing: existing);

    final deleted = <String>[];
    for (final name in plan.toDelete) {
      // A Store copy that has not been opened since 1.2.0 still has its
      // entries here. They are not ours while it is installed. Once it is
      // gone nothing else removes them: 1.2.0 wrote them without an end date.
      if (_copy.packageFamily == null) {
        final family = packageFamilyOfEntry(
          await registeredDefinition(name) ?? '',
        );
        if (family != null && _isPackageInstalled(family)) continue;
      }
      await unregister(name);
      deleted.add(name);
    }

    // Everything missing, plus anything the caller says has changed underneath
    // a name that already exists.
    final write = <String>{
      ...plan.toCreate,
      ...refresh.where(
        (n) =>
            desired.exactTriggerIds.contains(n) ||
            (desired.needsPoller && n == kDueRunnerTaskName),
      ),
    }.toList()..sort();

    // An entry that exists under the right name can still hold a definition
    // an older build wrote (the six-hour time limit, a moved executable).
    // Compare fingerprints and rewrite only the ones that differ, so the
    // restraint above still holds for an entry that is already current. A
    // definition that cannot be read is left alone rather than guessed at.
    final wanted = [
      ...desired.exactTriggerIds,
      if (desired.needsPoller) kDueRunnerTaskName,
    ];
    // What the entries written below replace, so that a disabled one stays so.
    final before = <String, String>{};
    for (final name in wanted) {
      if (!existing.contains(name) || write.contains(name)) continue;
      final want = _definitionFor(name, tasks, pollMinutes);
      if (want == null) continue;
      final have = await registeredDefinition(name);
      if (have == null) continue;
      if (definitionFingerprint(have) != definitionFingerprint(want) ||
          (_copy.leased && leaseNeedsRenewal(have, _now()))) {
        write.add(name);
        before[name] = have;
      }
    }
    write.sort();

    final otherFolder = _copy.packageFamily == null
        ? kStoreTaskFolder
        : kTaskFolder;
    final replaced = {
      ...parseRegisteredNames(
        csv,
        folder: otherFolder,
      ).intersection(desired.exactTriggerIds),
      ...await _leftInSharedFolder(csv),
    };
    for (final name in replaced) {
      if (existing.contains(name) || refresh.contains(name)) continue;
      final have = await registeredDefinition(name, folder: otherFolder);
      if (have != null) before[name] = have;
    }

    final created = <String>[];
    for (final name in write) {
      // A wanted id with no task behind it cannot happen — the desired set is
      // derived from these same tasks — but skipping beats writing a
      // definition for something that does not exist.
      final xml = _definitionFor(name, tasks, pollMinutes);
      if (xml == null) continue;
      final have = before[name];
      final res = await _writeDefinition(
        name,
        have == null ? xml : keepSwitchedOff(xml, have: have),
      );
      if (!res.ok) {
        return (
          ok: false,
          error: res.error,
          created: created,
          deleted: deleted,
        );
      }
      created.add(name);
    }

    for (final name in replaced) {
      await _delete(name, otherFolder);
      deleted.add(name);
    }
    return (ok: true, error: null, created: created, deleted: deleted);
  }

  /// Renews the lease of the entry [name] when it is running down, for a run
  /// that Task Scheduler started: someone whose schedules work never has to
  /// open Airclone, and those schedules must not run out.
  ///
  /// Only an entry that is there and still wanted. The definition is built
  /// again from [tasks], never from what `schtasks` printed: that text comes in
  /// the console's code page, which can damage a path with an accent in it.
  /// Never throws.
  Future<void> renewLease(
    String name, {
    required List<TransferTask> tasks,
    required int pollMinutes,
  }) async {
    if (!HostPlatform.isWindows || !_copy.leased) return;
    if (name != kDueRunnerTaskName &&
        !tasks.any((t) => t.id == name && t.runWhileClosed)) {
      return;
    }
    final have = await registeredDefinition(name);
    if (have == null || !leaseNeedsRenewal(have, _now())) return;
    final xml = _definitionFor(name, tasks, pollMinutes);
    if (xml == null) return;
    await _writeDefinition(name, keepSwitchedOff(xml, have: have));
  }

  /// The definition this build wants under [name], or null when no task
  /// behind it has a schedule.
  String? _definitionFor(
    String name,
    List<TransferTask> tasks,
    int pollMinutes,
  ) {
    if (name == kDueRunnerTaskName) {
      return buildDueRunnerXml(
        intervalMinutes: pollMinutes,
        exePath: _copy.command,
        leaseEnd: _leaseEnd,
        startMinute: _copy.pollStartMinute,
      );
    }
    for (final t in tasks) {
      final schedule = t.schedule;
      if (t.id == name && schedule != null) {
        return _exactDefinition(t.id, schedule);
      }
    }
    return null;
  }

  String _exactDefinition(String id, TaskSchedule schedule) => buildTaskXml(
    schedule: schedule,
    id: id,
    exePath: _copy.command,
    leaseEnd: _leaseEnd,
  );

  /// The XML Task Scheduler holds for [name], via `schtasks /Query /TN … /XML`.
  /// Null on non-Windows, a non-zero exit, or any error. [folder] is this
  /// copy's own unless given.
  Future<String?> registeredDefinition(String name, {String? folder}) async {
    if (!HostPlatform.isWindows) return null;
    try {
      final res = await _run('schtasks', [
        '/Query',
        '/TN',
        taskName(name, folder: folder ?? this.folder),
        '/XML',
      ]);
      if (res.exitCode != 0) return null;
      return '${res.stdout}';
    } catch (_) {
      return null;
    }
  }

  /// Writes one task definition under [name] via `schtasks /Create /XML … /F`.
  ///
  /// Shared by [register] and [reconcile]. `/F` replaces an existing definition,
  /// so this is create-or-update. The XML goes to a UTF-16 file because
  /// `schtasks /XML` reads a file rather than stdin and the declared encoding
  /// has to match.
  Future<RegisterResult> _writeDefinition(String name, String xml) async {
    // Keyed by a filesystem-safe form of the name (the shared job's has spaces
    // in it) and by the process: the app and a background run can write the
    // same entry at the same time, and each deletes its file afterwards.
    final safe = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final file = File(
      '${Directory.systemTemp.path}${HostPlatform.pathSeparator}'
      'airclone-task-$safe-$pid.xml',
    );
    try {
      await file.writeAsBytes(_utf16leBytes(xml), flush: true);
      final res = await _run('schtasks', [
        '/Create',
        '/TN',
        taskName(name, folder: folder),
        '/XML',
        file.path,
        '/F',
      ]);
      if (res.exitCode != 0) return (ok: false, error: _schtasksError(res));
      return _ok;
    } catch (e) {
      return (ok: false, error: e.toString());
    } finally {
      try {
        if (file.existsSync()) file.deleteSync();
      } catch (_) {
        // A leftover temp file is not worth failing a registration over.
      }
    }
  }

  /// Whether a Scheduled Task is currently registered for [id], probed via the
  /// exit code of `schtasks /Query`. False on non-Windows or any error.
  Future<bool> isRegistered(String id) async {
    if (!HostPlatform.isWindows) return false;
    try {
      final res = await _run('schtasks', [
        '/Query',
        '/TN',
        taskName(id, folder: folder),
      ]);
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// The most useful line out of a failed `schtasks` invocation for the inline
  /// error: its stderr (where it writes `ERROR: …`), falling back to stdout, then
  /// the bare exit code.
  String _schtasksError(ProcessResult res) {
    final err = (res.stderr is String ? res.stderr as String : '').trim();
    final out = (res.stdout is String ? res.stdout as String : '').trim();
    final msg = err.isNotEmpty ? err : out;
    return msg.isNotEmpty ? msg : 'schtasks exited ${res.exitCode}';
  }

  /// Encodes [s] as UTF-16LE with a byte-order mark — the encoding declared in
  /// [buildTaskXml]'s prolog and the form `schtasks /XML` reads most reliably.
  /// `String.codeUnits` are already UTF-16 code units, emitted little-endian.
  static List<int> _utf16leBytes(String s) {
    final bytes = <int>[0xFF, 0xFE]; // UTF-16LE BOM
    for (final unit in s.codeUnits) {
      bytes.add(unit & 0xFF);
      bytes.add((unit >> 8) & 0xFF);
    }
    return bytes;
  }
}

final windowsTaskSchedulerProvider = Provider<WindowsTaskScheduler>(
  (_) => WindowsTaskScheduler(),
);
