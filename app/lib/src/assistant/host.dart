/// The part of the app that programs outside talk to, and the app started for
/// them alone (`--assistant-host`).
///
/// That one is the ordinary app with its window not shown, as with `--tray`. It
/// takes part in the rule that there is one Airclone: opening Airclone shows this
/// one, and from then on nothing about it is special. If nobody opens it, it ends
/// when it was not needed for a while.
library;

import 'dart:async';
import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../rclone/beta_engine.dart';
import '../rclone/models/job.dart';
import '../rclone/models/remote.dart';
import '../state/app_info.dart';
import '../state/browser_controller.dart';
import '../state/build_flavor.dart';
import '../state/close_to_tray.dart';
import '../state/desktop_window.dart';
import '../state/diagnostics.dart';
import '../state/engine_controller.dart';
import '../state/engine_mode.dart';
import '../state/follows_links.dart';
import '../state/host_platform.dart';
import '../state/jobs_controller.dart';
import '../state/local_locations.dart';
import '../state/places.dart';
import '../state/tray_controller.dart';
import '../state/window_tabs.dart';
import '../ui/beta_engine_section.dart' show betaGivenUpMessage;
import 'activity_log.dart';
import 'approval.dart';
import 'bridge.dart';
import 'console_action.dart';
import 'bridge_server.dart';
import 'core.dart';
import 'errors.dart';
import 'settings.dart';
import 'window_actions.dart';

const kAssistantHostFlag = '--assistant-host';

/// Whether this Airclone answers other programs at all.
bool get assistantPossibleHere => HostPlatform.isDesktop && !kMacAppStoreBuild;

/// Done once the user, or a second launch, has brought the window up. The runner
/// answers only then.
final windowShownProvider = Provider<Future<void>>((_) async {
  try {
    await const MethodChannel(
      'airclone/window',
    ).invokeMethod<void>('untilShown');
  } on MissingPluginException {
    // A runner that cannot say it counts as shown: then nothing ends by itself.
  }
});

/// How a program outside gets in. Null where none can.
final bridgeListenProvider = Provider<BridgeListen?>(
  (_) => assistantPossibleHere ? bridgeListen : null,
);

/// The running engine. Waits while it starts.
Future<RcloneClient> _engine(
  Ref ref, {
  Duration timeout = const Duration(seconds: 30),
}) async {
  final ready = Completer<RcloneClient>();
  void look(EngineUi now) {
    if (ready.isCompleted) return;
    if (now.isReady) return ready.complete(now.client!);
    final why = switch (now.phase) {
      EnginePhase.needsPassword => AssistantCode.configLocked,
      EnginePhase.notInstalled || EnginePhase.error => AssistantCode.engineDown,
      _ => null,
    };
    if (why != null) ready.completeError(AssistantError(why));
  }

  final sub = ref.listen(
    engineControllerProvider,
    (_, now) => look(now),
    fireImmediately: true,
  );
  try {
    return await ready.future.timeout(
      timeout,
      onTimeout: () => throw const AssistantError(AssistantCode.engineDown),
    );
  } finally {
    sub.close();
  }
}

/// The one missing-program reason a CLI should print.
///
/// Reads the saved choice before touching the engine: a call with no older
/// series chosen and no untold fallback returns at once, so `cli status` and
/// settings calls never wait for the engine. Only a chosen older series waits,
/// for at most 3 s, for the engine to settle and write its fallback reason; if
/// it does not settle in time this welcome has no warning.
Future<String?> _engineWarning(Ref ref) async {
  final betas = await BetaEngines.here();
  if (betas == null) return null;
  final first = await betas.choice();
  if (first.series == null) {
    return first.left != null && !first.told ? betaGivenUpMessage(first) : null;
  }
  try {
    await _engine(ref, timeout: const Duration(seconds: 3));
  } catch (_) {
    return null;
  }
  final after = await betas.choice();
  return after.left != null && !after.told ? betaGivenUpMessage(after) : null;
}

class _QuestionWindow implements QuestionWindow {
  const _QuestionWindow();
  @override
  Future<bool> showQuestion() async =>
      await DesktopWindow.showQuestion() != null;
  @override
  Future<bool> endQuestion() => DesktopWindow.endQuestion();
}

final approvalsProvider = Provider<Approvals>(
  (_) => Approvals(const _QuestionWindow()),
);

class RealWindow implements AppWindow {
  RealWindow(this._ref);
  final Ref _ref;

  @override
  List<Job> get transfers => _ref.read(jobsControllerProvider);

  @override
  Future<void> stopTransfer(int id) =>
      _ref.read(jobsControllerProvider.notifier).stop(id);

  @override
  Future<void> show(SavedPlace place, String folder, {String? file}) async {
    BrowserController pane() =>
        _ref.read(paneProvider(_ref.read(activePaneProvider)).notifier);
    final now = _ref.read(paneProvider(_ref.read(activePaneProvider)));
    // Not another tab each time the same one is asked for.
    if (now.activeIsConsole ||
        now.remote != place.remote ||
        now.openFolder != folder) {
      if (_ref.read(windowTabsProvider).enabled) {
        _ref
            .read(windowTabsProvider.notifier)
            .openNew(remote: place.remote, path: folder);
      } else {
        pane().newTab();
        unawaited(pane().goTo(place.remote, folder));
      }
    }
    if (file != null) unawaited(pane().showEntry(folder, file));
    await DesktopWindow.show();
  }

  @override
  void changed(Remote remote) {
    for (final index in [0, 1]) {
      final pane = paneProvider(index);
      if (_ref.exists(pane) && _ref.read(pane).remote == remote) {
        unawaited(_ref.read(pane.notifier).refresh());
      }
    }
  }
}

final consoleRunsProvider = Provider<ConsoleRuns>((_) => ConsoleRuns());

class _RealConsoleJobs implements ConsoleJobs {
  _RealConsoleJobs(this._ref);
  final Ref _ref;

  JobsController get _jobs => _ref.read(jobsControllerProvider.notifier);

  @override
  int start(String source) => _jobs
      .add(
        type: JobType.command,
        source: source,
        dest: '',
        status: JobStatus.running,
      )
      .id;

  @override
  void onStop(int id, Future<void> Function() stop) =>
      _jobs.registerCancel(id, stop);

  @override
  void finish(int id, JobStatus status, {String? error}) =>
      _jobs.markDone(id, status, error: error);
}

final assistantCoreProvider = FutureProvider<AssistantCore>((ref) async {
  // Never asked for there. With this the compiler leaves all of it out of the
  // phone apps, which tool/release_mobile.py looks after.
  if (!assistantPossibleHere) throw UnsupportedError('Not in this app.');
  final folder = (await getApplicationSupportDirectory()).path;
  File file(String name) => File('$folder${Platform.pathSeparator}$name');
  return AssistantCore(
    settings: AssistantSettingsFile(file('assistant.json')),
    log: ActivityLog(file('assistant.jsonl')),
    engine: () => _engine(ref),
    engineIsUp: () => ref.read(engineControllerProvider).isReady,
    engineKind: () {
      final mode = ref.read(engineControllerProvider).mode;
      return mode == null ? null : engineModeLabel(mode);
    },
    engineWarning: () => _engineWarning(ref),
    followsLinks: () => followsLinks(ref) ?? true,
    window: RealWindow(ref),
    approvals: ref.read(approvalsProvider),
    read: ref.read,
    consoleJobs: _RealConsoleJobs(ref),
    consoleRuns: ref.read(consoleRunsProvider),
    places: (client) async {
      await ref.read(userLocationsProvider.notifier).ready;
      return PlaceCatalog.read(
        client,
        local: [
          for (final l in ref.read(userLocationsProvider)) l.remote,
          for (final l in ref.read(drivesProvider)) l.remote,
        ],
      );
    },
  );
});

/// Listens for programs outside for as long as the app runs. With [hidden] the
/// app was started for them, and ends when it is not needed.
class AssistantHost extends ConsumerStatefulWidget {
  const AssistantHost({
    super.key,
    required this.child,
    this.hidden = false,
    this.idle = const Duration(minutes: 5),
    this.look = const Duration(seconds: 15),
  });

  final Widget child;
  final bool hidden;
  final Duration idle;

  /// How often it looks whether it is still needed.
  final Duration look;

  @override
  ConsumerState<AssistantHost> createState() => _AssistantHostState();
}

class _AssistantHostState extends ConsumerState<AssistantHost> {
  BridgeServer? _server;
  Timer? _idle;
  var _closed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_listen());
    if (widget.hidden) _endWhenIdle();
  }

  Future<void> _listen() async {
    final listen = ref.read(bridgeListenProvider);
    if (listen == null) return;
    try {
      final core = await ref.read(assistantCoreProvider.future);
      final version = await ref.read(appVersionProvider.future);
      final listener = await listen();
      if (_closed) return await listener.close();
      _server = BridgeServer(core, listener, version: version);
    } catch (e) {
      logDiagnostic(
        DiagLevel.error,
        'assistant',
        'Other programs cannot reach this Airclone.',
        detail: e,
      );
    }
  }

  void _endWhenIdle() {
    var shown = false;
    unawaited(
      ref.read(windowShownProvider).then((_) {
        shown = true;
        _idle?.cancel();
      }),
    );
    if (HostPlatform.isMacOS) {
      // There the window is up, only not to be seen: without it the engine of
      // Flutter does not start.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!shown) unawaited(DesktopWindow.hide());
      });
    }
    final started = DateTime.now();
    _idle = Timer.periodic(widget.look, (timer) async {
      if (!await _isIdle(started) || shown || !timer.isActive) return;
      timer.cancel();
      // First, so that nobody gets in while it ends.
      await _close();
      // The way a quit from the tray goes, which stops the engine too.
      await ref.read(trayControllerProvider).requestQuit();
    });
  }

  Future<bool> _isIdle(DateTime started) async {
    final core = await ref.read(assistantCoreProvider.future);
    if (core.running > 0) return false;
    final last = core.lastUsed.isAfter(started) ? core.lastUsed : started;
    if (DateTime.now().difference(last) < widget.idle) return false;
    if (ref
        .read(jobsControllerProvider)
        .any((j) => j.isRunning || j.isQueued)) {
      return false;
    }
    // A drive that was connected needs this engine.
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return true;
    try {
      return (await RcApi(client).mount.listMounts()).isEmpty;
    } catch (_) {
      return true; // This engine cannot connect one.
    }
  }

  Future<void> _close() async {
    _closed = true;
    _idle?.cancel();
    final server = _server;
    _server = null;
    await server?.close();
  }

  @override
  void dispose() {
    unawaited(_close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// No icon for an Airclone that nobody has opened, unless the user wants it to
/// stay in the tray anyway.
class HiddenTray extends TrayController {
  HiddenTray(this._own) : super(_own);
  final Ref _own;

  @override
  Future<void> start() async {
    final wanted = _own.read(closeToTrayProvider.notifier);
    await wanted.ensureLoaded();
    if (_own.read(closeToTrayProvider) != true) {
      await _own.read(windowShownProvider);
    }
    await super.start();
  }
}

final hiddenTrayOverride = trayControllerProvider.overrideWith((ref) {
  final tray = HiddenTray(ref);
  ref.onDispose(() => unawaited(tray.stop()));
  return tray;
});
