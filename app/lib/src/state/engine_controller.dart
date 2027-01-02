import 'dart:async';
import 'dart:io' show File, pid;

import 'package:airclone_rc/startup_trace.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'package:airclone_rc/airclone_rc.dart';

import '../rclone/beta_engine.dart';
import '../rclone/engine_versions.dart';
import '../rclone/models/job.dart';
import '../rclone/rclone_engine.dart';
import '../rclone/rclone_version.dart';
import '../rclone/startup_probe_memory.dart';
import '../rclone/web_rclone_client.dart';
import 'biometric_unlock.dart';
import 'build_flavor.dart';
import 'cache_crypto.dart';
import 'config_backups.dart';
import 'config_password_vault.dart';
import 'android_native.dart';
import 'diagnostics.dart';
import 'engine_flags.dart';
import 'old_engine_guard.dart';
import 'engine_log_bridge.dart';
import 'engine_mode.dart';
import 'file_times.dart';
import 'host_platform.dart';
import 'jobs_controller.dart';
import 'local_locations.dart';
import 'quick/quick_client.dart';
import 'settings_controller.dart';
import 'settings_file.dart';
import 'undecryptable_names.dart';
import 'webui_activity.dart';

/// Resolves the `--config` path the engine should spawn with (null = "let rclone
/// use its own default location"). Pure and platform-parameterised so the
/// decision is unit-tested without a process — see `config_override_test.dart`.
///
/// Resolution order:
///  - **Confined platforms** (Android, Mac App Store, iOS — see
///    [configMustBeAppPrivateFor]) always use their app-private config
///    ([appPrivateConfigPath]) at a path we choose, so it can be located without
///    spawning `rclone config file`. The override picker is desktop-only, so
///    [override] is deliberately ignored here.
///  - **Desktop** uses [override] when set (Settings → Config → "Use a different
///    config file…"), otherwise null — rclone resolves its own default, which is
///    what lets Airclone and the `rclone` CLI share one config.
String? resolveConfigPath({
  required bool appPrivateOnly,
  String? appPrivateConfigPath,
  String? override,
}) {
  if (appPrivateOnly) return appPrivateConfigPath;
  return (override != null && override.isNotEmpty) ? override : null;
}

/// The argv for the pre-switch validation probe the settings "Use a different
/// config file…" action runs: `rclone config dump --config <path>`. Pure so the
/// exact vector is unit-tested without spawning a process. A non-zero exit means
/// the file isn't a loadable rclone config; the caller surfaces that inline and
/// blocks the switch. (An *encrypted* pick is detected out-of-band beforehand
/// and skips this probe — it gates on the launch password instead.)
List<String> configDumpArgs(String configPath) => [
  'config',
  'dump',
  '--config',
  configPath,
];

enum EnginePhase {
  idle,
  locating,
  notInstalled,
  needsPassword,
  provisioning,
  starting,
  ready,
  error,
}

@immutable
class EngineUi {
  const EngineUi({
    required this.phase,
    this.version,
    this.message,
    this.client,
    this.needsDownload = false,
    this.builtIn = false,
    this.mode,
  });

  final EnginePhase phase;
  final String? version;
  final String? message;
  final RcloneClient? client;

  /// The kind of engine that is really running: binary (program) or
  /// inProcess (library). Null before one is resolved.
  final EngineMode? mode;

  /// Whether an error is one that another rclone would solve: there is none here,
  /// or it is too old. Otherwise the one that was found is to be started again.
  final bool needsDownload;

  /// Whether the running engine is the one that came with Airclone: the
  /// in-process library, Android's APK engine, or the bundled desktop binary —
  /// not a beta, a downloaded engine, a program named in Settings, or the Web
  /// UI's host engine. See [RcloneEngine.engineIsBuiltIn].
  final bool builtIn;

  bool get isReady => phase == EnginePhase.ready && client != null;

  bool get needsAttention => switch (phase) {
    EnginePhase.needsPassword ||
    EnginePhase.notInstalled ||
    EnginePhase.error ||
    EnginePhase.provisioning => true,
    _ => false,
  };

  bool get starting => switch (phase) {
    EnginePhase.idle || EnginePhase.locating || EnginePhase.starting => true,
    _ => false,
  };

  /// What a list of clouds says in their place, or null when it says nothing:
  /// the engine runs, or is about to. Until it is [isReady] nobody knows whether
  /// there are any, so no list may say that there are none.
  String? get cloudsNote => switch (phase) {
    EnginePhase.needsPassword => 'Unlock your config to see your clouds',
    EnginePhase.notInstalled ||
    EnginePhase.provisioning ||
    EnginePhase.error => 'Your clouds show here once the engine runs',
    _ => null,
  };

  EngineUi copyWith({
    EnginePhase? phase,
    String? version,
    String? message,
    RcloneClient? client,
    bool? builtIn,
    EngineMode? mode,
  }) => EngineUi(
    phase: phase ?? this.phase,
    version: version ?? this.version,
    message: message,
    client: client ?? this.client,
    builtIn: builtIn ?? this.builtIn,
    mode: mode ?? this.mode,
  );
}

/// Why a program is not used, in words for the user.
class EngineProgramError implements Exception {
  const EngineProgramError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The path in what was typed. Windows copies paths with quotes around them.
@visibleForTesting
String programPathFrom(String typed) {
  final text = typed.trim();
  return text.length > 1 && text.startsWith('"') && text.endsWith('"')
      ? text.substring(1, text.length - 1).trim()
      : text;
}

/// Said instead of starting an engine whose program is not what it was.
const kEngineChanged =
    'This rclone is not the file that was downloaded, so it was not started. '
    'Choose the version again in Settings to download it anew.';

/// The in-process library was not opened because another one already is.
const kLibraryRestartNeeded =
    'Another in-process engine is already open in Airclone. Restart Airclone '
    'to use this one.';

/// The current 1.76.1 library is not the file it should be.
const kLibraryDamaged =
    'The in-process engine library is missing or damaged in this copy of '
    'Airclone. Reinstall Airclone, or choose the binary engine in Settings.';

/// The chosen version started twice and did not reach ready.
const kEngineDidNotStart = 'It did not start.';

/// Part of the reason when a saved choice is not one this platform carries.
const kEngineNotIncludedInBuild = 'is not included in this version of Airclone';

class _ProgramPick {
  const _ProgramPick({this.path, this.beta, this.pin});
  final String? path;
  final String? beta;
  final PinnedEngineVersion? pin;
}

class _EnginePlan {
  const _EnginePlan({
    required this.mode,
    this.program,
    this.programBeta,
    this.programPin,
    this.pin,
    this.libraryPath,
    this.chosenLibraryPath,
    this.chosenVersion,
    this.chosenPath,
  });

  final EngineMode mode;
  final String? program;
  final String? programBeta;
  final PinnedEngineVersion? programPin;
  final PinnedEngineVersion? pin;
  final String? libraryPath;
  final String? chosenLibraryPath;
  final String? chosenVersion;
  final String? chosenPath;
}

/// Owns the rclone engine lifecycle: locate/provision the binary, detect an
/// encrypted config and gate on its password, spawn `rcd`, and expose the live
/// [RcloneClient]. The rest of the app reads `state.client`.
class EngineController extends Notifier<EngineUi> {
  /// True in an OS background wake (WorkManager, BGTaskScheduler) where the
  /// system can end the process at any moment. Such a start writes its crash
  /// marker only after the engine has really opened, and does not count or
  /// clear another start's leftover markers.
  static bool backgroundTask = false;

  /// True in the hidden assistant host, the Web UI server and headless runs:
  /// nothing here may wait on a question or start a program download.
  static bool unattended = false;

  String? _rclonePath;

  final Map<String, Future<void>> _backgroundFetches = {};
  final Set<String> _backgroundFetchFinished = {};
  Completer<void>? _resolveSettled;

  /// The beta that [_rclonePath] is; null when it is a stable engine.
  String? _beta;
  String? _selectedStable;

  /// The library this process selected for in-process mode (null until one is
  /// resolved; the getter falls back to the current one).
  String? _libraryPath;

  /// The library actually opened in this process (probe or start). A different
  /// one is never opened here: two Go runtimes never share a process.
  String? _openedLibraryPath;

  /// The chosen older engine this start is about to open, for the start
  /// attempt marker. Null when the current 1.76.1 engine is the one to run.
  ({String kind, String version, String path})? _chosenAttempt;

  /// Consecutive earlier starts of the same chosen engine that ended before
  /// ready. One leftover is tried again; the second falls back to 1.76.1.
  int _attemptBaseFailures = 0;

  /// The marker key this process wrote, to remove without touching others.
  String? _attemptKey;

  /// The engine actually in use this run, resolved once at [bootstrap] from the
  /// user's [EngineMode] setting + platform + what is available. Drives whether
  /// [_startWith] builds a spawned [HttpRcloneClient] or an in-process
  /// [FfiRcloneClient], and gates the binary-only `_rclonePath == null` paths.
  EngineMode _resolvedMode = EngineMode.binary;

  /// This process's identity for start-attempt markers. Tests override these to
  /// stand for different app runs in one Dart process.
  @protected
  @visibleForTesting
  int get processId => pid;

  @protected
  @visibleForTesting
  int get processStartedAt => StartupProbeMemory.currentProcessStartedAt;

  @override
  EngineUi build() {
    ref.onDispose(() => state.client?.quit());
    if (HostPlatform.isAndroid) {
      ref.listen(allFilesAccessProvider, (_, now) {
        if (now.valueOrNull == true) unawaited(_tryFileTimesAgain());
      });
    }
    return const EngineUi(phase: EnginePhase.idle);
  }

  /// Locate an existing rclone and start; otherwise surface "not installed".
  Future<void> bootstrap() async {
    if (state.phase == EnginePhase.locating || state.isReady) return;

    // Web UI build: there is no engine to find, provision, unlock or spawn —
    // one is already running on the host that served this page, and the whole
    // of the code below would be asking the browser to do the host's job.
    // "Starting" here means proving we can reach it.
    if (HostPlatform.isWeb) return _adoptHostEngine();

    state = const EngineUi(phase: EnginePhase.locating);
    await _resolveEngine(scheduleFetch: true);

    // In-process engine: the bundled library stands in for the binary, so skip
    // the "binary not found" branch entirely and go straight to the gate.
    if (_resolvedMode == EngineMode.inProcess) {
      if (_selectedStable == null && !libraryHere) {
        state = const EngineUi(
          phase: EnginePhase.error,
          message:
              'The in-process engine library was not found in this build. '
              'Switch to the binary engine in Settings, or reinstall.',
          mode: EngineMode.inProcess,
        );
        return;
      }
      await _proceedWith(null);
      await _refreshRestartNote();
      return;
    }

    if (_rclonePath == null) {
      // On Android the engine ships inside the APK — its absence is a broken
      // build, not something a download can fix.
      state = HostPlatform.isAndroid
          ? const EngineUi(
              phase: EnginePhase.error,
              message:
                  'This build is missing the bundled rclone engine. '
                  'Please reinstall the app.',
              mode: EngineMode.binary,
            )
          : const EngineUi(
              phase: EnginePhase.notInstalled,
              message: 'The rclone engine was not found.',
              mode: EngineMode.binary,
            );
      await _refreshRestartNote();
      return;
    }
    await _proceedWith(_rclonePath);
    await _refreshRestartNote();
  }

  Future<BetaChoice> _readChoice([BetaEngines? betas]) async =>
      await (betas ?? await BetaEngines.here())?.choice() ?? const BetaChoice();

  Future<StartupProbeMemory?> _attemptMemory() async {
    if (HostPlatform.isWeb) return null;
    try {
      return await StartupProbeMemory.open();
    } catch (_) {
      return null;
    }
  }

  /// Set when another library is open and the saved choice needs an app restart.
  Future<void> _refreshRestartNote() async {
    if (HostPlatform.isWeb) {
      ref.read(engineRestartNoteProvider.notifier).state = null;
      return;
    }
    await ref.read(settingsControllerProvider.notifier).ensureLoaded();
    final setting = ref.read(settingsControllerProvider).engineMode;
    final betas = await BetaEngines.here();
    final choice = await _readChoice(betas);
    final pin = pinnedEngineForSeries(choice.series ?? '');
    final older = pin != null && pin.version != currentEngineVersion.version
        ? pin
        : null;
    String? chosen;
    if (older != null) {
      chosen = await betas?.installedLibrary(older);
      if (chosen != null && !await BetaEngines.mayStart(chosen)) {
        chosen = null;
      }
    }
    final libraryAvailable = libraryHere || chosen != null;
    final target = older != null && chosen != null
        ? chosen
        : currentLibraryPath;
    final version = older != null && chosen != null
        ? older.version
        : currentEngineVersion.version;
    final wantsInProcess =
        !subprocessAllowedHere ||
        (setting == EngineMode.inProcess && libraryAvailable) ||
        (setting == EngineMode.auto &&
            _resolvedMode == EngineMode.inProcess &&
            libraryAvailable);
    String? note;
    if (wantsInProcess &&
        _openedLibraryPath != null &&
        target != _openedLibraryPath) {
      note =
          'rclone $version will be used after Airclone restarts. The engine '
          'running now is unchanged.';
    }
    ref.read(engineRestartNoteProvider.notifier).state = note;
  }

  String _notIncludedWhy(String version) =>
      'rclone $version $kEngineNotIncludedInBuild, so rclone '
      '${currentEngineVersion.version} runs instead.';

  /// The one-time (and Settings) reason when the saved older program is not
  /// downloaded. It keeps the choice and says how to get it back.
  String _olderProgramMissingWhy(
    PinnedEngineVersion pin,
    String reason, {
    required bool inProcess,
  }) {
    final clean = reason
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'\.$'), '');
    final detail = clean.isEmpty ? '' : ' ($clean)';
    if (inProcess) {
      return 'The rclone ${pin.version} program is not downloaded$detail, so '
          'its in-process copy is used. Connect to the internet and choose '
          'rclone ${pin.version} in Settings > Engine to download it.';
    }
    return 'The rclone ${pin.version} program is not downloaded$detail, so '
        'rclone ${currentEngineVersion.version} runs instead. Connect to the '
        'internet and choose rclone ${pin.version} in Settings > Engine to '
        'get it back.';
  }

  Future<void> _deferOlderProgram(
    PinnedEngineVersion pin,
    String reason,
    BetaEngines betas, {
    bool? inProcess,
  }) async {
    final runningInProcess =
        inProcess ??
        (_resolvedMode == EngineMode.inProcess &&
            _selectedStable == pin.version);
    final why = _olderProgramMissingWhy(
      pin,
      reason,
      inProcess: runningInProcess,
    );
    await betas.deferSeries(pin, why);
    ref.invalidate(betaChoiceProvider);
    logDiagnostic(DiagLevel.warning, 'engine', why);
  }

  bool _olderFetchRunning(PinnedEngineVersion pin) =>
      _backgroundFetches.containsKey(pin.version) &&
      !_backgroundFetchFinished.contains(pin.version);

  @visibleForTesting
  Future<void>? olderProgramFetchForTest(String version) =>
      _backgroundFetches[version];

  Future<bool> _stillChosenSeries(
    BetaEngines betas,
    PinnedEngineVersion pin,
  ) async => (await betas.choice()).series == pin.series;

  Future<bool> _engineIdleForSwitch() async {
    if (ref.read(activeJobCountProvider) > 0) return false;
    final client = state.client;
    if (client == null) return true;
    try {
      final mounts = await client
          .rpc('mount/listmounts')
          .timeout(const Duration(seconds: 2));
      if (mounts['mountPoints'] case final List<Object?> list
          when list.isNotEmpty) {
        return false;
      }
      final serves = await client
          .rpc('serve/list')
          .timeout(const Duration(seconds: 2));
      if (serves['list'] case final List<Object?> list when list.isNotEmpty) {
        return false;
      }
      final stats = await client
          .rpc('core/stats')
          .timeout(const Duration(seconds: 2));
      for (final key in const [
        'transferring',
        'checking',
        'deleting',
        'renaming',
      ]) {
        if (stats[key] case final List<Object?> list when list.isNotEmpty) {
          return false;
        }
      }
    } catch (_) {
      return false;
    }
    return true;
  }

  Future<void> _waitForResolve() async {
    while (true) {
      final pending = _resolveSettled;
      if (pending == null) return;
      await pending.future;
    }
  }

  Future<void> _waitForStartSettled() async {
    while (true) {
      final phase = state.phase;
      if (phase != EnginePhase.idle &&
          phase != EnginePhase.locating &&
          phase != EnginePhase.provisioning &&
          phase != EnginePhase.starting) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  /// Fetches the chosen older program in the background of a foreground GUI
  /// start, then switches to it when the running engine is idle. Headless,
  /// schedules, CLI and Web UI never call this.
  void _startOlderProgramFetch(PinnedEngineVersion pin, BetaEngines betas) {
    if (_backgroundFetches.containsKey(pin.version)) return;
    final future = () async {
      try {
        await betas.installStable(pin);
      } on BetaEngineError catch (e) {
        if (e.cancelled) return;
        await _waitForResolve();
        await _waitForStartSettled();
        if (await _stillChosenSeries(betas, pin)) {
          await _deferOlderProgram(pin, e.message, betas);
        }
        return;
      } catch (e) {
        await _waitForResolve();
        await _waitForStartSettled();
        if (await _stillChosenSeries(betas, pin)) {
          await _deferOlderProgram(pin, '$e', betas);
        }
        return;
      } finally {
        _backgroundFetchFinished.add(pin.version);
      }
      await _waitForResolve();
      await _waitForStartSettled();
      if (!await _stillChosenSeries(betas, pin)) return;
      await betas.clearDeferred(pin);
      ref.invalidate(betaChoiceProvider);
      logDiagnostic(
        DiagLevel.notice,
        'engine',
        'rclone ${pin.version} program downloaded',
      );
      // In Auto the older library may already be running (same version).
      // In Binary the current fallback is running: move to the chosen program
      // now when nothing would be interrupted; otherwise the next start uses it.
      if (_resolvedMode == EngineMode.binary &&
          _selectedStable != pin.version &&
          !_changing &&
          await _engineIdleForSwitch()) {
        _changing = true;
        try {
          await _changeEngine();
        } finally {
          _changing = false;
        }
      }
    }();
    _backgroundFetches[pin.version] = future;
  }

  String _missingWhy(PinnedEngineVersion pin, {bool saysRuns = false}) {
    final instead = saysRuns
        ? ', so rclone ${currentEngineVersion.version} runs instead'
        : '';
    if (BetaEngines.platformSource() != null) {
      return 'rclone ${pin.version} is missing or damaged in this copy of '
          'Airclone$instead.';
    }
    return 'rclone ${pin.version} is missing, changed or does not run$instead.';
  }

  /// The program for the current choice, without giving a choice up or opening
  /// anything. [settle] notes and clears a chosen version that is not usable.
  Future<_ProgramPick> _findProgram(
    BetaEngines? betas,
    BetaChoice choice, {
    required bool settle,
  }) async {
    final beta = choice.version;
    if (betas != null && beta != null) {
      if (await betas.works(beta, startupMemory: await _startupMemory()) &&
          RcloneEngine.meetsMinRclone(beta)) {
        return _ProgramPick(path: betas.programPath(beta), beta: beta);
      }
      if (settle) await _noteBetaGivenUp(beta, _unusable);
    }
    final pin = pinnedEngineForSeries(choice.series ?? '');
    if (betas != null && pin != null) {
      if (await betas.worksStable(pin, startupMemory: await _startupMemory())) {
        return _ProgramPick(path: await betas.installedProgram(pin), pin: pin);
      }
      // A package that lists the program but whose file is damaged is a
      // broken copy (given up as before). A direct build that does not carry
      // it keeps the choice: the caller downloads it, or falls back with a
      // notice and keeps it for later.
      if (settle && await betas.includesProgram(pin)) {
        await _noteBetaGivenUp(pin.version, _missingWhy(pin));
      }
    } else if (betas != null) {
      if (choice.series case final series?) {
        if (settle) {
          final version = engineVersionForSeries(series);
          await _noteBetaGivenUp(version, _notIncludedWhy(version));
        }
      }
    }
    return _ProgramPick(path: await _findStable());
  }

  /// What this installation would run for [setting] and [choice], without
  /// opening a library or giving anything up.
  Future<_EnginePlan> _planEngine(
    BetaEngines? betas,
    BetaChoice choice, {
    required EngineMode setting,
  }) async {
    final pick = subprocessAllowedHere
        ? await _findProgram(betas, choice, settle: false)
        : const _ProgramPick();
    final pin = pinnedEngineForSeries(choice.series ?? '');
    final olderPin = pin != null && pin.version != currentEngineVersion.version
        ? pin
        : null;
    String? chosenLibrary;
    if (olderPin != null) {
      chosenLibrary = betas == null
          ? null
          : await betas.installedLibrary(olderPin);
      if (chosenLibrary != null && !await BetaEngines.mayStart(chosenLibrary)) {
        chosenLibrary = null;
      }
    }
    final libraryAvailable = libraryHere || chosenLibrary != null;
    var mode = HostPlatform.isAndroid
        ? EngineMode.binary
        : resolveEngineMode(
            setting: setting,
            subprocessAllowed: subprocessAllowedHere,
            libraryAvailable: libraryAvailable,
            binaryAvailable: pick.path != null,
          );
    // Auto: the chosen older program cannot run, but its library is here: stay
    // on the chosen version instead of dropping to the current program.
    if (setting == EngineMode.auto &&
        !HostPlatform.isAndroid &&
        olderPin != null &&
        pick.pin == null &&
        chosenLibrary != null) {
      mode = EngineMode.inProcess;
    }
    final libraryPath = mode == EngineMode.inProcess
        ? (olderPin != null && chosenLibrary != null
              ? chosenLibrary
              : currentLibraryPath)
        : null;
    String? chosenVersion;
    String? chosenPath;
    if (mode == EngineMode.inProcess) {
      if (olderPin != null && chosenLibrary != null) {
        chosenVersion = olderPin.version;
        chosenPath = chosenLibrary;
      }
    } else if (pick.beta != null) {
      chosenVersion = pick.beta;
      chosenPath = pick.path;
    } else if (olderPin != null && pick.pin != null) {
      chosenVersion = olderPin.version;
      chosenPath = pick.path;
    }
    return _EnginePlan(
      mode: mode,
      program: pick.path,
      programBeta: pick.beta,
      programPin: pick.pin,
      pin: olderPin,
      libraryPath: libraryPath,
      chosenLibraryPath: chosenLibrary,
      chosenVersion: chosenVersion,
      chosenPath: chosenPath,
    );
  }

  /// Resolve the kind, the program and the library once, honouring an old
  /// choice in either kind and falling back to 1.76.1 with a message when the
  /// chosen version is missing, damaged or has not started.
  Future<void> _resolveEngine({bool scheduleFetch = false}) async {
    final settled = Completer<void>();
    _resolveSettled = settled;
    try {
      await _resolveEngineBody(scheduleFetch: scheduleFetch);
    } finally {
      _resolveSettled = null;
      settled.complete();
    }
  }

  Future<void> _resolveEngineBody({bool scheduleFetch = false}) async {
    await ref.read(settingsControllerProvider.notifier).ensureLoaded();
    final setting = ref.read(settingsControllerProvider).engineMode;
    final betas = await BetaEngines.here();
    var choice = await _readChoice(betas);
    // A choice of a series this build no longer carries (1.74 or 1.73 from
    // 1.5.0, or a choice file from another device) falls back to the current
    // version and says why once, in either engine mode.
    if (betas != null) {
      if (choice.series case final series?) {
        if (pinnedEngineForSeries(series) == null) {
          final version = engineVersionForSeries(series);
          await _noteBetaGivenUp(version, _notIncludedWhy(version));
          choice = await _readChoice(betas);
        }
      }
    }
    // A foreground GUI start fetches a missing older program in the
    // background; headless/CLI/Web UI/schedules never wait on it.
    if (scheduleFetch &&
        !HostPlatform.isWeb &&
        !backgroundTask &&
        !unattended &&
        betas != null) {
      final fetchPin = pinnedEngineForSeries(choice.series ?? '');
      if (setting != EngineMode.inProcess &&
          fetchPin != null &&
          fetchPin.version != currentEngineVersion.version &&
          await betas.missingProgramIsDownloadable(fetchPin) &&
          await betas.installedProgram(fetchPin) == null) {
        _startOlderProgramFetch(fetchPin, betas);
      }
    }

    final memory = backgroundTask ? null : await _attemptMemory();
    final dead = <({String key, StartupAttempt attempt})>[];
    if (memory != null) {
      for (final entry in await memory.attempts()) {
        // Our own marker is not a leftover from another start.
        if (entry.key == _attemptKey) continue;
        if (await StartupProbeMemory.processAlive(
          entry.attempt,
          currentPid: processId,
          currentStartedAt: processStartedAt,
        )) {
          continue; // another living Airclone: leave its marker alone
        }
        dead.add(entry);
      }
    }
    _attemptBaseFailures = 0;
    _chosenAttempt = null;
    var handledDead = false;
    for (var pass = 0; pass < 4; pass++) {
      final plan = await _planEngine(betas, choice, setting: setting);
      if (!handledDead && memory != null) {
        handledDead = true;
        final kind = plan.mode == EngineMode.inProcess ? 'library' : 'program';
        final matching = plan.chosenVersion == null
            ? const <({String key, StartupAttempt attempt})>[]
            : dead
                  .where(
                    (e) =>
                        e.attempt.kind == kind &&
                        e.attempt.version == plan.chosenVersion &&
                        e.attempt.path == plan.chosenPath,
                  )
                  .toList();
        // Dead markers for something no longer chosen are stale. The current
        // 1.76.1 version is never counted into a loop: it is always tried.
        for (final e in dead) {
          if (!matching.any((m) => m.key == e.key)) {
            await memory.started(e.key);
          }
        }
        if (matching.isNotEmpty) {
          var maxFailures = 1;
          for (final e in matching) {
            if (e.attempt.failures > maxFailures) {
              maxFailures = e.attempt.failures;
            }
          }
          final previous = maxFailures > matching.length
              ? maxFailures
              : matching.length;
          for (final e in matching) {
            await memory.started(e.key);
          }
          dead.clear();
          if (previous >= 2) {
            await _noteBetaGivenUp(plan.chosenVersion!, kEngineDidNotStart);
            choice = await _readChoice(betas);
            _attemptBaseFailures = 0;
            continue;
          }
          // First leftover: try the same version once more.
          _attemptBaseFailures = previous;
        } else {
          dead.clear();
        }
      }

      if (plan.mode == EngineMode.inProcess) {
        if (plan.pin != null && plan.chosenLibraryPath == null) {
          await _noteBetaGivenUp(
            plan.pin!.version,
            _missingWhy(plan.pin!, saysRuns: true),
          );
          choice = await _readChoice(betas);
          continue;
        }
        if (choice.version != null) {
          // A beta is a program of its own; in-process runs a stable library.
          await betas?.leave();
          ref.invalidate(betaChoiceProvider);
          choice = await _readChoice(betas);
          continue;
        }
        _resolvedMode = EngineMode.inProcess;
        _libraryPath = plan.libraryPath ?? currentLibraryPath;
        _rclonePath = plan.program;
        _beta = null;
        _selectedStable = plan.chosenVersion;
        _chosenAttempt = plan.chosenVersion == null
            ? null
            : (
                kind: 'library',
                version: plan.chosenVersion!,
                path: _libraryPath!,
              );
        break;
      }

      if (plan.programBeta == null && choice.version != null) {
        await _noteBetaGivenUp(choice.version!, _unusable);
        choice = await _readChoice(betas);
        continue;
      }
      if (plan.pin != null && plan.programPin == null) {
        final pin = plan.pin!;
        final downloadable =
            await betas?.missingProgramIsDownloadable(pin) ?? false;
        if (!downloadable) {
          await _noteBetaGivenUp(pin.version, _missingWhy(pin, saysRuns: true));
          choice = await _readChoice(betas);
          continue;
        }
        // Direct desktop build: the program is fetched (or was fetched on a
        // foreground start). Unattended runs never wait: they keep the choice
        // and say why once. The current stable program runs meanwhile.
        if (backgroundTask ||
            unattended ||
            HostPlatform.isWeb ||
            setting == EngineMode.inProcess) {
          await _deferOlderProgram(pin, '', betas!);
        } else if (!_olderFetchRunning(pin) &&
            !_backgroundFetches.containsKey(pin.version)) {
          // No fetch was started (for example the source changed): try now.
          _startOlderProgramFetch(pin, betas!);
        }
      }
      _resolvedMode = EngineMode.binary;
      _rclonePath = plan.program;
      _libraryPath = null;
      _beta = plan.programBeta;
      _selectedStable = plan.programPin?.version;
      _chosenAttempt = plan.chosenVersion == null
          ? null
          : (
              kind: 'program',
              version: plan.chosenVersion!,
              path: plan.chosenPath!,
            );
      break;
    }
  }

  /// Web UI: adopt the engine the host is already running, reached over
  /// `/api/rc` on the same origin this page came from.
  ///
  /// No provisioning, no config-password gate and no encrypted-config probe:
  /// the host dealt with all three before it ever started serving. A failure
  /// here is a reachability problem, not an engine problem, so the message says
  /// so — the operator's next move is to look at the host, not at their browser.
  Future<void> _adoptHostEngine() async {
    state = const EngineUi(phase: EnginePhase.starting);
    final client = WebRcloneClient();
    try {
      await client.start();
      final status = await client.status();
      state = EngineUi(
        phase: EnginePhase.ready,
        client: client,
        version: status.version,
      );
    } on WebUiSessionExpired {
      // The browser is already being sent to the sign-in page; say something
      // truthful in the meantime rather than flashing an rclone error.
      state = const EngineUi(
        phase: EnginePhase.starting,
        message: 'Signing in again…',
      );
    } on RcloneException catch (e) {
      state = EngineUi(
        phase: EnginePhase.error,
        message:
            'Could not reach the rclone engine on the machine running '
            'Airclone: ${e.message}',
      );
    }
  }

  /// Resolve the engine to run from the persisted setting + availability. Android
  /// always runs its bundled binary (its jniLib-subprocess model is the only one
  /// wired there); engine choice is desktop-only. Desktop DMG allows a subprocess;
  /// the Mac App Store build and iOS do not, and there [subprocessAllowedHere]
  /// forces the in-process library whatever the user's setting says.
  Future<EngineMode> _resolveEngineMode({required bool binaryAvailable}) async {
    if (HostPlatform.isAndroid) return EngineMode.binary;
    await ref.read(settingsControllerProvider.notifier).ensureLoaded();
    final setting = ref.read(settingsControllerProvider).engineMode;
    return resolveEngineMode(
      setting: setting,
      subprocessAllowed: subprocessAllowedHere,
      libraryAvailable: libraryHere,
      binaryAvailable: binaryAvailable,
    );
  }

  /// Whether this build has the library.
  @protected
  @visibleForTesting
  bool get libraryHere => librcloneLibraryAvailable();

  /// Where the library of the current 1.76.1 engine is.
  @protected
  @visibleForTesting
  String get currentLibraryPath => defaultLibrclonePath();

  /// Where the in-process engine is: the chosen library resolved for this
  /// process, else the current one.
  @visibleForTesting
  String get libraryPath => _libraryPath ?? currentLibraryPath;

  /// Where the config lives, and any environment the engine needs.
  ///
  /// Desktop lets rclone use its own default location UNLESS the user set a
  /// config-file override (Settings → Config), which flows through here as the
  /// spawn's `--config` arg AND the file `isConfigEncrypted` reads directly —
  /// sharing one config with the `rclone` CLI is the point on a machine with both.
  ///
  /// Confined platforms ([configMustBeAppPrivateHere]) instead pin the config to
  /// app-private storage so it can be found without `rclone config file`, which
  /// is a subprocess they cannot spawn. Android additionally needs its own env:
  /// temp files to the app cache (there is no /tmp), `local` writes skipping
  /// chtimes where the storage rejects them, and RCLONE_CONFIG for the children
  /// it re-execs. The Mac App Store and iOS need none of that — the engine is
  /// in-process, so there is no child to inherit anything, and the sandbox
  /// already redirects HOME and TMPDIR into the container.
  Future<(String?, Map<String, String>)> _platformSetup() async {
    // Hydrate the persisted override before reading it: build() returns the
    // default synchronously and fills from disk on a later microtask, so a cold
    // bootstrap that skipped this could spawn against the DEFAULT config while
    // the user's override is still loading. ensureLoaded() is idempotent.
    await ref.read(settingsControllerProvider.notifier).ensureLoaded();
    final override = ref.read(settingsControllerProvider).configPathOverride;
    if (!configMustBeAppPrivateHere) {
      return (
        resolveConfigPath(appPrivateOnly: false, override: override),
        const <String, String>{},
      );
    }
    final support = await getApplicationSupportDirectory();
    final cache = await getTemporaryDirectory();
    final configPath = resolveConfigPath(
      appPrivateOnly: true,
      appPrivateConfigPath: '${support.path}/rclone.conf',
      override: override,
    );
    if (!HostPlatform.isAndroid) return (configPath, const <String, String>{});
    final times = await probeFileTimes(androidStorageRoot);
    ref.read(fileTimesProvider.notifier).state = times;
    return (
      configPath,
      <String, String>{
        'TMPDIR': cache.path,
        'HOME': support.path,
        // Without this, rclone derives its cache dir from HOME and VFS/preview
        // cache data lands in persistent app storage the OS can't reclaim.
        'XDG_CACHE_HOME': cache.path,
        // Only where the storage refuses them, or nothing could be tried. With
        // it the engine compares files of this device by size alone, and a
        // changed file of the same size is never copied.
        if (times != FileTimes.kept) 'RCLONE_LOCAL_NO_SET_MODTIME': 'true',
        // The parent `rcd` gets --config explicitly, but `core/command` (the
        // console) and the archive subprocess re-exec a FRESH rclone that does
        // NOT inherit that flag. Pass the config via env too so those children
        // read the SAME config (rclone precedence flag > env > default, so the
        // parent is unaffected). Without this they resolve an empty
        // $HOME/.config/rclone/rclone.conf — none of the user's remotes.
        'RCLONE_CONFIG': ?configPath,
      },
    );
  }

  /// The first start of a new install comes before the permission for the
  /// storage, so nothing could be tried. A two-way task made then would be asked
  /// for another first sync at the next start; so the engine starts again now,
  /// while it has nothing to do.
  Future<void> _tryFileTimesAgain() async {
    if (ref.read(fileTimesProvider) != FileTimes.unknown || !state.isReady) {
      return;
    }
    if (ref
        .read(jobsControllerProvider)
        .any(
          (j) => j.status == JobStatus.queued || j.status == JobStatus.running,
        )) {
      return;
    }
    if (await probeFileTimes(androidStorageRoot) == FileTimes.unknown) return;
    await restartEngine();
  }

  /// Download + verify rclone, then start. Triggered from the "not installed" UI.
  Future<void> installAndStart() async {
    state = const EngineUi(
      phase: EnginePhase.provisioning,
      message: 'Preparing…',
    );
    try {
      final path = await RcloneEngine.downloadLatest(
        onStatus: (m) =>
            state = state.copyWith(phase: EnginePhase.provisioning, message: m),
      );
      // This is the stable one, also when a beta was in use.
      await (await BetaEngines.here())?.leave();
      _beta = null;
      ref.invalidate(betaChoiceProvider);
      await _proceedWith(path);
    } catch (e) {
      state = EngineUi(
        phase: EnginePhase.error,
        message: _downloadFailure(e),
        needsDownload: _rclonePath == null,
      );
    }
  }

  static String _downloadFailure(Object error) {
    final said = '$error';
    const offline = [
      'SocketException',
      'ClientException',
      'HandshakeException',
      'TimeoutException',
    ];
    if (offline.any(said.contains)) {
      return 'rclone could not be downloaded. Check your internet connection '
          'and try again.';
    }
    return error is StateError ? error.message : said;
  }

  /// When the engine last ended by itself.
  DateTime? _diedAt;

  /// The engine [client] ended without being asked to. It is started again at
  /// once, unless that has just been done: one that cannot run would go on
  /// forever. What Android closes in the background stays closed until the user
  /// is back.
  @visibleForTesting
  void engineDied(RcloneClient client, {bool closedByOs = false}) {
    final current = state.client;
    if (current == null || engineBehind(current) != engineBehind(client)) {
      return;
    }
    if (current is QuickClient) unawaited(current.closeFiles());
    final now = DateTime.now();
    final before = _diedAt;
    _diedAt = now;
    if (!HostPlatform.isAndroid &&
        !closedByOs &&
        (before == null ||
            now.difference(before) > const Duration(minutes: 1))) {
      state = const EngineUi(phase: EnginePhase.starting);
      unawaited(startAgain());
      return;
    }
    if ((_beta != null || _selectedStable != null) && !closedByOs) {
      state = const EngineUi(phase: EnginePhase.starting);
      unawaited(_giveUpBeta('It stopped by itself twice in a minute.'));
      return;
    }
    // The OS closing a backgrounded engine is routine on Android; say so, so it
    // is not mistaken for a crash worth reporting (#36).
    state = EngineUi(
      phase: EnginePhase.error,
      message: closedByOs
          ? 'Android closed the engine while Airclone was in the '
                'background. Start it again to continue.'
          : 'The engine stopped unexpectedly. Start it again to '
                'continue.',
    );
  }

  /// Starts the engine that was found before, with the password it had. Looks for
  /// one when there is none, or when that one did not start the last time.
  Future<void> startAgain() async {
    if (_resolvedMode != EngineMode.inProcess && _rclonePath == null) {
      return bootstrap();
    }
    await _startWith(password: ref.read(cachePassphraseProvider));
    if (state.phase == EnginePhase.error) _rclonePath = null;
  }

  /// Stop and re-spawn the engine with current settings (e.g. after changing the
  /// global engine flags). Reuses the unlocked config password if one is held.
  /// Use this ONLY when the config FILE is unchanged — for a config-path/content
  /// change use [switchConfigAndStart], which re-gates on the new config.
  Future<void> restartEngine() async {
    // Binary mode needs a located binary; the in-process engine does not. A path
    // override may have been set (Settings) since the last bootstrap without a
    // restart, leaving `_rclonePath` null — re-resolve it here rather than
    // silently no-opping, so a post-config-op restart actually comes back up.
    // On Android installing an engine module moves the app's library folder.
    if (HostPlatform.isAndroid &&
        _rclonePath != null &&
        !File(_rclonePath!).existsSync()) {
      _rclonePath = null;
    }
    if (_resolvedMode != EngineMode.inProcess && _rclonePath == null) {
      _rclonePath = await _findEngine();
      if (_rclonePath == null) return;
    }
    final password = ref.read(cachePassphraseProvider);
    await state.client?.quit();
    await _startWith(password: password);
  }

  /// Stop the running engine WITHOUT tearing down the resolved binary/mode, so a
  /// config-FILE operation ([ConfigTransferController.applyConfigEncryption]) can
  /// rewrite the config with NO second writer racing it — rclone's own OAuth
  /// token auto-save would otherwise write the file concurrently with the
  /// encryption CLI's atomic rename and lose an update. [reloadWithConfigPassword]
  /// brings the engine back afterward. Parks the phase in `starting` (client
  /// cleared) so the UI never shows a "ready" engine wired to a stopped process.
  Future<void> quiesceForConfigOp() async {
    _quiescing = true;
    await state.client?.quit();
    state = const EngineUi(
      phase: EnginePhase.starting,
      message: 'Applying config change…',
    );
  }

  /// True while a config-file op holds the engine down between [quiesceForConfigOp]
  /// and its follow-up restart — lets callers distinguish a deliberate pause from
  /// a crash.
  bool _quiescing = false;
  bool get isQuiescing => _quiescing;

  /// Restart the engine for a CONFIG-PATH / CONFIG-CONTENT change (switch config
  /// file, back to default, replace, or restore). Unlike [restartEngine] — which
  /// reuses the password held for the OLD config against the SAME file — this
  /// re-runs the encryption gate against the RESOLVED NEW config via
  /// [_proceedWith]: detect encryption, try a silent vault unlock, else enter
  /// [EnginePhase.needsPassword]. It first CLEARS the held password so the new
  /// config's actual encryption state decides what unlocks it — otherwise a
  /// switch to an encrypted config would spawn with the wrong password (never
  /// reaching the gate), and a switch to a PLAINTEXT config would leave the stale
  /// password bound to the cache + the Settings "Encrypted" badge lit. The caller
  /// persists the new override BEFORE calling this so [_platformSetup] resolves
  /// the new path.
  Future<void> switchConfigAndStart() async {
    // Binary mode without a located binary can't proceed — (re)bootstrap.
    if (_resolvedMode != EngineMode.inProcess && _rclonePath == null) {
      return bootstrap();
    }
    await state.client?.quit();
    // Drop the previous config's password before re-gating; _proceedWith only
    // reaches for the vault when no session password is held.
    ref.read(cachePassphraseProvider.notifier).state = null;
    await _proceedWith(_rclonePath);
  }

  /// Switch engines after the user changes the [EngineMode] setting: tear down
  /// the current engine, drop the held password, and re-bootstrap so the mode is
  /// resolved afresh (binary ↔ in-process). Resetting the phase clears the
  /// ready-guard so [bootstrap] runs its full resolve-and-start path.
  ///
  /// Going to the program kind, or to in-process while no library or the same
  /// library is open, happens at once. A different library already open in this
  /// process cannot be opened beside: the choice is saved and the note says an
  /// app restart is needed, while the running engine stays as it is.
  Future<void> switchEngineAndStart() async {
    final settings = ref.read(settingsControllerProvider.notifier);
    await settings.ensureLoaded();
    final setting = ref.read(settingsControllerProvider).engineMode;
    final betas = await BetaEngines.here();
    var choice = await _readChoice(betas);
    var plan = await _planEngine(betas, choice, setting: setting);
    // The library has no betas, so choosing a library ends the use of one.
    if (plan.mode == EngineMode.inProcess && choice.version != null) {
      await betas?.leave();
      ref.invalidate(betaChoiceProvider);
      choice = await _readChoice(betas);
      plan = await _planEngine(betas, choice, setting: setting);
    }
    if (plan.mode == EngineMode.inProcess &&
        _openedLibraryPath != null &&
        plan.libraryPath != _openedLibraryPath) {
      await _refreshRestartNote();
      return;
    }
    await state.client?.quit();
    ref.read(cachePassphraseProvider.notifier).state = null;
    state = const EngineUi(phase: EnginePhase.idle);
    await bootstrap();
  }

  /// Choose the engine kind from Settings. Applies at once unless it would open
  /// a different library while another one is already open in this process; then
  /// the setting is saved and the note says Airclone has to restart. Asks
  /// [mayRestart] only when the running engine has to stop now.
  Future<bool> changeEngineMode(
    EngineMode mode, {
    required Future<bool> Function() mayRestart,
  }) async {
    final settings = ref.read(settingsControllerProvider.notifier);
    await settings.ensureLoaded();
    final previous = ref.read(settingsControllerProvider).engineMode;
    if (previous == mode) return true;
    await settings.setEngineMode(mode);
    final betas = await BetaEngines.here();
    var choice = await _readChoice(betas);
    var plan = await _planEngine(betas, choice, setting: mode);
    if (plan.mode == EngineMode.inProcess && choice.version != null) {
      await betas?.leave();
      ref.invalidate(betaChoiceProvider);
      choice = await _readChoice(betas);
      plan = await _planEngine(betas, choice, setting: mode);
    }
    if (plan.mode == EngineMode.inProcess &&
        _openedLibraryPath != null &&
        plan.libraryPath != _openedLibraryPath) {
      await _refreshRestartNote();
      return true;
    }
    final same =
        _resolvedMode == plan.mode &&
        (plan.mode == EngineMode.inProcess
            ? libraryPath == plan.libraryPath
            : _rclonePath == plan.program) &&
        state.isReady;
    if (same) {
      await _refreshRestartNote();
      return true;
    }
    if (!await mayRestart()) {
      await settings.setEngineMode(previous);
      await _refreshRestartNote();
      return false;
    }
    await state.client?.quit();
    ref.read(cachePassphraseProvider.notifier).state = null;
    state = const EngineUi(phase: EnginePhase.idle);
    await bootstrap();
    await _refreshRestartNote();
    return true;
  }

  /// Desktop: download the latest verified rclone, repoint the cached path, and
  /// restart the engine — preserving the held config password so an encrypted
  /// config stays unlocked across the swap. Throws on failure so the caller (the
  /// settings "Update engine" affordance) can surface it inline. Android and the
  /// desktop Microsoft Store (MSIX) build ship a managed engine, so
  /// [RcloneEngine.downloadLatest] throws for them by design (see
  /// [RcloneEngine.isStoreManaged]); the unpackaged zip/installer bundle rclone
  /// but may still update it here.
  Future<void> updateEngine() async {
    final password = ref.read(cachePassphraseProvider);

    // 1. Download + verify BEFORE stopping anything, into a staging file. The
    //    running engine holds its own binary open, and on Windows you cannot
    //    replace a running executable — writing the managed path here is what
    //    made this always fail with "Update failed" once an engine had been
    //    downloaded. Staging first also means a failed download costs nothing:
    //    the working engine is still up and untouched.
    final staged = await RcloneEngine.downloadLatestToStaging();

    // 2. Now stop the engine, releasing the lock on the old binary.
    await state.client?.quit();

    // 3. Swap. The previous binary is kept so a bad engine can be undone.
    final String path;
    try {
      path = await RcloneEngine.installStaged(staged);
    } catch (_) {
      // Swap failed — the old binary is still in place, so bring it back up
      // rather than leaving the user with a stopped engine.
      await _startWith(password: password);
      rethrow;
    }

    _rclonePath = path;
    // "Update engine" downloads + runs a binary — force binary mode for the
    // restart (the in-process library ships with the app and isn't updated here).
    _resolvedMode = EngineMode.binary;
    await _startWith(password: password);

    // _startWith never throws — it parks failures in the error/needsPassword
    // phase for the engine gate. Surface a failed post-update start to the
    // caller explicitly, or Settings would report "Engine updated." while the
    // engine is actually down.
    if (!state.isReady) {
      // 4. The new engine will not run: put the old one back and restart it, so
      //    a bad rclone release cannot leave Airclone permanently broken.
      final failure =
          state.message ?? 'the engine did not start after the update';
      await RcloneEngine.rollbackEngine();
      await _startWith(password: password);
      throw StateError(failure);
    }
    await RcloneEngine.discardPreviousEngine();
  }

  /// The rclone program for everything that starts one beside the engine: the
  /// archive tools and those for the config. It is the one the engine is, so that
  /// both always are the same, and what [_findEngine] finds where the engine is
  /// the library, or did not start. Null where nothing may be started.
  ///
  /// Asked again for each use. No other code looks for a program by itself, or it
  /// would go on with an old one, or with one the engine refused.
  Future<String?> program() async {
    if (!subprocessAllowedHere) return null;
    if (_resolvedMode == EngineMode.binary) {
      final running = _rclonePath;
      if (running != null && await File(running).exists()) {
        if (await BetaEngines.mayStart(running)) return running;
        await _notIntact();
        return _findStable();
      }
    }
    return _findEngine(
      settle: false,
      apply: _resolvedMode == EngineMode.binary,
    );
  }

  /// The downloaded program in use has changed: it is given up and left where it
  /// is, and the engine of Airclone takes over.
  Future<void> _notIntact() async {
    final selected = _beta ?? _selectedStable;
    if (selected == null) return;
    await _noteBetaGivenUp(selected, kEngineChanged);
    if (!_quiescing && !_changing) unawaited(_changeEngine());
  }

  /// Runs the program at [path] from now on; when that is empty, the one that
  /// Airclone finds by itself. [mayRestart] is asked once the program has shown
  /// that it can be used, and only when the engine has to restart: a beta stays
  /// in use, and so does the library when In-process is chosen.
  ///
  /// Returns whether it was changed. Throws an [EngineProgramError] when it
  /// cannot be used; the setting and the engine are then what they were.
  Future<bool> useProgram(
    String path, {
    required Future<bool> Function() mayRestart,
  }) async {
    // Before anything is started, also only to ask for its version.
    if (!subprocessAllowedHere) {
      throw const EngineProgramError(
        'This version of Airclone cannot use another rclone.',
      );
    }
    final wanted = programPathFrom(path);
    if (_changing) {
      throw const EngineProgramError('The engine is still being changed.');
    }
    _changing = true;
    try {
      if (wanted.isNotEmpty) await _checkProgram(wanted);
      final settings = ref.read(settingsControllerProvider.notifier);
      await settings.ensureLoaded();
      final now = ref.read(settingsControllerProvider);
      final choice = await (await BetaEngines.here())?.choice();
      final chosen = choice?.version != null || choice?.series != null;
      final library =
          _resolvedMode == EngineMode.inProcess &&
          now.engineMode == EngineMode.inProcess;
      if (chosen || library) {
        await settings.setRclonePath(wanted);
        return true;
      }
      if (!await mayRestart()) return false;
      final password = ref.read(cachePassphraseProvider);
      await settings.setRclonePath(wanted);
      await _changeEngine();
      // With a password that was right before, being asked for it again means
      // that the program did not start.
      if (state.isReady ||
          (password == null && state.phase == EnginePhase.needsPassword)) {
        return true;
      }
      final why = password == null ? state.message : null;
      await settings.setRclonePath(now.rclonePathOverride);
      await _changeEngine();
      throw EngineProgramError(why ?? 'The engine did not start with it.');
    } finally {
      _changing = false;
    }
  }

  Future<void> _checkProgram(String path) async {
    final file = File(path);
    if (!file.isAbsolute) {
      throw const EngineProgramError('Type the whole path of the program.');
    }
    if (!await file.exists()) {
      throw const EngineProgramError('There is no such file.');
    }
    final says = await versionOf(path);
    if (says == null) {
      throw const EngineProgramError(
        'This file does not run, or it is not rclone.',
      );
    }
    if (!RcloneEngine.meetsMinRclone(says)) {
      throw EngineProgramError(
        '$says is too old. Airclone needs rclone '
        '${RcloneEngine.minRcloneVersion} or newer.',
      );
    }
  }

  static const _unusable =
      'The program is missing, changed or does not run. Choose it again in '
      'Settings to download it anew.';

  /// The program to run. A chosen beta that is gone, or not the version it was,
  /// is given up here, before anything depends on it.
  Future<String?> _findEngine({bool settle = true, bool apply = true}) async {
    final betas = await BetaEngines.here();
    final choice = await _readChoice(betas);
    final pick = await _findProgram(betas, choice, settle: settle);
    if (apply) {
      _beta = pick.beta;
      _selectedStable = pick.pin?.version;
    }
    return pick.path;
  }

  /// With the path from Settings, which has to be read first: at the start of the
  /// app this is the first thing that needs it.
  Future<String?> _findStable() async {
    await ref.read(settingsControllerProvider.notifier).ensureLoaded();
    final own = ref.read(settingsControllerProvider).rclonePathOverride;
    final memory = await _startupMemory();
    final path = await RcloneEngine.findStable(
      overridePath: own,
      startupMemory: memory,
    );
    if (path == null || path != own || !subprocessAllowedHere) return path;
    // A program that is too old, or no longer runs, would end every start and
    // every scheduled run here, although Airclone has an engine of its own.
    final says =
        await (memory?.version(own, () => versionOf(own)) ?? versionOf(own));
    if (says != null && RcloneEngine.meetsMinRclone(says)) return own;
    final instead = await RcloneEngine.findStable(startupMemory: memory);
    if (instead == null) return own;
    logDiagnostic(
      DiagLevel.warning,
      'engine',
      'The program in Settings > rclone engine path is not used',
      detail: says == null
          ? 'It does not run: $own'
          : '$says is older than ${RcloneEngine.minRcloneVersion}: $own',
    );
    return instead;
  }

  Future<StartupProbeMemory?> _startupMemory() async =>
      HostPlatform.isDesktop &&
          subprocessAllowedHere &&
          ref.read(settingsStartProvider).stored
      ? StartupProbeMemory.open(onUsed: () => _rememberedUsed = true)
      : null;

  /// Something remembered from an earlier start stood in for asking rclone.
  bool _rememberedUsed = false;
  bool _askingAgain = false;

  /// Whether the last start failed because the config password does not fit.
  bool _wrongPassword = false;

  /// What the program at [path] says it is, or null when it does not run.
  @protected
  @visibleForTesting
  Future<String?> versionOf(String path) =>
      RcloneEngine.binaryVersion(path, timeout: const Duration(seconds: 15));

  Future<void> _noteBetaGivenUp(String beta, String why) async {
    _beta = null;
    _selectedStable = null;
    logDiagnostic(
      DiagLevel.warning,
      'engine',
      '${engineLabel(beta)} did not work; back to the stable engine',
      detail: why,
    );
    try {
      await (await BetaEngines.here())?.leave(because: why);
    } catch (_) {
      // Then it is tried, and given up, once more at the next start.
    }
    await _clearAttempt();
    ref.invalidate(betaChoiceProvider);
  }

  /// Writes this process's start-attempt marker, so a crash leaves a trace for
  /// the next start. In the foreground it is written before the chosen older
  /// engine is opened; in an OS background task only after the engine has
  /// really opened (`client.start()` returned), so a background termination
  /// before that leaves nothing to count on the next start. Only a chosen
  /// non-current version gets one: 1.76.1 is always tried.
  Future<void> _writeAttempt() async {
    final chosen = _chosenAttempt;
    if (chosen == null) return;
    final memory = await _attemptMemory();
    if (memory == null) return;
    final failures = _attemptBaseFailures >= 1 ? 2 : 1;
    _attemptKey = await memory.starting(
      StartupAttempt(
        pid: processId,
        startedAt: processStartedAt,
        kind: chosen.kind,
        version: chosen.version,
        path: chosen.path,
        failures: failures,
        createdAt: StartupProbeMemory.now().microsecondsSinceEpoch,
      ),
    );
  }

  /// The chosen engine opened and reported ready (or the probe did).
  Future<void> _clearAttempt() async {
    final key = _attemptKey;
    _attemptKey = null;
    if (key == null) return;
    final memory = await _attemptMemory();
    await memory?.started(key);
  }

  Future<void> _giveUpBeta(String why) async {
    final selected = _beta ?? _selectedStable;
    if (selected != null) await _noteBetaGivenUp(selected, why);
    await _changeEngine();
  }

  /// Another program, or beta, is being put in place of the one in use.
  bool _changing = false;

  /// Downloads the beta [version], checks it, and runs it instead of the engine
  /// in use, which goes on working until [mayRestart] has agreed. Returns
  /// whether it did. Throws a [BetaEngineError]; the engine from before is then
  /// in use. A beta that turns out not to start is given up, as at any start.
  Future<bool> useBeta(
    String version, {
    required Future<bool> Function() mayRestart,
    void Function(String message)? onStatus,
  }) async {
    final betas = await BetaEngines.here();
    if (betas == null) {
      throw const BetaEngineError('There are no betas in this Airclone.');
    }
    if (_resolvedMode == EngineMode.inProcess) {
      throw const BetaEngineError(
        'A beta of rclone is a program of its own. Choose Auto or Binary in '
        'Settings first.',
      );
    }
    if (_changing) {
      throw const BetaEngineError('The engine is still being changed.');
    }
    _changing = true;
    try {
      await betas.install(version, onStatus: onStatus);
      if (!await mayRestart()) return false;
      onStatus?.call('Restarting the engine…');
      final before = await betas.choice();
      await betas.choose(version);
      await _changeEngine();
      if (state.phase == EnginePhase.error) {
        // Not even the stable one starts now, so this is not about the beta.
        final why = state.message;
        await _restoreChoice(betas, before);
        throw BetaEngineError(why ?? 'The engine did not start.');
      }
      if (_beta == version) await betas.removeOthers(version);
      return true;
    } finally {
      _changing = false;
      ref.invalidate(betaChoiceProvider);
    }
  }

  /// Puts [before] back after a change that did not work out.
  Future<void> _restoreChoice(BetaEngines engines, BetaChoice before) async {
    if (before.version case final version?) {
      await engines.choose(version);
    } else if (before.series case final series?) {
      await engines.chooseSeries(series);
    } else {
      await engines.leave();
    }
    await _changeEngine();
  }

  /// Choose a pinned earlier series. The engine for the running kind is checked
  /// before anything changes; while a different library is already open in this
  /// process the choice is saved and takes effect after an app restart.
  Future<bool> usePinnedStable(
    PinnedEngineVersion pin, {
    required Future<bool> Function() mayRestart,
    void Function(String message)? onStatus,
    BetaDownloadControl? downloadControl,
  }) async {
    final engines = await BetaEngines.here();
    if (engines == null) {
      throw const BetaEngineError('This build cannot choose a rclone version.');
    }
    if (_changing) {
      throw const BetaEngineError('The engine is still being changed.');
    }
    await ref.read(settingsControllerProvider.notifier).ensureLoaded();
    final setting = ref.read(settingsControllerProvider).engineMode;
    _changing = true;
    try {
      // Auto keeps the in-process engine only while there is no program to run.
      // If the program is missing from a direct download and Auto is chosen,
      // fetch it here rather than treating this as a library-only choice.
      final fetchProgram =
          _resolvedMode == EngineMode.inProcess &&
          setting != EngineMode.inProcess &&
          await engines.installedProgram(pin) == null &&
          await engines.missingProgramIsDownloadable(pin);
      if (_resolvedMode == EngineMode.inProcess && !fetchProgram) {
        final library = await engines.installedLibrary(pin);
        if (library == null || !await BetaEngines.mayStart(library)) {
          throw BetaEngineError(_missingWhy(pin));
        }
        if (_openedLibraryPath == null || library == _openedLibraryPath) {
          // No library open yet, or the same one: can be used at once.
          if (_openedLibraryPath == null && !await mayRestart()) return false;
          await engines.chooseSeries(pin.series);
          if (_openedLibraryPath == null) {
            await _changeEngine();
          } else {
            ref.invalidate(betaChoiceProvider);
            await _refreshRestartNote();
          }
          return true;
        }
        // A different library is already open in this process: never open a
        // second one. The choice is kept for the next start of Airclone.
        await engines.chooseSeries(pin.series);
        ref.invalidate(betaChoiceProvider);
        await _refreshRestartNote();
        return true;
      }
      try {
        await engines.installStable(
          pin,
          onStatus: onStatus,
          control: downloadControl,
        );
      } on BetaEngineError catch (e) {
        if (e.cancelled) rethrow;
        final library = await engines.installedLibrary(pin);
        final usable = library != null && await BetaEngines.mayStart(library);
        if (usable && !await engines.includesProgram(pin)) {
          await ref.read(settingsControllerProvider.notifier).ensureLoaded();
          if (setting == EngineMode.auto) {
            throw BetaEngineError(e.message, canUseInProcess: true);
          }
          if (setting == EngineMode.binary) {
            throw BetaEngineError(
              '${e.message} Switch to Auto or In-process in Settings > Engine '
              'to use the in-process rclone ${pin.version} already in '
              'Airclone.',
            );
          }
        }
        rethrow;
      }
      if (!await mayRestart()) return false;
      onStatus?.call('Restarting the engine…');
      final before = await engines.choice();
      await engines.chooseSeries(pin.series);
      await _changeEngine();
      if (_selectedStable != pin.version && state.isReady) {
        throw const BetaEngineError(
          'The chosen rclone did not start. The current engine is running.',
        );
      }
      if (!state.isReady && state.phase != EnginePhase.needsPassword) {
        await _restoreChoice(engines, before);
        throw const BetaEngineError(
          'The chosen rclone did not start. The previous engine is running.',
        );
      }
      return true;
    } finally {
      _changing = false;
      ref.invalidate(betaChoiceProvider);
    }
  }

  /// Auto mode's same-version fallback when the program could not be
  /// downloaded: switches to the included in-process library of [pin], keeps
  /// the choice and records how to fetch the program later.
  Future<bool> usePinnedLibrary(
    PinnedEngineVersion pin, {
    required Future<bool> Function() mayRestart,
    String why = '',
  }) async {
    final engines = await BetaEngines.here();
    if (engines == null) {
      throw const BetaEngineError('This build cannot choose a rclone version.');
    }
    if (_changing) {
      throw const BetaEngineError('The engine is still being changed.');
    }
    _changing = true;
    try {
      final library = await engines.installedLibrary(pin);
      if (library == null || !await BetaEngines.mayStart(library)) {
        throw BetaEngineError(_missingWhy(pin));
      }
      if (_openedLibraryPath != null && library != _openedLibraryPath) {
        await engines.chooseSeries(pin.series);
        await _noteLibraryWithoutProgram(engines, pin, why);
        ref.invalidate(betaChoiceProvider);
        await _refreshRestartNote();
        return true;
      }
      if (!await mayRestart()) return false;
      final before = await engines.choice();
      await engines.chooseSeries(pin.series);
      await _changeEngine();
      if (_resolvedMode != EngineMode.inProcess ||
          _selectedStable != pin.version) {
        await _restoreChoice(engines, before);
        throw const BetaEngineError(
          'The in-process rclone did not start. The previous engine is '
          'running.',
        );
      }
      await _noteLibraryWithoutProgram(engines, pin, why);
      return true;
    } finally {
      _changing = false;
      ref.invalidate(betaChoiceProvider);
    }
  }

  /// Records the Settings warning (already seen in the dialog) with the way
  /// back to the program, without a second notice on top of the dialog.
  Future<void> _noteLibraryWithoutProgram(
    BetaEngines engines,
    PinnedEngineVersion pin,
    String reason,
  ) async {
    if (await engines.installedProgram(pin) != null) return;
    if (!await engines.missingProgramIsDownloadable(pin)) return;
    await engines.deferSeries(
      pin,
      _olderProgramMissingWhy(pin, reason, inProcess: true),
      told: true,
    );
  }

  /// Back to the engine that Airclone comes with. Needs no internet.
  Future<void> useStable() async {
    final engines = await BetaEngines.here();
    if (_resolvedMode == EngineMode.inProcess) {
      // The current library takes effect at the next start when another one is
      // open here; the running engine stays and the note says so.
      await engines?.leave();
      ref.invalidate(betaChoiceProvider);
      await _refreshRestartNote();
      return;
    }
    await engines?.leave();
    ref.invalidate(betaChoiceProvider);
    await _changeEngine();
    await _refreshRestartNote();
  }

  /// Stops the engine, looks for the one to use now, and starts that with the
  /// password the config was unlocked with.
  Future<void> _changeEngine() async {
    final password = ref.read(cachePassphraseProvider);
    if (state.client case final client?) {
      await _snapshotConfigBeforeChange(client);
      try {
        // Otherwise a drive can stay behind that nothing serves any more.
        await RcApi(
          client,
        ).mount.unmountAll().timeout(const Duration(seconds: 5));
      } catch (_) {}
      await client.quit();
    }
    state = const EngineUi(phase: EnginePhase.starting);
    await _resolveEngine();
    if (_resolvedMode == EngineMode.inProcess &&
        _openedLibraryPath != null &&
        libraryPath != _openedLibraryPath) {
      // A second library must never be opened in this process.
      state = const EngineUi(
        phase: EnginePhase.error,
        message: kLibraryRestartNeeded,
        mode: EngineMode.inProcess,
      );
      await _refreshRestartNote();
      return;
    }
    if (_resolvedMode == EngineMode.binary && _rclonePath == null) {
      state = const EngineUi(
        phase: EnginePhase.notInstalled,
        message: 'The rclone engine was not found.',
        mode: EngineMode.binary,
      );
    } else if (password == null) {
      await _proceedWith(
        _resolvedMode == EngineMode.binary ? _rclonePath : null,
      );
    } else {
      await _startWith(password: password);
    }
    await _refreshRestartNote();
  }

  Future<void> _snapshotConfigBeforeChange(RcloneClient client) async {
    try {
      final path = (await RcApi(client).config.paths())['config'];
      if (path is String && path.isNotEmpty) {
        await (await ConfigBackups.open()).backupActiveConfig(File(path));
      }
    } catch (_) {
      throw const BetaEngineError(
        'The rclone config could not be backed up. The engine was not changed.',
      );
    }
  }

  /// Names of configured clouds whose backend did not exist in [pin]. Only
  /// their names leave the config reader; credentials never reach the UI.
  Future<List<String>> unsupportedRemotesFor(PinnedEngineVersion pin) async {
    final client = state.client;
    if (client == null) return const [];
    final dump = await RcApi(client).config.dump();
    final minor = int.parse(pin.series.split('.').last);
    final missing = <String>{'kdrive', 'dosya', if (minor < 74) 'huaweidrive'};
    final names = <String>[];
    dump.forEach((name, config) {
      if (config is Map && missing.contains(config['type'])) names.add(name);
    });
    names.sort();
    return names;
  }

  /// Provided by the password gate when the config is encrypted.
  Future<void> unlockAndStart(String password) async {
    if (_resolvedMode != EngineMode.inProcess && _rclonePath == null) {
      return bootstrap();
    }
    await _startWith(password: password);
    // A successful interactive unlock is the one moment we hold the plaintext
    // config password with the user watching. Honour their opt-in: stash it in
    // the OS vault so unattended (scheduled/background) runs can unlock the same
    // config later — or wipe any stale copy the moment they've opted out.
    if (!state.isReady) return;
    // Whether they opted in is not known while the settings cannot be read.
    if (!ref.read(settingsStartProvider).stored) return;
    final vault = ref.read(configPasswordVaultProvider);
    // Hydrate the persisted opt-in BEFORE the save-vs-clear decision. On a cold
    // GUI start straight to the password gate this is the first read of the
    // remember provider, whose build() returns the default `false` synchronously
    // and fills from disk asynchronously; awaiting ensureLoaded() makes the
    // decision use the user's actual choice instead of wiping the just-typed
    // working password (which would then break every unattended run on this
    // config). This also removes the headless path's fragile read-ordering
    // dependency — the correct value is guaranteed regardless of read order.
    await ref.read(rememberConfigPasswordProvider.notifier).ensureLoaded();
    if (ref.read(rememberConfigPasswordProvider)) {
      await vault.save(password);
    } else {
      await vault.clear();
    }
  }

  /// Restart the engine after the config's OWN encryption state was changed
  /// out-of-band — Airclone ran `rclone config encryption set/remove` on the
  /// file via [ConfigTransferController.applyConfigEncryption]. Unlike
  /// [switchConfigAndStart] (which re-runs the encryption GATE because it can't
  /// know the new state), here we KNOW the resulting state, so we start straight
  /// with [newPassword] — the password the config now needs, or null after a
  /// decrypt. Persists/clears the OS vault per the remember opt-in exactly like an
  /// interactive [unlockAndStart], so a just-encrypted config stays unlocked for
  /// unattended runs (when opted in) and a just-decrypted one never leaves a stale
  /// password behind. Throws if the engine fails to come back up.
  Future<void> reloadWithConfigPassword(String? newPassword) async {
    // restartEngine reads the held password to respawn with — set it first so the
    // engine comes up against the NEW encryption state (null ⇒ plaintext spawn).
    ref.read(cachePassphraseProvider.notifier).state = newPassword;
    await restartEngine();
    _quiescing = false;
    // Reconcile the OS vault to the new ON-DISK state BEFORE surfacing any restart
    // failure. The encryption CLI already committed the file change atomically, so
    // the vault must match it whether or not the engine came back up — throwing
    // first (as this used to) would strand a stale password after a decrypt or the
    // OLD, now-wrong password after a change if the restart failed.
    final vault = ref.read(configPasswordVaultProvider);
    await ref.read(rememberConfigPasswordProvider.notifier).ensureLoaded();
    if (newPassword != null &&
        newPassword.isNotEmpty &&
        ref.read(rememberConfigPasswordProvider)) {
      await vault.save(newPassword);
    } else {
      await vault.clear();
    }
    if (!state.isReady) {
      throw StateError(
        state.message ??
            'the engine did not restart after the encryption change',
      );
    }
  }

  /// After the engine is resolved (binary located, or in-process library
  /// present): gate on the config password if the config is encrypted, else
  /// start. [rclonePath] is null in in-process mode (there is no binary).
  Future<void> _proceedWith(String? rclonePath) async {
    _rclonePath = rclonePath;
    final (configPath, _) = await _platformSetup();
    if (await _isConfigEncrypted(configPath)) {
      // Encrypted config. Before gating on manual entry, try a password the user
      // chose to remember in the OS vault (the headless-unlock prerequisite): a
      // successful read is a silent unlock straight to start, while a wrong or
      // absent one falls through to the needsPassword gate exactly as before. We
      // only reach for it on a cold start (no session password held yet).
      if (ref.read(cachePassphraseProvider) == null) {
        // Biometric release gate (plan §6). Biometric adds NO crypto — the OS
        // keystore already holds the password; a successful fingerprint/face
        // prompt merely *releases* it here instead of showing the typing gate.
        // Hydrate both opt-ins first (their build() default is a synchronous
        // `false` that fills from disk on a later microtask), then gate: only
        // when the user opted into biometric unlock AND into remembering the
        // password AND the device actually has a biometric do we prompt — and
        // we require it BEFORE reading the stored secret, so the plaintext is
        // never pulled into memory unless the prompt passes. A failed/cancelled/
        // locked-out prompt (or no biometrics / opt-in off) leaves the release
        // exactly as today: silent when un-gated, manual gate when the vault is
        // empty or the wrong password. Biometric NEVER hard-blocks startup.
        await ref.read(rememberConfigPasswordProvider.notifier).ensureLoaded();
        await ref.read(biometricUnlockOptInProvider.notifier).ensureLoaded();
        final biometricOptIn = ref.read(biometricUnlockOptInProvider);
        final rememberOptIn = ref.read(rememberConfigPasswordProvider);
        // Only probe the biometric hardware (a platform call) once the cheap
        // opt-in flags say it could matter — non-opted-in launches pay nothing.
        final available = (biometricOptIn && rememberOptIn)
            ? await ref.read(biometricUnlockProvider).available()
            : false;
        // Nothing may be stored without that opt-in. When it is, the settings
        // were lost, and the fingerprint prompt that guarded it with them.
        var mayReleaseVault = rememberOptIn;
        if (biometricGateApplies(
          biometricOptIn: biometricOptIn,
          rememberOptIn: rememberOptIn,
          available: available,
        )) {
          mayReleaseVault = await ref
              .read(biometricUnlockProvider)
              .authenticate('Unlock your rclone config');
        }
        if (mayReleaseVault) {
          final remembered = await ref.read(configPasswordVaultProvider).read();
          if (remembered != null && remembered.isNotEmpty) {
            await _startWith(password: remembered);
            if (state.isReady) return;
          }
        }
      }
      state = EngineUi(
        phase: EnginePhase.needsPassword,
        message:
            'Your rclone config is encrypted. Enter its password to unlock.',
        mode: _resolvedMode,
      );
      return;
    }
    await _startWith();
  }

  /// Is the resolved config encrypted? Binary mode asks rclone (or reads the
  /// header when the path is explicit); in-process mode has no binary to spawn,
  /// so it resolves the config path (explicit override, else asks the library
  /// via `config/paths`) and reads the header directly.
  Future<bool> _isConfigEncrypted(String? configPath) async {
    if (_resolvedMode == EngineMode.inProcess) {
      final path = configPath ?? await _probeLibraryConfigPath();
      if (path == null) return false;
      return RcloneEngine.isConfigEncrypted('', configPath: path);
    }
    final program = _rclonePath!;
    final memory = configPath == null && ref.read(engineFlagsProvider).isEmpty
        ? await _startupMemory()
        : null;
    return RcloneEngine.isConfigEncrypted(
      program,
      configPath: configPath,
      startupMemory: memory,
      standardUnixSearch:
          memory != null &&
          await RcloneEngine.usesStandardUnixConfigSearch(program),
    );
  }

  /// The client the config-path probe opens. The chosen library, never 1.76.1
  /// first, or the choice could never apply in this process.
  @protected
  @visibleForTesting
  RcloneClient probeClient(String path) => FfiRcloneClient(libraryPath: path);

  /// Ask the in-process engine where its config file lives (the `config/paths`
  /// RC method), so we can check encryption without a binary. Starts a throwaway
  /// library engine with no password — `config/paths` returns the path without
  /// decrypting, so this works even for an encrypted config. Null on any failure
  /// (then we assume unencrypted and let the real start surface any error).
  Future<String?> _probeLibraryConfigPath() async {
    final path = libraryPath;
    if (_openedLibraryPath != null && _openedLibraryPath != path) return null;
    if (!await BetaEngines.mayStart(path)) return null;
    _openedLibraryPath = path;
    if (!backgroundTask) await _writeAttempt();
    final probe = probeClient(path);
    try {
      await probe.start();
      await _clearAttempt();
      final res = await RcApi(probe).config.paths();
      final found = res['config'];
      return (found is String && found.isNotEmpty) ? found : null;
    } catch (_) {
      await _clearAttempt();
      return null;
    } finally {
      await probe.quit();
    }
  }

  /// Starts the engine. When it does not start and something remembered led to
  /// it, that is forgotten and rclone asked again, once: a program that no
  /// longer runs then gives way to the other one, as without the memory.
  Future<void> _startWith({String? password}) async {
    await _startChosen(password: password);
    // Only an engine that runs can say that the password is wrong.
    if (state.isReady || _wrongPassword) _rememberedUsed = false;
    if (!_rememberedUsed || _askingAgain) return;
    if (_resolvedMode == EngineMode.inProcess) return;
    _rememberedUsed = false;
    _askingAgain = true;
    try {
      final (before, failed) = (_rclonePath, state);
      state = const EngineUi(phase: EnginePhase.starting);
      await (await _startupMemory())?.forget();
      final path = await _findEngine();
      final mode = await _resolveEngineMode(binaryAvailable: path != null);
      if (mode == EngineMode.binary && path == null) {
        state = failed;
        return;
      }
      final other = mode != _resolvedMode || path != before;
      _rclonePath = path;
      _resolvedMode = mode;
      if (password != null) {
        other ? await _startChosen(password: password) : state = failed;
        return;
      }
      final (configPath, _) = await _platformSetup();
      if (other || await _isConfigEncrypted(configPath)) {
        await _proceedWith(path);
      } else {
        state = failed;
      }
    } finally {
      _askingAgain = false;
      _rememberedUsed = false;
    }
  }

  /// Starts the engine. When that is a beta and it does not start, the stable one
  /// is tried the same way: if that one starts, the beta was the reason and is
  /// given up. If not, it is something else, and the beta stays the one to start the
  /// next time.
  Future<void> _startChosen({String? password}) async {
    await _startOnce(password: password);
    if (_resolvedMode == EngineMode.inProcess ||
        state.isReady ||
        _wrongPassword) {
      return;
    }
    final selected = _beta ?? _selectedStable;
    await ref.read(settingsControllerProvider.notifier).ensureLoaded();
    final setting = ref.read(settingsControllerProvider).engineMode;
    if (selected != null) {
      // Auto: a chosen older version whose program cannot start stays chosen
      // through its library, when that library is here.
      if (setting == EngineMode.auto) {
        final pin = pinnedEngineVersions
            .where((p) => p.version == selected)
            .firstOrNull;
        if (pin != null && pin.version != currentEngineVersion.version) {
          if (await _tryChosenLibrary(pin, password: password)) return;
        }
      }
      final (path, failed) = (_rclonePath, state);
      final priorAttempt = _chosenAttempt;
      final stable = await _findStable();
      final mode = await _resolveEngineMode(binaryAvailable: stable != null);
      if (!(mode == EngineMode.binary && stable == null)) {
        _rclonePath = stable;
        _resolvedMode = mode;
        _chosenAttempt = null;
        await _startOnce(password: password);
        if (state.isReady) {
          final pin = pinnedEngineVersions
              .where((p) => p.version == selected)
              .firstOrNull;
          final why = password == null && failed.message != null
              ? failed.message!
              : 'It did not start.';
          await _noteBetaGivenUp(
            selected,
            setting == EngineMode.auto &&
                    pin != null &&
                    pin.version != currentEngineVersion.version
                ? 'It did not start and its library is not here, so rclone '
                      '${currentEngineVersion.version} runs instead.'
                : why,
          );
          return;
        }
        _rclonePath = path;
        _resolvedMode = EngineMode.binary;
        _chosenAttempt = priorAttempt;
      }
    }
    // Auto: when the program cannot run, fall back to in-process, staying on
    // the chosen version when its library is here.
    if (await _tryAutoInProcess(password: password)) return;
  }

  Future<bool> _canOpenLibrary(String path) async {
    if (_openedLibraryPath != null && _openedLibraryPath != path) return false;
    return BetaEngines.mayStart(path);
  }

  Future<bool> _startInProcess(
    String path, {
    required String? version,
    String? password,
  }) async {
    if (_openedLibraryPath != null && _openedLibraryPath != path) return false;
    _resolvedMode = EngineMode.inProcess;
    _libraryPath = path;
    _selectedStable = version != null && version != currentEngineVersion.version
        ? version
        : null;
    _beta = null;
    _chosenAttempt = version != null && version != currentEngineVersion.version
        ? (kind: 'library', version: version, path: path)
        : null;
    if (password != null) {
      await _startOnce(password: password);
    } else {
      await _proceedWith(null);
    }
    // The library was attempted. Even when it failed, no other engine is
    // opened in this start: the next start goes back to 1.76.1.
    return true;
  }

  Future<bool> _tryChosenLibrary(
    PinnedEngineVersion pin, {
    String? password,
  }) async {
    final betas = await BetaEngines.here();
    final path = await betas?.installedLibrary(pin);
    if (path == null || !await _canOpenLibrary(path)) return false;
    return _startInProcess(path, version: pin.version, password: password);
  }

  Future<bool> _tryAutoInProcess({String? password}) async {
    if (!subprocessAllowedHere || HostPlatform.isAndroid) return false;
    await ref.read(settingsControllerProvider.notifier).ensureLoaded();
    if (ref.read(settingsControllerProvider).engineMode != EngineMode.auto) {
      return false;
    }
    final betas = await BetaEngines.here();
    final choice = await _readChoice(betas);
    final pin = pinnedEngineForSeries(choice.series ?? '');
    if (pin != null && pin.version != currentEngineVersion.version) {
      final path = await betas?.installedLibrary(pin);
      if (path != null && await _canOpenLibrary(path)) {
        return _startInProcess(path, version: pin.version, password: password);
      }
    }
    final currentPath = currentLibraryPath;
    if (!libraryHere || !await _canOpenLibrary(currentPath)) return false;
    if (pin != null && pin.version != currentEngineVersion.version) {
      await _noteBetaGivenUp(pin.version, _missingWhy(pin, saysRuns: true));
    } else if (choice.version != null) {
      await _noteBetaGivenUp(
        choice.version!,
        'It did not start, so rclone ${currentEngineVersion.version} runs '
        'in-process.',
      );
    }
    final attempted = await _startInProcess(
      currentPath,
      version: currentEngineVersion.version,
      password: password,
    );
    if (attempted && state.isReady) {
      logDiagnostic(
        DiagLevel.notice,
        'engine',
        'rclone ${currentEngineVersion.version} runs in-process',
      );
    }
    return attempted;
  }

  /// The client that runs the program at [path].
  @visibleForTesting
  RcloneClient programClient(
    String path, {
    String? configPath,
    String? password,
    Map<String, String> extraEnv = const {},
  }) {
    final http = HttpRcloneClient(
      // Byte-identical to the temp-file names Airclone has always used, so a
      // fresh launch still reaps an `rcd` orphaned by an older version.
      instanceTag: 'airclone',
      rclonePath: path,
      configPath: configPath,
      configPassword: password,
      // Stripped HERE rather than in the tokenizer: this is the one place a
      // user's flags become the engine's own argv, and it is the only place
      // the rc-hardening policy applies. See kRefusedEngineFlags.
      extraArgs: stripRcHardeningOverrides(
        parseEngineFlags(ref.read(engineFlagsProvider)),
      ),
      extraEnv: extraEnv,
      // The Web UI's pages follow their own jobs; no expiry sweep while it is on.
      sweepsBlocked: () => ref.read(webUiOnProvider),
      logSink: logEngineEvent,
      // The pane counts hidden entries; the ring only records that the
      // condition happened. See undecryptable_names.dart.
      onUndecryptableName: noteUndecryptableName,
      // Debug builds echo every engine line; release builds must not — those
      // lines can carry this session's rc credentials.
      echoEngineLines: kDebugMode,
    );
    // If rcd dies out from under us (crash, Android LMK), don't keep showing
    // a "ready" engine wired to a corpse.
    http.before = OldEngineGuard(http).check;
    http.beforeProcess = () async {
      if (await BetaEngines.mayStart(path)) return;
      // Not while it is being started: the start falls back by itself.
      if (state.isReady) await _notIntact();
      throw RcloneException('core/command', kEngineChanged);
    };
    http.onDied = () =>
        engineDied(http, closedByOs: http.lastExit?.closedByOs ?? false);
    return http;
  }

  /// The client that runs librclone inside the app, with the same guard for
  /// older versions as in front of a program.
  @visibleForTesting
  RcloneClient libraryClient(
    String path, {
    String? configPath,
    String? password,
    String? previewCacheDir,
    LibrcloneEngine? engine,
  }) {
    final ffi = FfiRcloneClient(
      libraryPath: path,
      configPath: configPath,
      configPassword: password,
      previewCacheDir: previewCacheDir,
      logSink: logEngineEvent,
      engine: engine,
    );
    ffi.before = OldEngineGuard(ffi).check;
    return ffi;
  }

  Future<void> _startOnce({String? password}) async {
    _wrongPassword = false;
    state = EngineUi(
      phase: EnginePhase.starting,
      message: 'Starting engine…',
      mode: _resolvedMode,
    );
    final (configPath, extraEnv) = await _platformSetup();
    final RcloneClient engine;
    if (_resolvedMode == EngineMode.inProcess) {
      final path = libraryPath;
      if (_openedLibraryPath != null && _openedLibraryPath != path) {
        state = const EngineUi(
          phase: EnginePhase.error,
          message: kLibraryRestartNeeded,
          mode: EngineMode.inProcess,
        );
        return;
      }
      if (!await BetaEngines.mayStart(path)) {
        state = const EngineUi(
          phase: EnginePhase.error,
          message: kLibraryDamaged,
          mode: EngineMode.inProcess,
        );
        return;
      }
      // In-process librclone. Its preview byte-bridge needs a cache dir of its
      // own, which it prunes, since there is no rcd file server. No onDied: an
      // in-process engine is as alive as the app.
      final cacheDir = await previewCacheDir();
      _openedLibraryPath = path;
      if (!backgroundTask) await _writeAttempt();
      unawaited(sweepLegacyPreviewFiles());
      engine = libraryClient(
        path,
        configPath: configPath,
        password: password,
        previewCacheDir: cacheDir,
      );
    } else {
      if (!backgroundTask) await _writeAttempt();
      engine = programClient(
        _rclonePath!,
        configPath: configPath,
        password: password,
        extraEnv: extraEnv,
      );
    }
    // For the servers of Quick Connect, which go on when the engine starts again.
    final client = QuickClient(engine, ref.read(quickTableProvider));
    try {
      await client.start();
      // Background starts write their marker only after the engine really
      // opened, not before: the OS ending the app while it was starting is not
      // an engine crash.
      if (backgroundTask) await _writeAttempt();
      final status = await client.status();
      // Refuse to run an engine older than the supported minimum: it misses RC
      // methods we depend on and carries the published rclone RC CVEs. Enter the
      // error phase so EngineGate offers the download/Retry CTA (which downloads
      // the latest and overwrites the stale managed/PATH binary).
      final reported = status.version;
      if (reported != null && !RcloneEngine.meetsMinRclone(reported)) {
        await client.quit();
        await _clearAttempt();
        state = EngineUi(
          phase: EnginePhase.error,
          message:
              'rclone $reported is older than the minimum '
              '${RcloneEngine.minRcloneVersion} — update the engine to '
              'continue.',
          needsDownload: true,
          mode: _resolvedMode,
        );
        return;
      }
      final chosen = _chosenAttempt;
      if (chosen != null && reported != chosen.version) {
        throw StateError(
          'rclone ${reported ?? 'gave no version'}, not ${chosen.version}',
        );
      }
      // An engine starts with any password: it reads the config at the first
      // question about it. Without that question a wrong one would count as
      // right here, and everything after it would fail.
      if (password != null) await client.rpc('config/listremotes');
      // Bind the at-rest cache key to the config password (null when the config
      // is unencrypted → the cache falls back to a per-remote-name key).
      ref.read(cachePassphraseProvider.notifier).state = password;
      startupMark('engine ready');
      await _clearAttempt();
      state = EngineUi(
        phase: EnginePhase.ready,
        version: status.version,
        client: client,
        builtIn: await _engineIsBuiltIn(),
        mode: _resolvedMode,
      );
    } catch (e) {
      await client.quit();
      // The start returned to us (failed, wrong password, error): no death
      // left this marker, so it must not count as a crash next time.
      await _clearAttempt();
      _wrongPassword = password != null && isWrongConfigPassword(e);
      if (password != null) {
        state = EngineUi(
          phase: EnginePhase.needsPassword,
          message: _wrongPassword
              ? 'Wrong password, try again'
              : 'The engine failed to start, try again',
          mode: _resolvedMode,
        );
      } else if (_resolvedMode == EngineMode.inProcess) {
        final chosenVersion = _chosenAttempt?.version;
        if (chosenVersion != null) {
          await _noteBetaGivenUp(chosenVersion, kEngineDidNotStart);
          state = EngineUi(
            phase: EnginePhase.error,
            message:
                'rclone $chosenVersion did not start. Restart Airclone to use '
                'rclone ${currentEngineVersion.version}.',
            mode: EngineMode.inProcess,
          );
        } else {
          state = EngineUi(
            phase: EnginePhase.error,
            message: '$e',
            mode: EngineMode.inProcess,
          );
        }
      } else {
        state = EngineUi(
          phase: EnginePhase.error,
          message: '$e',
          mode: EngineMode.binary,
        );
      }
    }
  }

  /// Whether the engine just started is the one that came with Airclone.
  Future<bool> _engineIsBuiltIn() async {
    if (HostPlatform.isWeb) return false;
    final inProcess = _resolvedMode == EngineMode.inProcess;
    final android = HostPlatform.isAndroid;
    final beta = _beta != null;
    String? bundled;
    if (!inProcess && !android && !beta) {
      bundled = await RcloneEngine.bundledDesktopBinary();
    }
    await ref.read(settingsControllerProvider.notifier).ensureLoaded();
    return RcloneEngine.engineIsBuiltIn(
      isWeb: false,
      inProcess: inProcess,
      isAndroid: android,
      isBeta: beta,
      runningPath: _rclonePath,
      bundledPath: bundled,
      overridePath: ref.read(settingsControllerProvider).rclonePathOverride,
    );
  }
}

/// Whether [error] is rclone's answer to a config password that does not fit.
bool isWrongConfigPassword(Object error) {
  final text = '$error';
  return text.contains('unable to decrypt configuration') ||
      // One that is empty but for spaces is refused before it is tried.
      text.contains('failed to set config password');
}

/// Whether this Airclone can run betas of rclone.
/// Whether a version of the engine may be chosen here, a beta or not.
final engineChoiceAllowedProvider = Provider<bool>(
  (ref) =>
      ref.watch(betaEngineAllowedProvider) ||
      (BetaEngines.platformSource()?.canChoose ?? false),
);

final betaEngineAllowedProvider = Provider<bool>(
  (_) => BetaEngines.allowedHere,
);

/// Which beta was chosen, or given up. [EngineController] says when to look
/// again.
final betaChoiceProvider = FutureProvider<BetaChoice>(
  (ref) async =>
      await (await BetaEngines.here())?.choice() ?? const BetaChoice(),
);

/// When the engine in use was built. Null for a stable one.
final engineBuiltProvider = FutureProvider<DateTime?>(
  (ref) => BetaEngines.builtOn(
    ref.watch(engineControllerProvider.select((e) => e.version)),
  ),
);

final engineControllerProvider = NotifierProvider<EngineController, EngineUi>(
  EngineController.new,
);

/// Set when the saved choice or kind needs an app restart (another library is
/// already open in this process). Null when nothing is waiting.
final engineRestartNoteProvider = StateProvider<String?>((_) => null);

/// Whether this build carries the in-process library at all.
final inProcessLibraryAvailableProvider = Provider<bool>(
  (_) => librcloneLibraryAvailable(),
);
