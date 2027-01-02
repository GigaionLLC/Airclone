import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../state/config_password_vault.dart';
import '../state/engine_controller.dart';
import '../state/file_times.dart';
import '../state/engine_flags.dart';
import '../state/file_ops.dart';
import '../state/jobs_controller.dart';
import '../state/old_engine_guard.dart';
import '../state/poll_cadence.dart';
import '../state/registration_policy.dart';
import '../state/scheduler_controller.dart';
import '../state/scheduler_pause.dart';
import '../state/scheduling_policy.dart';
import '../state/settings_controller.dart';
import '../state/settings_file.dart';
import '../state/task_kind.dart';
import '../state/task_run_gate.dart';
import '../state/task_runner.dart';
import '../state/tasks_controller.dart';
import '../state/transfer_options.dart';
import '../state/transfer_service.dart';
import '../state/windows_task_scheduler.dart';
import '../ui/beta_engine_section.dart' show betaGivenUpMessage;

/// The headless background entrypoint: `airclone --run-task <id>` runs one saved
/// [TransferTask] by its stable id; `airclone --run-due` runs every task whose
/// schedule is due (`isDue`). It boots the rclone engine and drives the same run
/// path the in-app scheduler uses, but WITHOUT a UI, then exits with a code the
/// OS scheduler (schtasks / launchd / systemd) can act on:
///
///   0  ran to completion with no failures (or nothing was due)
///   1  at least one task failed (a wall-clock timeout counts as a failure)
///   2  could not start: engine missing/failed, an encrypted config with no
///      stored password, or a bad/unknown task id
///
/// These exit codes and the exact flag strings above are a contract the OS
/// scheduler registrations depend on — do not rename them lightly.
///
/// Concurrency: the engine spawns `rcd` on a FREE loopback port (see
/// `HttpRcloneClient._freeLoopbackPort`), so a headless run coexists safely
/// with a running GUI instance. The one KNOWN sharp edge — deliberately not
/// solved here — is that both processes persist tasks/settings through
/// SharedPreferences, so a headless `recordRun`/`lastRun` write can race a GUI
/// write of the same key (last-writer-wins). Background runs are expected with
/// the app closed; running both at once may drop one process's history stamp.

// --- CLI contract -----------------------------------------------------------

/// Run exactly one saved task by its [TransferTask.id]. Takes a value.
const String kRunTaskFlag = '--run-task';

/// Run every task whose schedule is due right now. Bare flag.
const String kRunDueFlag = '--run-due';

/// Overall wall-clock cap for the whole run, in minutes. Takes a value.
const String kTimeoutFlag = '--timeout-minutes';

/// Default wall-clock cap (72 h) when [kTimeoutFlag] is absent or unparsable.
///
/// This is only the outer backstop. A run that stops making progress is caught
/// much sooner by the supervisor's stall watchdog ([kStallWindow]); a run that
/// is merely big (a first backup of terabytes) is allowed to take days. The
/// same 72 hours is the GUI cap ([kMaxSuperviseDuration]) and the Windows
/// `ExecutionTimeLimit` (`PT72H`). Android and iOS pass a much shorter value,
/// because their OS gives a background run far less time than that.
const int kDefaultTimeoutMinutes = 72 * 60;

/// Process exit codes (see the class doc for their meaning).
const int kExitOk = 0;
const int kExitFailed = 1;
const int kExitCannotStart = 2;

// --- Pure parsing / decision helpers (unit-tested, no engine/process) --------

/// Whether [args] request a headless run. Kept in sync with the Windows runner's
/// own scan (`windows/runner/main.cpp`) so the native side hides the window for
/// exactly the invocations this branches on — including the `--run-task=<id>`
/// joined form and a bare `--run-task` (which then exits 2 for the missing id).
bool isHeadlessInvocation(List<String> args) {
  for (final a in args) {
    if (a == kRunDueFlag) return true;
    if (a == kRunTaskFlag || a.startsWith('$kRunTaskFlag=')) return true;
  }
  return false;
}

/// A parsed headless invocation. [taskId] is null for a `--run-due` run (or a
/// malformed bare `--run-task` with no value).
@immutable
class HeadlessRequest {
  const HeadlessRequest({
    required this.runDue,
    required this.taskId,
    required this.timeout,
  });

  final bool runDue;
  final String? taskId;
  final Duration timeout;
}

/// Returns the value following [flag] in [args], accepting both the
/// space-separated (`--flag value`) and `=`-joined (`--flag=value`) forms, or
/// null when the flag is absent or trails with no value.
String? _flagValue(List<String> args, String flag) {
  final joined = '$flag=';
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    if (a == flag) return (i + 1 < args.length) ? args[i + 1] : null;
    if (a.startsWith(joined)) return a.substring(joined.length);
  }
  return null;
}

/// Parses a headless invocation. Unknown args are tolerated (the toolchain and
/// the OS scheduler may inject their own, e.g. `--enable-dart-profiling`); only
/// the three flags above are read. A non-numeric or non-positive
/// `--timeout-minutes` falls back to [kDefaultTimeoutMinutes].
HeadlessRequest parseHeadlessArgs(List<String> args) {
  final rawTimeout = int.tryParse(_flagValue(args, kTimeoutFlag) ?? '');
  return HeadlessRequest(
    runDue: args.contains(kRunDueFlag),
    taskId: _flagValue(args, kRunTaskFlag),
    timeout: Duration(
      minutes: (rawTimeout != null && rawTimeout > 0)
          ? rawTimeout
          : kDefaultTimeoutMinutes,
    ),
  );
}

/// The process exit code for a run that reached the task-execution stage, given
/// each task's terminal ok flag. An empty list (nothing due) is a clean 0; any
/// failure is 1. [timedOut] forces 1 even when every *completed* task was ok —
/// the wall-clock cap tripped, so the in-flight work is unproven. Startup
/// failures ([kExitCannotStart]) are decided earlier, before tasks run.
int exitCodeForRun(List<bool> outcomes, {bool timedOut = false}) {
  if (timedOut) return kExitFailed;
  return outcomes.any((ok) => !ok) ? kExitFailed : kExitOk;
}

/// One task's headless result, for the stdout summary and the exit-code roll-up.
@immutable
class HeadlessTaskResult {
  const HeadlessTaskResult({
    required this.taskId,
    required this.name,
    required this.ok,
    this.error,
    this.bytes,
    this.skipped = false,
  });

  /// The result for a task that was not run because a run of it was already
  /// going in another process. Not a failure: nothing went wrong, and the slot
  /// is still due, so it runs once that other run ends.
  const HeadlessTaskResult.skipped({required this.taskId, required this.name})
    : ok = true,
      error = null,
      bytes = null,
      skipped = true;

  final String taskId;
  final String name;
  final bool ok;
  final String? error;
  final int? bytes;
  final bool skipped;

  /// The single line this task contributes to the stdout summary. Prefixed with
  /// a fixed-width `[OK  ]`/`[FAIL]`/`[SKIP]` tag so a log scrape can grep
  /// failures.
  String get summaryLine {
    if (skipped) {
      return '[SKIP] $name [$taskId] — already running in another Airclone '
          'process';
    }
    final tag = ok ? 'OK  ' : 'FAIL';
    final detail = ok
        ? (bytes != null ? ' — $bytes bytes' : '')
        : ' — ${error ?? 'unknown error'}';
    return '[$tag] $name [$taskId]$detail';
  }
}

// --- Runtime entrypoint (engine + process; not unit-tested) ------------------

/// What a headless run produced: the exit [code], the one-line-per-task
/// [summary] (stdout on desktop), and any [diagnostics] explaining a run that
/// could not start or was cut short (stderr on desktop).
///
/// Returned rather than printed because the run does not always own a process
/// whose stdout anyone reads: on Android it happens inside a WorkManager
/// isolate, where the lines go back over a channel into logcat and Settings.
@immutable
class HeadlessOutcome {
  const HeadlessOutcome({
    required this.code,
    required this.summary,
    required this.diagnostics,
  });

  final int code;
  final List<String> summary;
  final List<String> diagnostics;
}

/// Boots a headless run for [args] and exits the process. Owns its own
/// [WidgetsFlutterBinding] (plugins — path_provider / shared_preferences /
/// flutter_secure_storage — need it) but never calls `runApp`: there is no
/// widget tree, no window, and crucially no `flutter_acrylic` pre-frame backdrop
/// sequence (main() branches here BEFORE any window/backdrop init — that
/// sequence has no window to tint and hangs before the first frame on mobile;
/// see cc9d330 and `window_backdrop.dart`).
Future<void> runHeadless(List<String> args) async {
  final outcome = await runHeadlessInProcess(args);
  for (final line in outcome.diagnostics) {
    stderr.writeln(line);
  }
  for (final line in outcome.summary) {
    stdout.writeln(line);
  }
  exit(outcome.code);
}

/// [runHeadless] without the `exit()`: the same engine boot, selection, run and
/// cleanup, handing back what happened instead of ending the process.
///
/// This is the entrypoint a WorkManager worker uses (android_work_entrypoint.dart).
/// It runs in a second Flutter engine inside the SAME OS process as the app, so
/// calling `exit()` there would take the whole app down with it — the
/// foreground Activity included, if the user happens to be in it.
///
/// [testContainer] lets a test put fakes in; it is disposed like the real one.
Future<HeadlessOutcome> runHeadlessInProcess(
  List<String> args, {
  @visibleForTesting ProviderContainer? testContainer,
  bool background = false,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  // A headless task run is unattended for its whole life, including any engine
  // restart after the initial start.
  EngineController.unattended = true;
  final request = parseHeadlessArgs(args);
  final container = testContainer ?? ProviderContainer();
  final summary = <String>[];
  final diagnostics = <String>[];
  var code = kExitCannotStart;
  final wasBackground = EngineController.backgroundTask;
  EngineController.backgroundTask = background;
  try {
    // Wrap the WHOLE run — engine boot included — under one outer deadline. The
    // inner `runSelected` already caps the task-execution stage at
    // request.timeout, but the boot stage before it (isConfigEncrypted /
    // findExisting shell out to rclone with no timeout) runs outside that cap; a
    // wedged boot subprocess would otherwise leave this process spinning its
    // message loop forever as an invisible Task-Scheduler zombie. The slack lets
    // the inner cap fire first (clean per-task summary + exit 1) on a normal
    // overrun, so this only trips on a genuinely stuck boot/dispatch. (The
    // supervisor's own cap stops the jobs at request.timeout, the inner cap
    // gives it one minute to record that, and this one minute more.)
    code = await _runHeadless(
      container,
      request,
      summary,
      diagnostics,
    ).timeout(request.timeout + const Duration(minutes: 3));
  } on TimeoutException {
    diagnostics.add(
      'airclone: headless run exceeded its wall-clock cap (engine boot or '
      'dispatch wedged) — aborting.',
    );
    code = kExitFailed;
  } catch (e, s) {
    diagnostics.add('airclone: headless run crashed: $e\n$s');
    code = kExitCannotStart;
  } finally {
    // Always stop the engine we may have spawned (a no-op if it never started).
    try {
      await container.read(engineControllerProvider).client?.quit();
    } catch (_) {
      /* best-effort shutdown */
    }
    EngineController.backgroundTask = wasBackground;
    container.dispose();
  }
  return HeadlessOutcome(
    code: code,
    summary: summary,
    diagnostics: diagnostics,
  );
}

/// The body of [runHeadlessInProcess], returning an exit code and appending
/// summary and diagnostic lines. Split out so the finally in the caller owns
/// cleanup regardless of which branch returns.
Future<int> _runHeadless(
  ProviderContainer container,
  HeadlessRequest request,
  List<String> summary,
  List<String> diagnostics,
) async {
  // A bare `--run-task` with no id can't target anything — fail before we pay
  // for an engine start (bad task id → 2).
  if (!request.runDue && request.taskId == null) {
    diagnostics.add('airclone: $kRunTaskFlag requires a task id.');
    return kExitCannotStart;
  }

  final problem = await settingsProblemUnattended();
  if (problem != null) {
    diagnostics.add('airclone: nothing was run: $problem');
    return kExitCannotStart;
  }

  // Hydrate the SharedPreferences-backed providers we depend on, then use
  // getInstance() as a sync-point: each Notifier._load awaits the same cached
  // instance future and its synchronous tail (getBool/getString + state
  // assignment) runs before ours (registered earlier), so both have hydrated by
  // the time this returns.
  //   • tasksProvider — the task list we select from (no engine needed to read).
  //   • rememberConfigPasswordProvider — so a needsPassword unlock below re-saves
  //     rather than WIPES the stored password. unlockAndStart now awaits its own
  //     ensureLoaded() before the save/clear decision, so this read is belt-and-
  //     suspenders rather than load-bearing, but keeping it warms the value here.
  //   • engineFlagsProvider — the engine spawns with the user's saved flags
  //     (engine_controller._startWith reads it during bootstrap); un-hydrated,
  //     a scheduled run would silently drop e.g. a saved `--bwlimit`, letting a
  //     metered backup saturate the link when no one can intervene.
  //   • transferConcurrencyProvider — so a `--run-due` batch honours the user's
  //     concurrency limit rather than dispatching everything at once.
  //   • settingsControllerProvider — so the engine spawns against the user's
  //     config-file OVERRIDE (Settings → Config), not rclone's default. The
  //     engine's _platformSetup now awaits its own ensureLoaded() before reading
  //     the override, so this read is belt-and-suspenders rather than load-
  //     bearing, but keeping it warms the value here alongside the others.
  //   • schedulerPausedProvider — the circuit breaker. A tripped breaker
  //     stops EVERYTHING until a human resumes it (state/scheduler_pause.dart),
  //     and "everything" has to include the runs nobody is watching: the
  //     in-app tick already refuses while paused, and an OS wake that did not
  //     would be the one run most likely to repeat the damage.
  //   • pollCadenceProvider — so a renewed lease (below) keeps the cadence.
  container.read(tasksProvider);
  container.read(rememberConfigPasswordProvider);
  container.read(engineFlagsProvider);
  container.read(transferConcurrencyProvider);
  container.read(settingsControllerProvider);
  container.read(schedulerPausedProvider);
  container.read(pollCadenceProvider);
  await SharedPreferences.getInstance();
  // Before anything below can end the run early: a paused scheduler, nothing
  // due, a drive that is not connected or an engine that does not start are all
  // an Airclone in use, and its Windows entry must not run out.
  await container
      .read(windowsTaskSchedulerProvider)
      .renewLease(
        request.runDue ? kDueRunnerTaskName : request.taskId!,
        tasks: container.read(tasksProvider),
        pollMinutes: container.read(pollCadenceProvider),
      );
  final paused = container.read(schedulerPausedProvider);
  if (paused != null) {
    summary.add(
      'scheduler paused since ${paused.at.toIso8601String()} '
      '(${paused.taskName}): nothing run until it is resumed in Airclone.',
    );
    return kExitOk;
  }
  final tasks = container.read(tasksProvider);

  // Resolve the selection BEFORE starting the engine, so an unknown id or an
  // empty due-set never spawns rcd for nothing.
  final List<TransferTask> selected;
  if (request.runDue) {
    // A task whose "Also run while Airclone is closed" is off is not ours to
    // run, even when this job is here for another task, or belongs to another
    // copy of Airclone with the same task list. Where no build shows that box
    // (macOS, Linux), whoever calls this means every task.
    selected = [
      for (final t in dueTasks(tasks, DateTime.now()))
        if (t.runWhileClosed || !canRunWhileClosed) t,
    ];
    // Counts first, so a run that did nothing can be told apart from a run
    // that saw nothing: "0 saved" points at the store, "N saved, 0 due" at
    // the schedules.
    summary.add(
      'run-due: ${tasks.length} saved task(s), ${selected.length} due.',
    );
    if (selected.isEmpty) {
      summary.add('run-due: nothing due.');
      return kExitOk;
    }
  } else {
    final match = [
      for (final t in tasks)
        if (t.id == request.taskId) t,
    ];
    if (match.isEmpty) {
      diagnostics.add('airclone: no saved task with id "${request.taskId}".');
      return kExitCannotStart;
    }
    selected = match;
  }

  // There is work to do — bring the engine up now.
  final startError = await startEngineUnattended(container);
  if (startError != null) {
    diagnostics.add('airclone: $startError');
    return kExitCannotStart;
  }

  diagnostics.add(
    'airclone: engine ${container.read(engineControllerProvider).version ?? 'unknown'}',
  );
  // A chosen one that did not work was replaced by the current one, and nobody
  // watches this run. The window still tells it at its next start.
  final choice = await container.read(betaChoiceProvider.future);
  if (choice.left != null && !choice.told) {
    diagnostics.add('airclone: ${betaGivenUpMessage(choice)}');
  }

  return runSelected(container, request, selected, summary);
}

/// Transient phases the engine passes through while coming up; we wait for it to
/// leave them for a settled phase (ready / needsPassword / notInstalled / error).
const Set<EnginePhase> _transientPhases = {
  EnginePhase.idle,
  EnginePhase.locating,
  EnginePhase.provisioning,
  EnginePhase.starting,
};

/// Drives [EngineController] to a settled state and, for an encrypted config,
/// unlocks it from the OS vault. Returns null on a ready engine, or a
/// human-readable reason it could not start (mapped to exit 2 by the caller).
///
/// Public because the Web UI host (`webui/webui_runner.dart`) needs exactly
/// this: an engine brought up with nobody present to type a password. Both
/// callers are unattended, and the encrypted-config path in particular must
/// behave identically for a scheduled task and for a server that has just been
/// started by systemd.
Future<String?> startEngineUnattended(ProviderContainer container) async {
  // This process is unattended for its whole life, not only this start: a
  // later engineDied/restart/unlock bootstrap must never start a download.
  EngineController.unattended = true;
  final engine = container.read(engineControllerProvider.notifier);
  await engine.bootstrap();
  var phase = await _awaitEngineSettled(container);

  // Encrypted config: there is no human to type the password. bootstrap()
  // itself already attempts a silent unlock from the OS vault (DPAPI /
  // Keychain / Secret Service) on a cold start, so parking in needsPassword
  // means that attempt was absent or failed. Fall back to an explicit vault
  // read + unlock (which also retries past a transient start failure); an
  // absent password → we genuinely can't proceed unattended.
  if (phase == EnginePhase.needsPassword) {
    final password = await container.read(configPasswordVaultProvider).read();
    if (password == null || password.isEmpty) {
      return 'the rclone config is encrypted but no config password is '
          'stored — enable "Remember config password" in Settings to allow '
          'unattended runs.';
    }
    await engine.unlockAndStart(password);
    phase = await _awaitEngineSettled(container);
  }

  final st = container.read(engineControllerProvider);
  if (!st.isReady) {
    // needsPassword here means the stored password was wrong; any other
    // non-ready phase is a missing binary or a failed start.
    return 'the engine did not start (${st.message ?? phase.name}).';
  }
  return null;
}

/// Polls the engine until it leaves the [_transientPhases], or [timeout]
/// elapses. `bootstrap()` already fully awaits its own async chain, so this
/// usually returns on the first read; the poll is a defensive cap on a stuck
/// provision/start (e.g. a slow first-time engine download).
Future<EnginePhase> _awaitEngineSettled(
  ProviderContainer container, {
  Duration timeout = const Duration(seconds: 90),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    final phase = container.read(engineControllerProvider).phase;
    if (!_transientPhases.contains(phase)) return phase;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return container.read(engineControllerProvider).phase;
}

/// Dispatches every [selected] task, supervises each to a terminal state, and
/// records its outcome — all under one wall-clock [HeadlessRequest.timeout].
/// Returns the process exit code and appends a summary line per task.
///
/// Visible for the tests, which drive it without an engine to pin the
/// already-running skip.
@visibleForTesting
Future<int> runSelected(
  ProviderContainer container,
  HeadlessRequest request,
  List<TransferTask> selected,
  List<String> summary,
) async {
  final now = DateTime.now();
  final tasksCtrl = container.read(tasksProvider.notifier);
  final svc = container.read(transferServiceProvider);
  final gate = container.read(taskRunGateProvider.notifier);
  final results = <String, HeadlessTaskResult>{};

  Future<void> runOne(TransferTask t) async {
    // One run per task, across processes: the app, another wake, the other
    // engine on Android (TaskRunGate). A task already running elsewhere is
    // skipped, not failed, and its lastRun is left alone so the slot runs once
    // that run ends — the same policy as the in-app scheduler.
    if (await gate.tryClaim(t.id) != TaskClaim.claimed) {
      results[t.id] = HeadlessTaskResult.skipped(taskId: t.id, name: t.name);
      return;
    }
    try {
      // A two-way task without its first run is not run from here: that run is
      // a resync, which brings deleted files back and lets one side overwrite
      // the other, and only the user chooses which. The in-app scheduler,
      // `--run-due` and the Assistant leave such a task alone too. Not stamped
      // as run; said in its history, where someone with a schedule looks.
      final again = needsFirstSyncAgain(
        optionsToRun(t),
        t.srcFs,
        t.dstFs,
        container.read(fileTimesProvider),
      );
      if (_needsFirstRun(t) || again) {
        final why = again ? kNeedsFirstSyncAgain : kNeedsFirstRunRefusal;
        // Awaited: with nothing to run, the process ends right after this.
        await tasksCtrl.recordRun(
          t.id,
          TaskRunRecord(
            at: DateTime.now(),
            ok: false,
            error: why,
            duration: Duration.zero,
          ),
          // A schedule comes back to it every time.
          onlyOnce: true,
        );
        results[t.id] = HeadlessTaskResult(
          taskId: t.id,
          name: t.name,
          ok: false,
          error: why,
        );
        return;
      }
      final off = await twoWayOff(
        container.read(engineControllerProvider).client,
        optionsToRun(t),
      );
      if (off != null) {
        // As in the app: not stamped as run, and said in its history once.
        await tasksCtrl.recordRun(
          t.id,
          TaskRunRecord(
            at: DateTime.now(),
            ok: false,
            error: off,
            duration: Duration.zero,
          ),
          onlyOnce: true,
        );
        results[t.id] = HeadlessTaskResult(
          taskId: t.id,
          name: t.name,
          ok: false,
          error: off,
        );
        return;
      }
      // Stamp lastRun before dispatch (mirrors SchedulerController.tick) so a
      // later --run-due can't treat this slot as still pending.
      tasksCtrl.update(t.copyWith(lastRun: now));
      // The same guard the in-app scheduler applies before a scheduled Sync
      // (SchedulerController._sourceIsUnsafe): a source that lists empty or
      // will not list at all is refused, because a Sync would delete the
      // destination to match it. This path is unattended by definition, so
      // "could not read the source" cannot be handed to a human to decide.
      if (await _sourceIsUnsafe(container, t)) {
        tasksCtrl.recordRun(
          t.id,
          TaskRunRecord(
            at: DateTime.now(),
            ok: false,
            error: kEmptySourceRefusal,
            duration: Duration.zero,
          ),
        );
        results[t.id] = HeadlessTaskResult(
          taskId: t.id,
          name: t.name,
          ok: false,
          error: kEmptySourceRefusal,
        );
        return;
      }
      final jobId = await svc.transferAdvancedRaw(
        srcFs: t.srcFs,
        dstFs: t.dstFs,
        srcLabel: t.srcLabel,
        dstLabel: t.dstLabel,
        // Enforced at run time exactly as SchedulerController._runAndRecord
        // does, and for the same reason: a task saved before a constraint
        // existed, or edited through the raw advanced dialog, must not run as
        // something other than what its name says. A backup is copy-only with
        // versions kept; a repeating Sync never runs uncapped.
        options: t.kind == TaskKind.transfer
            ? withScheduledDeleteCap(t.options)
            : backupOptions(t.options),
      );
      gate.attach(t.id, jobId);
      // Reuse the scheduler's supervisor verbatim: it polls the job to terminal
      // and appends exactly one [TaskRunRecord] to the task's capped history.
      // Pass a live client GETTER so mid-run engine death is detected promptly
      // (a captured null-able reference would stay non-null past onDied). Its
      // cap is this run's own budget, so a run cut short is stopped and says
      // so in its history, instead of being abandoned mid-transfer.
      await recordRunOutcome(
        readClient: () => container.read(engineControllerProvider).client,
        tasks: tasksCtrl,
        readJobs: () => container.read(jobsControllerProvider),
        taskId: t.id,
        jobId: jobId,
        over: container.read(jobsControllerProvider.notifier).endOf(jobId),
        maxSupervise: request.timeout,
        stopJob: (id) =>
            container.read(jobsControllerProvider.notifier).stop(id),
      );
      // Only trust a record this run actually produced. If the supervisor
      // returned without adding one (engine vanished), _latestRecordFor would
      // hand back a PRIOR run's entry and could report a stale [OK] for a run
      // whose engine died — so treat a record older than this dispatch as "no
      // outcome" and fail the task explicitly.
      final rec = _latestRecordFor(container, t.id);
      final fresh = rec != null && !rec.at.isBefore(now);
      results[t.id] = HeadlessTaskResult(
        taskId: t.id,
        name: t.name,
        ok: fresh && rec.ok,
        error: fresh
            ? rec.error
            : 'the run ended without recording an outcome (engine stopped?)',
        bytes: fresh ? rec.bytes : null,
      );
    } catch (e) {
      // recordRunOutcome owns its own errors, so this only guards an unexpected
      // throw; keep it from rejecting the whole Future.wait.
      results[t.id] = HeadlessTaskResult(
        taskId: t.id,
        name: t.name,
        ok: false,
        error: '$e',
      );
    } finally {
      gate.release(t.id);
    }
  }

  var timedOut = false;
  try {
    // A minute past the budget, so each supervisor's own cap (which stops the
    // job and records why) fires before this one gives up waiting on it.
    await Future.wait(
      selected.map(runOne),
    ).timeout(request.timeout + const Duration(minutes: 1));
  } on TimeoutException {
    // The overall cap tripped; in-flight runs keep their engine work but we stop
    // waiting and report a failure. The process exits right after cleanup.
    timedOut = true;
  }

  // Order the summary by the input selection; any task that didn't land a
  // result before the cap is reported as a failure.
  final ordered = <HeadlessTaskResult>[
    for (final t in selected)
      results[t.id] ??
          HeadlessTaskResult(
            taskId: t.id,
            name: t.name,
            ok: false,
            error: 'did not finish within ${request.timeout.inMinutes} min',
          ),
  ];
  for (final r in ordered) {
    summary.add(r.summaryLine);
  }
  return exitCodeForRun([for (final r in ordered) r.ok], timedOut: timedOut);
}

/// Recorded instead of running a two-way task that has no baseline yet.
const String kNeedsFirstRunRefusal =
    'Not run: this two-way task has not had its first run. Open Airclone and '
    'run it once, where you choose which side wins.';

/// Whether [t] would run two-way without a baseline, as it is run here: a
/// backup only copies, whatever is saved in it.
bool _needsFirstRun(TransferTask t) {
  final options = optionsToRun(t);
  return options.mode == TransferMode.bisync && !options.baselineEstablished;
}

/// Whether a headless run of [t] must be refused because its source has
/// stopped answering the way a real folder does. Mirrors
/// `SchedulerController._sourceIsUnsafe` (private there): only a one-way Sync
/// of a plain transfer is checked, since only that deletes at the destination
/// to match its source; a backup is copy-only by construction. Unreadable
/// counts as unsafe.
Future<bool> _sourceIsUnsafe(
  ProviderContainer container,
  TransferTask t,
) async {
  if (t.kind != TaskKind.transfer) return false;
  if (t.options.mode != TransferMode.sync) return false;
  final empty = await container.read(fileOpsProvider).isRootEmpty(t.srcFs);
  return empty ?? true;
}

/// The newest [TaskRunRecord] for [id] (history is newest-first), or null when
/// the task is gone or has no recorded run yet.
TaskRunRecord? _latestRecordFor(ProviderContainer container, String id) {
  for (final t in container.read(tasksProvider)) {
    if (t.id == id) return t.history.isNotEmpty ? t.history.first : null;
  }
  return null;
}
