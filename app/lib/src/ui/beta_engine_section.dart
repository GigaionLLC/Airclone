import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/android_engine_source.dart' show kEngineDownloadSize;
import '../rclone/beta_engine.dart';
import '../rclone/engine_version_source.dart' show EngineDelivery;
import '../rclone/engine_versions.dart';
import '../rclone/rclone_engine.dart';
import '../rclone/rclone_version.dart';
import '../state/engine_controller.dart';
import '../state/task_runner.dart';
import '../state/tasks_controller.dart';
import '../state/transfer_options.dart';
import '../state/build_flavor.dart';
import '../state/diagnostics.dart';
import '../state/engine_mode.dart';
import '../state/host_platform.dart';
import '../state/reconnect.dart';
import '../state/settings_controller.dart';
import 'engine_restart_dialog.dart';
import 'escape_cancels.dart';
import 'theme/tokens.dart';

/// The question before the first beta. Not dismissed by a stray click.
Future<bool> confirmBetaEngine(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dctx) => EscapeCancels(
        child: AlertDialog(
          title: const Text('Use a beta of rclone?'),
          scrollable: true,
          content: const Text(
            'A beta is for trying a fix before it is released. It can have '
            'faults of its own, also ones that damage files.\n\n'
            'rclone publishes no checksums for betas. Airclone can only check '
            'that the download comes from rclone.org over a secure connection '
            '(HTTPS).\n\n'
            'The stable engine stays installed, and you can go back to it here '
            'at any time.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dctx, true),
              child: const Text('Use a beta'),
            ),
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(dctx, false),
              child: const Text('Stay on stable'),
            ),
          ],
        ),
      ),
    ) ??
    false;

/// What Airclone says when it stopped using an engine by itself.
String betaGivenUpText(BetaChoice choice) {
  if (choice.why case final why?
      when why.contains(kEngineNotIncludedInBuild) || choice.series != null) {
    return why;
  }
  return '${engineLabel(choice.left)} did not work, so Airclone went back to '
      'the stable engine.';
}

/// [betaGivenUpText] with why it stopped, in one message for a snack bar or a
/// background log.
String betaGivenUpMessage(BetaChoice choice) {
  final text = betaGivenUpText(choice);
  final why = choice.why;
  return why == null || text.contains(why) ? text : '$text $why';
}

/// The in-process browser sign-in limit of [pin], for the list in
/// [confirmOlderEngine].
String olderEngineBrowserSignInLimit(PinnedEngineVersion pin) =>
    'With the in-process engine, rclone ${shortRcloneVersion(pin.version)} '
    'cannot open a sign-in page inside Airclone; rclone '
    '${shortRcloneVersion(olderEngineVersion.version)} or newer can.';

/// When a download fails in Auto mode, ask before using the in-process copy
/// of the same version instead.
Future<bool> confirmInProcessFallback(
  BuildContext context,
  PinnedEngineVersion pin,
  String why,
) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dctx) => EscapeCancels(
        child: AlertDialog(
          title: Text('Use the in-process rclone ${pin.version}?'),
          scrollable: true,
          content: Text(
            'The rclone ${pin.version} program could not be downloaded.\n\n'
            '$why\n\n'
            'Auto mode can use the in-process rclone ${pin.version} that is '
            'already included in Airclone instead. You can try the program '
            'download again in Settings > Engine when you have internet.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dctx, false),
              child: const Text('Keep current version'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dctx, true),
              child: const Text('Use in-process'),
            ),
          ],
        ),
      ),
    ) ??
    false;

Future<bool> confirmOlderEngine(
  BuildContext context,
  PinnedEngineVersion pin,
  List<String> unavailable, {
  required bool downloads,
  bool autoFallback = false,
  bool downloadedAlready = false,
  bool fromStore = false,
  bool included = false,
  bool inProcess = false,
  int twoWayTasks = 0,
}) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dctx) => EscapeCancels(
        child: AlertDialog(
          title: Text('Use rclone ${pin.version}?'),
          scrollable: true,
          content: Text(
            'Released ${pin.released}. This older version has known security '
            'holes that were fixed in ${currentEngineVersion.version}.\n\n'
            'While it runs, these are off:\n'
            '• Two-way sync. ${switch (twoWayTasks) {
              0 => 'You have no saved two-way sync tasks.',
              1 => 'Your saved two-way sync task does not run until you are back on ${currentEngineVersion.version}.',
              _ => 'Your $twoWayTasks saved two-way sync tasks do not run until you are back on ${currentEngineVersion.version}.',
            }}\n'
            '• Extracting archives.\n'
            '• Anything done to a link on this computer, or to a folder that '
            'holds one.\n'
            '${inProcess && RcloneEngine.compareRcloneVersions(pin.version, kBrowserSignInInProcessMin) < 0 ? '• Browser sign-in. ${olderEngineBrowserSignInLimit(pin)}\n' : ''}'
            '\n'
            'Do not use it on folders that other people can write to: a link '
            'put there at the right moment gets past this.\n\n'
            'Some newer clouds may not open. '
            '${unavailable.isEmpty ? '' : 'These configured clouds will not open: ${unavailable.join(', ')}. '}'
            'You can go back to ${currentEngineVersion.version} at any time.'
            '${downloads ? ' Airclone will download the rclone ${pin.version} program from rclone.org ($kOlderProgramDownloadSize) and check it against its own pinned SHA256 value before changing anything.${autoFallback ? ' If it cannot be downloaded, Auto mode can use the in-process copy of rclone ${pin.version} included in Airclone.' : ''}' : ''}'
            '${downloadedAlready ? ' The rclone ${pin.version} program is already downloaded.' : ''}'
            '${fromStore ? ' If it is not here yet, Airclone first downloads it from Google Play, $kEngineDownloadSize.' : ''}'
            '${included ? ' It is included in Airclone.' : ''}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dctx, true),
              child: const Text('Use older version'),
            ),
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(dctx, false),
              child: const Text('Keep current version'),
            ),
          ],
        ),
      ),
    ) ??
    false;

/// The stable engine that would run without the beta, for comparing the two.
@visibleForTesting
final installedStableProvider = FutureProvider.autoDispose<String?>((
  ref,
) async {
  final path = await RcloneEngine.findStable(
    overridePath: ref.watch(
      settingsControllerProvider.select((s) => s.rclonePathOverride),
    ),
  );
  return path == null ? null : RcloneEngine.binaryVersion(path);
});

/// The newest stable one there is.
@visibleForTesting
final newestStableProvider = FutureProvider.autoDispose<String>(
  (_) => RcloneEngine.latestAvailableVersion().timeout(
    const Duration(seconds: 30),
  ),
);

/// Settings, Engine: stable or a beta. Shown only where Airclone may bring an
/// engine of its own ([betaEngineAllowedProvider]).
class BetaEngineSection extends ConsumerStatefulWidget {
  const BetaEngineSection({super.key});

  @override
  ConsumerState<BetaEngineSection> createState() => _BetaEngineSectionState();
}

class _BetaEngineSectionState extends ConsumerState<BetaEngineSection> {
  final _typed = TextEditingController();

  /// Beta was picked, but which one was not said yet.
  bool _open = false;

  /// Counts what was asked for and is over, for the field of the versions.
  int _picks = 0;

  /// What is going on; null when nothing is.
  String? _busy;

  /// It waits for the user, who has a question on the screen.
  bool _asking = false;
  String? _error;
  String? _done;
  BetaDownloadControl? _downloadControl;

  DiagnosticsLog get _log => ref.read(diagnosticsProvider.notifier);

  /// The newest ones that rclone's servers have, after looking.
  String? _newest;
  String? _newestStable;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _say({String? busy, String? error, String? done}) {
    if (!mounted) return;
    setState(() {
      _busy = busy;
      _error = error;
      _done = done;
    });
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy != null) return;
    _say(busy: 'One moment…');
    try {
      await work();
    } on BetaEngineError catch (e) {
      _say(error: e.message);
    } catch (error, stackTrace) {
      if (mounted) {
        _log.error(
          'engine',
          'Changing the rclone engine failed',
          detail: '$error\n$stackTrace',
        );
      }
      _say(error: 'That did not work. Please try again.');
    } finally {
      if (mounted) {
        setState(() {
          _picks++;
          _downloadControl = null;
        });
      }
    }
  }

  Future<bool> _ask(Future<bool> Function() question) async {
    if (mounted) setState(() => _asking = true);
    try {
      return await question();
    } finally {
      if (mounted) setState(() => _asking = false);
    }
  }

  /// [version] null is the newest.
  Future<void> _use(String? version) => _run(() async {
    final container = ProviderScope.containerOf(context, listen: false);
    final agreed = (await container.read(betaChoiceProvider.future)).agreed;
    if (!mounted) return;
    if (!agreed && !await _ask(() => confirmBetaEngine(context))) {
      return _say();
    }
    _say(busy: 'Looking for the beta…');
    final wanted = version ?? await BetaEngines.newest();
    final used = await container
        .read(engineControllerProvider.notifier)
        .useBeta(
          wanted,
          mayRestart: () =>
              _ask(() => confirmEngineRestart(context, container)),
          onStatus: (m) => _say(busy: m),
        );
    if (!used) {
      return _say(done: 'Nothing was changed.');
    }
    final now = await container.read(betaChoiceProvider.future);
    if (now.version == null) return _say();
    _typed.clear();
    _say(done: 'Now using ${engineLabel(wanted)}.');
  });

  Future<void> _useTyped() async {
    final version = betaVersionName(_typed.text);
    if (version == null) return _say(error: kBetaVersionHint);
    await _use(version);
  }

  Future<void> _usePinned(PinnedEngineVersion pin) => _run(() async {
    final container = ProviderScope.containerOf(context, listen: false);
    await container.read(settingsControllerProvider.notifier).ensureLoaded();
    final source = BetaEngines.platformSource();
    final delivery = source?.delivery;
    final unavailable = await container
        .read(engineControllerProvider.notifier)
        .unsupportedRemotesFor(pin);
    final setting = container.read(settingsControllerProvider).engineMode;
    final libraryHere = container.read(inProcessLibraryAvailableProvider);
    // Auto treats a missing older program as downloadable in program mode,
    // even while the in-process engine of the same version is running.
    final inProcess =
        !subprocessAllowedHere ||
        (setting == EngineMode.inProcess && libraryHere);
    final engines = await BetaEngines.here();
    final programHere =
        !inProcess &&
        engines != null &&
        await engines.installedProgram(pin) != null;
    final sourceHasProgram =
        !inProcess && source != null && await source.includesProgram(pin);
    final canDownload =
        !inProcess &&
        !sourceHasProgram &&
        (engines != null
            ? await engines.missingProgramIsDownloadable(pin)
            : HostPlatform.isDesktop && !RcloneEngine.isStoreManaged());
    final downloads = canDownload && !programHere;
    if (!mounted ||
        !await _ask(
          () => confirmOlderEngine(
            context,
            pin,
            unavailable,
            downloads: downloads,
            autoFallback: downloads && setting == EngineMode.auto,
            downloadedAlready: programHere && !sourceHasProgram,
            included: !downloads && delivery == EngineDelivery.insideApp,
            fromStore: delivery == EngineDelivery.store,
            inProcess: inProcess,
            twoWayTasks: container
                .read(tasksProvider)
                .where((t) => optionsToRun(t).mode == TransferMode.bisync)
                .length,
          ),
        )) {
      return _say(done: 'Nothing was changed.');
    }
    final control = downloads ? BetaDownloadControl() : null;
    if (control != null && mounted) {
      setState(() => _downloadControl = control);
    }
    try {
      final controller = container.read(engineControllerProvider.notifier);
      Future<bool> mayRestart() =>
          _ask(() => confirmEngineRestart(context, container));
      bool used;
      try {
        used = await controller.usePinnedStable(
          pin,
          mayRestart: mayRestart,
          onStatus: (message) => _say(busy: message),
          downloadControl: control,
        );
      } on BetaEngineError catch (e) {
        if (e.cancelled) {
          _say(done: e.message);
          return;
        }
        if (e.canUseInProcess) {
          final take = await _ask(
            () => confirmInProcessFallback(context, pin, e.message),
          );
          if (!take) {
            _say(done: 'Nothing was changed.');
            return;
          }
          _say(busy: 'Taking effect…');
          used = await controller.usePinnedLibrary(
            pin,
            mayRestart: mayRestart,
            why: e.message,
          );
        } else {
          rethrow;
        }
      }
      if (!used) return _say(done: 'Nothing was changed.');
      if (mounted) setState(() => _open = false);
      final note = container.read(engineRestartNoteProvider);
      _say(
        done: note != null
            ? 'rclone ${pin.version} will be used after Airclone restarts.'
            : 'Now using rclone ${pin.version}.',
      );
    } finally {
      if (mounted) setState(() => _downloadControl = null);
    }
  });

  Future<void> _back() => _run(() async {
    final container = ProviderScope.containerOf(context, listen: false);
    final inProcess =
        container.read(engineControllerProvider).mode == EngineMode.inProcess;
    if (!inProcess &&
        !await _ask(() => confirmEngineRestart(context, container))) {
      return _say();
    }
    _say(busy: 'Going back to stable…');
    await container.read(engineControllerProvider.notifier).useStable();
    if (mounted) _open = false;
    final note = container.read(engineRestartNoteProvider);
    _say(
      done: note != null
          ? 'rclone ${currentEngineVersion.version} will be used after '
                'Airclone restarts.'
          : 'Back on the stable engine.',
    );
  });

  Future<void> _look() => _run(() async {
    final container = ProviderScope.containerOf(context, listen: false);
    _say(busy: 'Looking for newer versions…');
    final newest = await BetaEngines.newest();
    String? stable;
    try {
      stable = await container.refresh(newestStableProvider.future);
    } catch (_) {
      // Then only the installed one is compared.
    }
    if (!mounted) return;
    setState(() {
      _newest = newest;
      _newestStable = stable;
    });
    _say();
  });

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final choice =
        ref.watch(betaChoiceProvider).valueOrNull ?? const BetaChoice();
    final using = choice.version;
    final series = choice.series;
    final seriesOffered =
        series != null && pinnedEngineForSeries(series) != null;
    final deferredPin = using == null && seriesOffered
        ? pinnedEngineForSeries(series)
        : null;
    final betas = ref.watch(betaEngineAllowedProvider);
    final settings = ref.watch(settingsControllerProvider);
    final engine = ref.watch(engineControllerProvider);
    final libraryAvailable = ref.watch(inProcessLibraryAvailableProvider);
    final inProcess =
        engine.mode == EngineMode.inProcess ||
        (settings.engineMode == EngineMode.inProcess && libraryAvailable);
    final faint = TextStyle(color: c.textFaint, fontSize: 11);
    final small = TextStyle(color: c.textMuted, fontSize: 12);
    Widget gap() => const SizedBox(height: Space.x2);

    bool newer(String? a, String b) =>
        a != null && RcloneEngine.compareRcloneVersions(a, b) > 0;
    final idle = _busy == null;
    final installed = using == null
        ? null
        : ref.watch(installedStableProvider).valueOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        gap(),
        DropdownButtonFormField<String>(
          // A new field for a new choice, or it keeps showing the one the
          // user picked and then declined.
          key: ValueKey((using, series, _open, _picks)),
          initialValue: using != null || _open
              ? 'beta'
              : seriesOffered
              ? series
              : currentEngineVersion.series,
          // Narrow windows and large text.
          isExpanded: true,
          itemHeight: null,
          decoration: const InputDecoration(labelText: 'rclone engine version'),
          items: [
            DropdownMenuItem(
              value: currentEngineVersion.series,
              child: Text('${currentEngineVersion.version} (recommended)'),
            ),
            for (final pin in pinnedEngineVersions.skip(1))
              DropdownMenuItem(
                value: pin.series,
                child: Text('${pin.version} (older)'),
              ),
            if (betas && !inProcess)
              const DropdownMenuItem(value: 'beta', child: Text('Beta')),
          ],
          onChanged: !idle
              ? null
              : (wanted) {
                  if (wanted == 'beta') {
                    setState(() => _open = true);
                  } else if (wanted == currentEngineVersion.series) {
                    if (using == null && series == null) {
                      setState(() => _open = false);
                    } else {
                      _back();
                    }
                  } else if (wanted != null) {
                    final pin = pinnedEngineForSeries(wanted);
                    if (pin != null) _usePinned(pin);
                  }
                },
        ),
        if (choice.left != null) ...[
          gap(),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, size: 14, color: c.warning),
              const SizedBox(width: Space.x2),
              Expanded(
                child: Text(
                  betaGivenUpMessage(choice),
                  style: TextStyle(color: c.warning, fontSize: 12),
                ),
              ),
            ],
          ),
          if (deferredPin != null) ...[
            const SizedBox(height: Space.x2),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: idle ? () => _usePinned(deferredPin) : null,
                icon: const Icon(Icons.download_outlined, size: 16),
                label: Text(
                  'Download the rclone ${deferredPin.version} program',
                ),
              ),
            ),
          ],
        ],
        if (using != null || _open) ...[
          gap(),
          Text(
            'For trying a fix before it is released. The stable engine stays '
            'installed.',
            style: faint,
          ),
          if (using != null) ...[
            if (newer(installed, using)) ...[
              gap(),
              Text(
                '${engineLabel(RcloneVersion.parse(installed!)!.release)} '
                '(stable) is newer than this beta, and is installed. Go back '
                'to stable to use it.',
                style: TextStyle(color: c.warning, fontSize: 12),
              ),
            ] else if (newer(_newestStable, using)) ...[
              gap(),
              Text(
                '${engineLabel(RcloneVersion.parse(_newestStable!)!.release)} '
                '(stable) is out, and newer than this beta. Go back to stable, '
                'then check for updates.',
                style: TextStyle(color: c.warning, fontSize: 12),
              ),
            ],
            if (settings.rclonePathOverride.isNotEmpty) ...[
              gap(),
              Text(
                'The rclone engine path above is not used with a beta.',
                style: faint,
              ),
            ],
          ],
          gap(),
          Wrap(
            spacing: Space.x2,
            runSpacing: Space.x2,
            children: [
              if (using == null)
                FilledButton(
                  onPressed: idle ? () => _use(null) : null,
                  child: const Text('Use the newest beta'),
                )
              else ...[
                OutlinedButton(
                  onPressed: idle ? _back : null,
                  child: const Text('Back to stable'),
                ),
                if (newer(_newest, using))
                  FilledButton(
                    onPressed: idle ? () => _use(_newest) : null,
                    child: Text(
                      'Update to beta ${RcloneVersion.parse(_newest!)!.beta}',
                    ),
                  )
                else
                  TextButton(
                    onPressed: idle ? _look : null,
                    child: const Text('Check for a newer beta'),
                  ),
              ],
            ],
          ),
          if (using != null && _newest != null && !newer(_newest, using)) ...[
            gap(),
            Text('There is no newer beta.', style: small),
          ],
          gap(),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _typed,
                  enabled: idle,
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: 'Or a certain version',
                    hintText: '1.77.0-beta.10947.8c7410122',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(Radii.md),
                    ),
                  ),
                  onSubmitted: (_) => _useTyped(),
                ),
              ),
              const SizedBox(width: Space.x2),
              OutlinedButton(
                onPressed: idle ? _useTyped : null,
                child: const Text('Use'),
              ),
            ],
          ),
        ],
        if (_busy != null && !_asking) ...[
          gap(),
          Row(
            children: [
              const SizedBox(
                height: 14,
                width: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: Space.x2),
              Expanded(child: Text(_busy!, style: small)),
              if (_downloadControl case final control?
                  when !control.isCancelled)
                TextButton(
                  onPressed: () {
                    control.cancel();
                    _say(busy: 'Cancelling…');
                  },
                  child: const Text('Cancel'),
                ),
            ],
          ),
        ] else if (_error != null) ...[
          gap(),
          Text(_error!, style: TextStyle(color: c.error, fontSize: 12)),
        ] else if (_done != null) ...[
          gap(),
          Text(_done!, style: small),
        ],
      ],
    );
  }
}
