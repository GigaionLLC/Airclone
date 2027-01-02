/// What answers a program outside Airclone. There is one, in the app that has the
/// engine.
library;

import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart' show Listenable, visibleForTesting;

import '../rclone/models/job.dart';
import '../state/console/console_command.dart';
import '../state/console/console_redaction.dart';
import '../state/diagnostics.dart';
import '../state/entry_details.dart';
import '../state/paste_flow.dart' show Reader;
import '../state/places.dart';
import 'activity_log.dart';
import 'approval.dart';
import 'change_actions.dart';
import 'commands.dart';
import 'console_action.dart';
import 'delete_action.dart';
import 'errors.dart';
import 'gate.dart';
import 'kept_listings.dart';
import 'look_actions.dart';
import 'place_path.dart';
import 'read_action.dart';
import 'settings.dart';
import 'task_actions.dart';
import 'window_actions.dart';

class AssistantCore {
  AssistantCore({
    required this.settings,
    required this.log,
    required this.engine,
    required this.places,
    required this.followsLinks,
    required this.window,
    required this.approvals,
    required this.read,
    ConsoleJobs? consoleJobs,
    ConsoleRuns? consoleRuns,
    this.engineIsUp = _yes,
    this.engineKind,
    this.engineWarning,
    this.callTime = const Duration(seconds: 120),
    DateTime Function()? now,
  }) : consoleJobs = consoleJobs ?? const NoConsoleJobs(),
       consoleRuns = consoleRuns ?? ConsoleRuns(),
       _now = now ?? DateTime.now,
       lastUsed = (now ?? DateTime.now)();

  static bool _yes() => true;

  final AssistantSettingsFile settings;
  final ActivityLog log;
  final Future<RcloneClient> Function() engine;
  final Future<PlaceCatalog> Function(RcloneClient client) places;
  final bool Function() followsLinks;
  final AppWindow window;
  final Approvals approvals;

  /// What the app itself changes files with.
  final Reader read;

  /// The transfers-list row of a console command, and all running ones.
  final ConsoleJobs consoleJobs;
  final ConsoleRuns consoleRuns;

  Future<void> stopConsoleRuns() => consoleRuns.stopAll();

  /// Whether [engine] answers at once.
  final bool Function() engineIsUp;

  /// The kind of engine really running, for the status answer.
  final String? Function()? engineKind;

  /// One line for a CLI about a chosen engine that could not be used.
  final Future<String?> Function()? engineWarning;

  /// The most that a call may take. Counting has a time of its own.
  final Duration callTime;
  final DateTime Function() _now;

  /// The transfers that assistants have started, by the number of the job.
  final startedByAssistants = <int>{};

  /// Those of them that only plan, because the place is set to dry run only.
  final dryRunJobs = <int>{};

  late final _budget = ReadBudget(_now);
  late final _kept = KeptListings(_now);
  late final _changes = ChangeActions(
    read: read,
    window: window,
    started: _started,
    ended: _jobEnded,
  );
  void _started(Caller caller, int job) {
    if (!caller.cli) startedByAssistants.add(job);
  }

  void _dryStarted(int job) => dryRunJobs.add(job);

  static const _tryOutTime = Duration(minutes: 5);
  @visibleForTesting
  late final actions = <String, Action>{
    ...lookActions,
    'list': (call, _, _) => list(call, _kept),
    'search': (call, stop, _) => search(call, stop, _kept),
    'read_file': (call, stop, _) => readFile(call, stop, _budget),
    'open_in_airclone': (call, _, _) => openInAirclone(call, window),
    'transfers': (call, _, _) =>
        transfers(call, window, startedByAssistants, dryRunJobs),
    'new_folder': changing((call, _) => _changes.newFolder(call)),
    'rename': changing((call, _) => _changes.rename(call)),
    'copy': changing((call, _) => _changes.send(call)),
    'move': changing((call, _) => _changes.send(call)),
    'delete': changing((call, stop) => delete(call, stop, read, window)),
    'console': (call, stop, _) =>
        runConsole(call, stop, consoleJobs, consoleRuns),
    'tasks': (call, stop, progress) => call.args['action'] == 'list'
        ? listTasks(call, read)
        // To compare two folders can take minutes, the second time too.
        : changing(
            again: _tryOutTime,
            (call, stop) => runTask(
              call,
              stop,
              read,
              started: _started,
              ended: _jobEnded,
              dryStarted: _dryStarted,
            ),
          )(call, stop, progress),
  };

  late final _gate = AssistantGate(
    settings: settings,
    engine: engine,
    places: places,
    followsLinks: followsLinks,
    actions: {...actions.keys},
    appFolders: () => [settings.file.parent.path, log.file.parent.path],
    now: _now,
  );

  /// When somebody last asked for something, and how much is being done now.
  DateTime lastUsed;
  var running = 0;

  /// Those that change nothing, so they have a list of their own.
  static final _looks = {
    ...lookActions.keys,
    'list',
    'search',
    'read_file',
    'open_in_airclone',
    'transfers',
    'tasks',
  };

  static const _long = {'search', 'folder_size'};
  static const mostLong = 2;
  var _longRunning = 0;

  Future<T> _using<T>(Future<T> Function() work) async {
    running++;
    try {
      return await work();
    } finally {
      running--;
      lastUsed = _now();
    }
  }

  /// Does [command], or throws an [AssistantError] and nothing else.
  Future<Answer> call(
    Caller caller,
    String command,
    Args args, {
    CallStop? stop,
    Progress? progress,
    OutputSink? output,
  }) => _using(() async {
    final ending = stop ?? CallStop();
    if (output != null) ending.output = output;
    final trace = CallTrace();
    final consolePreview = command == 'console' ? _consolePreview(args) : '';
    // A name that is none of ours can be anything.
    final known = isCommand(command) ? command : 'unknown';
    return _logged(
      caller,
      known,
      trace,
      path: consolePreview.isNotEmpty ? consolePreview : _pathOf(args),
      toPath: _toPathOf(args),
      others: _othersOf(args),
      note: args['jobId'] is int
          ? _job(args['jobId'] as int)
          : _text(args['query']),
      looking:
          args['dryRun'] == true ||
          _looks.contains(command) &&
              !const {'stop', 'run'}.contains(args['action']),
      () => _inTime(
        command == 'console'
            ? null
            : command == 'folder_size' || args['action'] == 'run'
            ? const Duration(minutes: 6)
            : callTime,
        ending,
        () async {
          final long = _long.contains(command);
          if (long && _longRunning >= mostLong) {
            throw const AssistantError(AssistantCode.busy);
          }
          if (long) _longRunning++;
          try {
            final allowed = await _gate.check(caller, command, args, trace);
            if (ending.stopped) throw AssistantError(ending.why!);
            return await actions[command]!(
              allowed,
              ending,
              progress ?? (_, _, _) {},
            );
          } finally {
            if (long) _longRunning--;
          }
        },
      ),
    );
  });

  /// Does what [look] finds, once the user has allowed it where that is needed.
  Action changing(
    Future<Found> Function(AllowedCall call, CallStop stop) look, {
    Duration again = const Duration(seconds: 60),
  }) => (call, stop, _) async {
    var found = await look(call, stop);
    if (found.question case final shown?) {
      await approvals.ask(shown, stop);
      call.trace.allowed = true;
      // It may have taken minutes. Everything is checked anew, the switches
      // and what is allowed too, and has to be as it was shown.
      const changed = AssistantError(AssistantCode.approvalStale);
      found = await () async {
        return look(await call.again(), stop);
      }().timeout(again, onTimeout: () => throw changed);
      if (!(found.question?.sameAs(shown) ?? false)) throw changed;
    }
    if (stop.stopped) throw AssistantError(stop.why!);
    stop.acting.value = true;
    return found.act();
  };

  static String _text(Object? value) => value is String
      ? value.length > 4096
            ? '${value.substring(0, 4096)}…'
            : value
      : '';

  static List<Object?> _paths(Args args) => switch (args['paths']) {
    final List all => all,
    _ => const [],
  };

  /// So many that nobody can fill the list with what is no path.
  static List<String> _othersOf(Args args) {
    final some = <String>[];
    var left = 64 * 1024;
    for (final path in _paths(args).skip(1)) {
      final text = _text(path);
      if ((left -= text.length) < 0) {
        some.add('…');
        break;
      }
      some.add(text);
    }
    return some;
  }

  static String _pathOf(Args args) => _text(
    args['path'] ??
        _paths(args).firstOrNull ??
        args['srcPath'] ??
        [
          for (final part in [args['parent'], args['name']])
            if (part is String && part.isNotEmpty) part,
        ].join('/'),
  );
  static String _toPathOf(Args args) =>
      _text(args['dstPath'] ?? args['newName']);

  static String _consolePreview(Args args) {
    final words = args['words'];
    if (words is! List) return '';
    final list = <String>[];
    for (final word in words) {
      if (word is! String || list.length >= 100) return '';
      list.add(word);
    }
    return list.isEmpty ? '' : redactedPreview(ConsoleCommand(list));
  }

  /// As it is counted for those outside.
  static String _job(int number) => 'job $number';

  /// That it was started is in the list already.
  void _jobEnded(AllowedCall call, Job job) {
    final dry = dryRunJobs.contains(job.id);
    if (job.status == JobStatus.success) return;
    unawaited(
      log.add(
        ActivityEntry(
          time: _now(),
          client: call.caller.name,
          action: call.command,
          place: call.trace.place,
          path: call.trace.path ?? _pathOf(call.args),
          toPlace: call.trace.toPlace,
          toPath: call.trace.toPath ?? _toPathOf(call.args),
          note: _job(job.id + 1),
          allowed: call.trace.allowed,
          outcome: job.status == JobStatus.canceled
              ? Outcome.cancelled
              : Outcome.failed,
          error: job.status == JobStatus.canceled
              ? AssistantCode.cancelled.wire
              : AssistantCode.engine.wire,
          dryRun: dry,
        ),
      ),
    );
  }

  /// Answers when [work] is done or [stop] ends it, whichever is first.
  Future<Answer> _inTime(
    Duration? most,
    CallStop stop,
    Future<Answer> Function() work,
  ) async {
    Timer? late;
    void count() {
      late?.cancel();
      late = most == null || stop.asking.value || stop.acting.value
          ? null
          : Timer(most, () => stop.stop(AssistantCode.limit));
    }

    count();
    final waits = Listenable.merge([stop.asking, stop.acting])
      ..addListener(count);
    try {
      final done = work();
      return await Future.any([
        done,
        stop.whenStopped.then(
          (_) => stop.acting.value ? done : throw AssistantError(stop.why!),
        ),
      ]);
    } finally {
      waits.removeListener(count);
      late?.cancel();
    }
  }

  /// Writes down what [work] came to, and lets no other error out.
  Future<Answer> _logged(
    Caller caller,
    String action,
    CallTrace trace,
    Future<Answer> Function() work, {
    String path = '',
    String toPath = '',
    List<String> others = const [],
    String note = '',
    bool looking = false,
  }) async {
    final time = Stopwatch()..start();
    Answer? answer;
    AssistantError? error;
    try {
      answer = await work();
      return answer;
    } on AssistantError catch (e) {
      error = e;
      rethrow;
    } catch (e) {
      error = AssistantError(_codeOf(e));
      // Only here, where sign-ins are taken out of it.
      logDiagnostic(DiagLevel.error, 'assistant', '$action failed', detail: e);
      throw error;
    } finally {
      final dry = answer?.dryRun == true || trace.dryRun;
      final outcome = switch (error?.code) {
        null => answer?.partly ?? false ? Outcome.failed : Outcome.done,
        AssistantCode.cancelled => Outcome.cancelled,
        AssistantCode.engine ||
        AssistantCode.engineDown ||
        AssistantCode.configLocked ||
        AssistantCode.notFound => Outcome.failed,
        _ => Outcome.refused,
      };
      await log.add(
        ActivityEntry(
          time: _now(),
          client: caller.name,
          action: action,
          place: trace.place,
          path: trace.path ?? path,
          toPlace: trace.toPlace,
          toPath: trace.toPath ?? toPath,
          others: others,
          note: answer?.note ?? note,
          allowed: trace.allowed,
          outcome: outcome,
          error: error?.code.inList,
          looking: (looking || dry) && outcome != Outcome.refused,
          dryRun: dry,
          count: answer?.count,
          ms: time.elapsedMilliseconds,
        ),
      );
    }
  }

  static AssistantCode _codeOf(Object error) {
    if (error is! RcloneException) return AssistantCode.engine;
    const missing = [
      'directory not found',
      'object not found',
      'is a file not a directory',
    ];
    return missing.any(error.message.contains)
        ? AssistantCode.notFound
        : AssistantCode.engine;
  }

  /// What the switches and places are, and changes to them. For a command in a
  /// terminal only.
  ///
  /// This is not counted like a call: somebody has to be able to turn an
  /// assistant off that uses up all of them.
  Future<Answer> changeSettings(Caller caller, String action, Args args) =>
      _using(() async {
        if (action == 'status') {
          if (args.isNotEmpty) {
            throw const AssistantError(AssistantCode.badRequest);
          }
          return Answer(await _status(await settings.load()));
        }
        final trace = CallTrace();
        final names = args['permissions'];
        return _logged(
          caller,
          _settingNames.contains(action) ? action : 'unknown',
          trace,
          path: _text(args['path']),
          note: names is List
              ? _text(names.take(20).whereType<String>().join(', '))
              : '',
          () async => Answer(await _status(await _change(action, args, trace))),
        );
      });

  static const _settingNames = {
    'mcp.allow',
    'mcp.deny',
    'mcp.off',
    'cli.on',
    'cli.off',
  };

  Future<AssistantSettings> _change(
    String action,
    Args args,
    CallTrace trace,
  ) async {
    const wrong = AssistantError(AssistantCode.badRequest);
    final place = args['place'];
    final path = args['path'];
    final names = args['permissions'];
    final takes = switch (action) {
      'mcp.allow' => const {'place', 'path', 'permissions'},
      'mcp.deny' => const {'place', 'permissions'},
      _ => const <String>{},
    };
    if (!args.keys.every(takes.contains)) throw wrong;
    final permissions = <Permission>{};
    if (names != null) {
      if (names is! List) throw wrong;
      for (final name in names) {
        permissions.add(Permission.values.asNameMap()[name] ?? (throw wrong));
      }
    }
    switch (action) {
      case 'cli.on' || 'cli.off':
        final next = await settings.change(
          (now) async => now.copyWith(cliEnabled: action == 'cli.on'),
        );
        if (action == 'cli.off') await consoleRuns.stopAll();
        return next;
      case 'mcp.off':
        return settings.change((now) async => now.copyWith(enabled: false));
      case 'mcp.allow'
          when place is String &&
              (path == null || path is String) &&
              permissions.isNotEmpty:
        return _allow(
          place,
          topPath(path as String? ?? ''),
          permissions,
          trace,
        );
      case 'mcp.deny' when place is String:
        return _deny(place, permissions, trace);
    }
    throw wrong;
  }

  Future<AssistantSettings> _allow(
    String asked,
    String path,
    Set<Permission> more,
    CallTrace trace,
  ) => settings.change((before) async {
    final client = await engine();
    final catalog = await places(client);
    final named = [
      for (final p in catalog.all)
        if (p.id == asked || p.label == asked) p,
    ];
    if (named.isEmpty) throw const AssistantError(AssistantCode.notFound);
    if (named.length > 1) {
      throw const AssistantError(AssistantCode.placeUnclear);
    }
    var place = named.single;
    if (path.isNotEmpty) {
      // It has to be there, and to be in the place that was named.
      final at = await resolveInPlace(
        client,
        catalog,
        place,
        path,
        followsLinks: followsLinks(),
      );
      final found = await detailsOf(client, at.fs, at.path);
      if (found == null || !found.entry.isDir) {
        throw const AssistantError(AssistantCode.notFound);
      }
      place = SavedPlace(
        remote: place.remote,
        root: at.path,
        // As it is written in a terminal, so that the same words take it back.
        label: '${place.label}:${at.path}',
      );
    }
    trace.place = place.label;
    final binding = await catalog.binding(place);
    if (binding == null) throw const AssistantError(AssistantCode.notFound);

    final now = before.asCustom;
    final old = now.places.where((g) => g.id == place.id).firstOrNull;
    final grant = PlaceGrant.of(
      place,
      binding: binding,
      // What was allowed for a place that leads elsewhere by now is over.
      allow: {if (old?.binding == binding) ...old!.allow, ...more},
      shared: old?.shared ?? false,
      dryRunOnly: old?.binding == binding ? old!.dryRunOnly : false,
    );
    return now.copyWith(
      enabled: true,
      places: [
        for (final g in now.places)
          if (g.id != grant.id) g,
        grant,
      ],
    );
  });

  Future<AssistantSettings> _deny(
    String asked,
    Set<Permission> less,
    CallTrace trace,
  ) => settings.change((before) async {
    final now = before.asCustom;
    final named = [
      for (final g in now.places)
        if (g.id == asked || g.label == asked) g,
    ];
    if (named.isEmpty) throw const AssistantError(AssistantCode.notFound);
    if (named.length > 1) {
      throw const AssistantError(AssistantCode.placeUnclear);
    }
    trace.place = named.single.label;
    final left = less.isEmpty
        ? const <Permission>{}
        : named.single.allow.difference(less);
    return now.copyWith(
      places: [
        for (final g in now.places)
          if (g.id != named.single.id)
            g
          else if (left.isNotEmpty)
            g.allowing(left),
      ],
    );
  });

  Future<Map<String, Object?>> _status(AssistantSettings now) async {
    PlaceCatalog? catalog;
    String? version;
    if (engineIsUp()) {
      try {
        final client = await engine();
        version = await RcApi(client).core.version();
        if (now.places.isNotEmpty) catalog = await places(client);
      } catch (_) {
        // Then it is not known which of them are paused.
      }
    }
    return {
      'engine': ?version,
      'engineKind': ?engineKind?.call(),
      'enabled': now.enabled,
      'cliEnabled': now.cliEnabled,
      'consoleEnabled': now.consoleEnabled,
      'damaged': now.damaged,
      'set': now.set.name,
      'places': [
        for (final g in now.places)
          {
            'id': g.id,
            'name': g.label,
            'permissions': [
              for (final p in Permission.values)
                if (now.allowed(g).contains(p)) p.name,
            ],
            'shared': g.shared,
            'dryRunOnly': g.dryRunOnly,
            'paused': catalog == null ? null : await g.placeIn(catalog) == null,
          },
      ],
    };
  }
}
