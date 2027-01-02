import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone_ipc/airclone_ipc.dart';

import '../bridge/bridge_client.dart';
import '../bridge/host_spawn.dart';
import '../exit_codes.dart';
import '../json_safe.dart';
import '../mcp/mcp_runner.dart';
import '../wire_error.dart';
import 'parse.dart';
import 'terminal.dart';
import 'text_format.dart';

const String aircloneWireVersion = '1.5.0';

class CliEnvironment {
  final BridgeEndpoint? endpoint;
  final HostLauncher? launcher;
  final CliTerminal? terminal;
  final Map<String, String>? bridgeEnvironment;
  final String? operatingSystem;
  final Duration retryWindow;
  final Duration retryDelay;
  final Duration askingProgressInterval;

  /// Name for help examples; null keeps the name this executable was started
  /// by (`airclone-cli` unless run as `airclone`).
  final String? programName;

  /// Delays after which `copy`, `move` and `task run` ask `transfers` while
  /// waiting: 1 s, 1 s, 2 s, then every 5 s.
  final List<Duration> waitPollDelays;

  /// Working folder sent with a console call; null reads the process folder.
  final String? currentDirectory;

  const CliEnvironment({
    this.endpoint,
    this.launcher,
    this.terminal,
    this.bridgeEnvironment,
    this.operatingSystem,
    this.retryWindow = const Duration(seconds: 15),
    this.retryDelay = const Duration(milliseconds: 100),
    this.askingProgressInterval = const Duration(seconds: 5),
    this.programName,
    this.waitPollDelays = const [
      Duration(seconds: 1),
      Duration(seconds: 1),
      Duration(seconds: 2),
    ],
    this.currentDirectory,
  });
}

Future<int> runAircloneCli(
  List<String> args, {
  CliEnvironment? environment,
}) async {
  final env = environment ?? const CliEnvironment();
  final terminal = env.terminal ?? StdCliTerminal();
  final consoleInvocation = args.isNotEmpty && args.first == 'console';
  final wantsJson = !consoleInvocation && args.contains('--json');
  final programName = env.programName ?? _startedProgramName();
  CliAction? action;
  try {
    action = parseCliArguments(
      args,
      programName: programName,
      workingDirectory: consoleInvocation
          ? (env.currentDirectory ?? Directory.current.path)
          : null,
    );
    final current = action;
    if (current is HelpAction) {
      final text = current.text.endsWith('\n')
          ? current.text
          : '${current.text}\n';
      terminal.writeOut(text);
      await terminal.flush();
      return CliExit.ok;
    }
    if (current is McpAction) {
      return await runMcpCommand(
        only: current.only,
        environment: env,
        terminal: terminal,
      );
    }
    if (current is CallAction) {
      return await _runCall(current, env, terminal, programName);
    }
    if (current is SettingsAction) {
      return await _runSettings(current, env, terminal);
    }
    return CliExit.failed;
  } on WireError catch (error) {
    var effective = error;
    if (error.code == 'not_found' &&
        action is CallAction &&
        action.context.ambiguousColon) {
      effective = WireError(
        error.code,
        '${error.message} If the place name contains ":", use its id from $programName places.',
        approval: error.approval,
        exitCodeOverride: error.exitCodeOverride,
      );
    }
    if (wantsJson) {
      terminal.writeOut(
        '${jsonError(effective.code, effective.message, approval: effective.approval)}\n',
      );
    } else {
      terminal.writeErr('airclone: ${effective.message}\n');
    }
    await terminal.flush();
    return effective.exitCode;
  } catch (error) {
    const message = 'Airclone command failed unexpectedly.';
    if (wantsJson) {
      terminal.writeOut('${jsonError('engine', message)}\n');
    } else {
      terminal.writeErr('airclone: $message\n');
    }
    await terminal.flush();
    return CliExit.failed;
  }
}

/// The name this executable was started by. Anything that is not one of our
/// command words (the Dart VM in tests, for example) keeps `airclone-cli`.
String _startedProgramName() {
  final raw = Platform.executable;
  final base = raw.split(RegExp(r'[/\\]')).last;
  final withoutExe = base.toLowerCase().endsWith('.exe')
      ? base.substring(0, base.length - 4)
      : base;
  final lower = withoutExe.toLowerCase();
  if (lower == 'airclone' || lower == 'airclone-cli') return lower;
  return 'airclone-cli';
}

BridgeEndpoint _endpointFor(CliEnvironment env) =>
    env.endpoint ??
    BridgeEndpoint.forThisUser(
      environment: env.bridgeEnvironment,
      operatingSystem: env.operatingSystem,
    );

HostLauncher _launcherFor(CliEnvironment env) =>
    env.launcher ?? HostLauncher(operatingSystem: env.operatingSystem);

BridgeClient _bridgeFor(
  CliEnvironment env, {
  required String mode,
  String? only,
  CliTerminal? terminal,
}) {
  final launcher = _launcherFor(env);
  return BridgeClient(
    endpoint: _endpointFor(env),
    mode: mode,
    only: only,
    clientName: mode == 'mcp' ? 'airclone-mcp' : 'airclone-cli',
    clientVersion: aircloneWireVersion,
    spawnHost: launcher.start,
    retryWindow: env.retryWindow,
    retryDelay: env.retryDelay,
    onWarning: mode == 'cli' && terminal != null
        ? (warning) {
            final line = warning.replaceAll(RegExp(r'\s+'), ' ').trim();
            if (line.isEmpty) return;
            terminal.writeErr('airclone: $line\n');
            unawaited(terminal.flush());
          }
        : null,
  );
}

Future<int> _runCall(
  CallAction action,
  CliEnvironment env,
  CliTerminal terminal,
  String programName,
) async {
  final bridge = _bridgeFor(env, mode: 'cli', terminal: terminal);
  var toldAsking = false;
  try {
    if (action.renderKind == 'console') {
      return await _runConsole(action, env, terminal, bridge);
    }
    if (action.renderKind == 'ls' || action.renderKind == 'find') {
      return await _runPagedCall(action, env, terminal, bridge);
    }
    final result = await bridge.call(
      action.command,
      action.args,
      timeout: action.options.timeout,
      onAsking: () {
        if (toldAsking) return;
        toldAsking = true;
        terminal.writeErr(
          'airclone: waiting for your answer in an Airclone window...\n',
        );
        unawaited(terminal.flush());
      },
    );
    var data = normalizedCallData(action, result);
    if (_mayWait(action) &&
        !action.options.dryRun &&
        !action.options.noWait &&
        data['planned'] is! Map &&
        _isWaitingStatus(data['status']) &&
        data['jobId'] is num) {
      final waited = await _waitForJob(
        action,
        env,
        terminal,
        bridge,
        data,
        programName,
      );
      data = waited.data;
      if (waited.interrupted) return CliExit.interrupted;
    }
    final code = exitCodeForCallData(action, data);
    if (action.options.json) {
      terminal.writeOut('${jsonSuccess(data)}\n');
    } else if (action.renderKind == 'cat') {
      var text = renderCallText(action, data);
      if (terminal.stdoutHasTerminal) text = displayText(text);
      terminal.writeOut(text);
    } else {
      final text = renderCallText(action, data);
      if (text.isNotEmpty) terminal.writeOut('$text\n');
    }
    await terminal.flush();
    return code;
  } finally {
    await bridge.close();
  }
}

Future<int> _runConsole(
  CallAction action,
  CliEnvironment env,
  CliTerminal terminal,
  BridgeClient bridge,
) async {
  final interrupt = _SigintWatcher()..start();
  final outFilter = _TerminalFilter(terminal: terminal.stdoutHasTerminal);
  final errFilter = _TerminalFilter(terminal: _stderrHasTerminal(terminal));
  var interrupted = false;
  var outputClosed = false;
  BridgeCall? call;
  StreamSubscription<Object>? failureSub;
  void outputEnded() {
    if (outputClosed) return;
    outputClosed = true;
    try {
      call?.cancel('Output closed.');
    } catch (_) {}
  }

  if (terminal is StdCliTerminal) {
    failureSub = terminal.outputFailures.listen((_) => outputEnded());
  }
  try {
    final active = await bridge.startCall(
      action.command,
      action.args,
      onOutput: (stream, bytes) async {
        if (interrupted || outputClosed) return;
        try {
          if (stream == 'out') {
            terminal.writeOutBytes(outFilter.add(bytes));
          } else {
            terminal.writeErrBytes(errFilter.add(bytes));
          }
          await terminal.flush();
        } catch (_) {
          outputEnded();
        }
      },
    );
    call = active;
    if (outputClosed) active.cancel('Output closed.');
    void stop() {
      if (interrupted) return;
      interrupted = true;
      call?.cancel('Interrupted.');
    }

    unawaited(interrupt.future.then((_) => stop()));
    if (interrupt.isInterrupted) stop();
    try {
      final result = await active.result;
      if (!outputClosed) {
        try {
          final extraOut = outFilter.finish();
          final extraErr = errFilter.finish();
          if (extraOut.isNotEmpty) terminal.writeOutBytes(extraOut);
          if (extraErr.isNotEmpty) terminal.writeErrBytes(extraErr);
          await terminal.flush();
        } catch (_) {
          outputClosed = true;
        }
      }
      if (outputClosed) return CliExit.brokenPipe;
      final code = result.data['exitCode'];
      return code is int ? code : 0;
    } on WireError {
      if (!outputClosed) {
        try {
          final extraOut = outFilter.finish();
          final extraErr = errFilter.finish();
          if (extraOut.isNotEmpty) terminal.writeOutBytes(extraOut);
          if (extraErr.isNotEmpty) terminal.writeErrBytes(extraErr);
          await terminal.flush();
        } catch (_) {
          outputClosed = true;
        }
      }
      if (outputClosed) return CliExit.brokenPipe;
      if (interrupted) return CliExit.interrupted;
      rethrow;
    }
  } finally {
    await failureSub?.cancel();
    await interrupt.cancel();
    await bridge.close();
  }
}

bool _stderrHasTerminal(CliTerminal terminal) {
  if (terminal is StdCliTerminal) return terminal.stderrHasTerminal;
  try {
    final dynamic dynamicTerminal = terminal;
    final value = dynamicTerminal.stderrHasTerminal;
    if (value is bool) return value;
  } catch (_) {
    // A terminal that does not say counts as a pipe.
  }
  return false;
}

/// Terminal output: newline, tab and return pass; colours, cursor moves and
/// line erasing of rclone's progress pass; every other control sign is shown
/// as a mark.
class _TerminalFilter {
  _TerminalFilter({required this.terminal});
  final bool terminal;
  final List<int> _pendingBytes = [];
  _FilterState _state = _FilterState.normal;
  final StringBuffer _params = StringBuffer();

  static const int _maxParams = 64;

  List<int> add(List<int> chunk) {
    if (!terminal) return chunk;
    final all = <int>[..._pendingBytes, ...chunk];
    _pendingBytes.clear();
    var end = all.length;
    var i = all.length - 1;
    var continuation = 0;
    while (i >= 0 && continuation < 3 && (all[i] & 0xC0) == 0x80) {
      continuation++;
      i--;
    }
    if (i >= 0) {
      final lead = all[i];
      var need = 0;
      if ((lead & 0xE0) == 0xC0) {
        need = 2;
      } else if ((lead & 0xF0) == 0xE0) {
        need = 3;
      } else if ((lead & 0xF8) == 0xF0) {
        need = 4;
      }
      if (need > 0 && all.length - i < need) end = i;
    }
    if (end < all.length) _pendingBytes.addAll(all.sublist(end));
    final text = utf8.decode(all.sublist(0, end), allowMalformed: true);
    return utf8.encode(_feed(text));
  }

  List<int> finish() {
    if (!terminal) return const [];
    final out = StringBuffer();
    if (_pendingBytes.isNotEmpty) {
      final bytes = <int>[..._pendingBytes];
      _pendingBytes.clear();
      out.write(_feed(utf8.decode(bytes, allowMalformed: true)));
    }
    if (_state == _FilterState.esc) {
      out.write(_mark(0x1B));
    } else if (_state == _FilterState.csi) {
      out.write(_mark(0x1B));
      out.write('[');
      out.write(_params.toString());
    }
    _state = _FilterState.normal;
    _params.clear();
    return utf8.encode(out.toString());
  }

  String _feed(String text) {
    final out = StringBuffer();
    for (final rune in text.runes) {
      var again = true;
      while (again) {
        again = false;
        switch (_state) {
          case _FilterState.normal:
            if (rune == 0x1B) {
              _state = _FilterState.esc;
            } else if (rune == 0x0A || rune == 0x09 || rune == 0x0D) {
              out.writeCharCode(rune);
            } else if (rune < 0x20 || (rune >= 0x7F && rune <= 0x9F)) {
              out.write(_mark(rune));
            } else {
              out.writeCharCode(rune);
            }
          case _FilterState.esc:
            if (rune == 0x5B) {
              _state = _FilterState.csi;
              _params.clear();
            } else {
              out.write(_mark(0x1B));
              _state = _FilterState.normal;
              again = true;
            }
          case _FilterState.csi:
            if ((rune >= 0x30 && rune <= 0x39) || rune == 0x3B) {
              _params.writeCharCode(rune);
              if (_params.length > _maxParams) {
                out.write(_mark(0x1B));
                out.write('[');
                out.write(_params.toString());
                _params.clear();
                _state = _FilterState.normal;
              }
            } else if (_progressCsi(rune)) {
              out.writeCharCode(0x1B);
              out.write('[');
              out.write(_params.toString());
              out.writeCharCode(rune);
              _params.clear();
              _state = _FilterState.normal;
            } else {
              out.write(_mark(0x1B));
              out.write('[');
              out.write(_params.toString());
              _params.clear();
              _state = _FilterState.normal;
              again = true;
            }
        }
      }
    }
    return out.toString();
  }

  static bool _progressCsi(int rune) =>
      // Colours (m), erase line (K) and cursor moves up/forward/down/back/
      // next/previous/column (A-G). Cursor positioning (H, f) and clearing the
      // display (J) stay marks.
      rune == 0x6D || rune == 0x4B || (rune >= 0x41 && rune <= 0x47);

  static String _mark(int rune) =>
      '⟦U+${rune.toRadixString(16).toUpperCase().padLeft(4, '0')}⟧';
}

enum _FilterState { normal, esc, csi }

bool _mayWait(CallAction action) =>
    action.renderKind == 'copy' ||
    action.renderKind == 'move' ||
    action.renderKind == 'taskRun';

bool _isWaitingStatus(Object? status) =>
    status == 'queued' || status == 'running';

bool _isTerminalStatus(String status) => const {
  'success',
  'done',
  'failed',
  'error',
  'partial',
  'canceled',
  'cancelled',
  'stopped',
  'timeout',
}.contains(status);

class _SigintWatcher {
  final Completer<void> _done = Completer<void>();
  StreamSubscription<ProcessSignal>? _sub;

  bool get isInterrupted => _done.isCompleted;
  Future<void> get future => _done.future;

  void start() {
    try {
      _sub = ProcessSignal.sigint.watch().listen((_) {
        if (!_done.isCompleted) _done.complete();
      }, onError: (_) {});
    } catch (_) {
      // A platform without signal watching simply cannot be interrupted.
    }
  }

  Future<void> cancel() async {
    await _sub?.cancel();
    _sub = null;
  }
}

Future<void> _sleepOrInterrupt(Duration wait, _SigintWatcher interrupt) async {
  if (wait <= Duration.zero || interrupt.isInterrupted) return;
  await Future.any([Future<void>.delayed(wait), interrupt.future]);
}

Future<BridgeCallResult?> _callOrInterrupt(
  BridgeClient bridge,
  String command,
  Map<String, Object?> args,
  _SigintWatcher interrupt, {
  Duration? timeout,
  String timeoutMessage = 'Timed out.',
}) async {
  if (interrupt.isInterrupted) return null;
  final call = await bridge.startCall(command, args);
  final subject = Completer<BridgeCallResult?>();
  Timer? timer;
  call.result.then(
    (value) {
      if (!subject.isCompleted) subject.complete(value);
    },
    onError: (Object error, StackTrace stack) {
      if (!subject.isCompleted) subject.completeError(error, stack);
    },
  );
  unawaited(
    interrupt.future.then((_) {
      if (!subject.isCompleted) {
        call.cancel('Interrupted.');
        subject.complete(null);
      }
    }),
  );
  if (timeout != null) {
    void expire() {
      if (subject.isCompleted) return;
      call.cancel('Timed out.');
      subject.completeError(
        WireError(
          'cancelled',
          timeoutMessage,
          exitCodeOverride: CliExit.failed,
        ),
      );
    }

    if (timeout <= Duration.zero) {
      expire();
    } else {
      timer = Timer(timeout, expire);
    }
  }
  try {
    return await subject.future;
  } finally {
    timer?.cancel();
  }
}

bool _isHostGone(WireError error) {
  final message = error.message.toLowerCase();
  return error.code == 'host_unavailable' ||
      error.code == 'could_not_start' ||
      message.contains('no longer running') ||
      message.contains('is gone') ||
      message.contains('not reachable');
}

Future<void> _waitForPollDelay(
  Duration delay,
  _SigintWatcher interrupt,
  DateTime? deadline,
  String timeoutMessage,
) async {
  final until = DateTime.now().add(delay);
  while (true) {
    if (interrupt.isInterrupted) return;
    final now = DateTime.now();
    if (deadline != null && !now.isBefore(deadline)) {
      throw WireError(
        'cancelled',
        timeoutMessage,
        exitCodeOverride: CliExit.failed,
      );
    }
    if (!now.isBefore(until)) return;
    var wait = until.difference(now);
    if (deadline != null) {
      final left = deadline.difference(now);
      if (left <= Duration.zero) {
        throw WireError(
          'cancelled',
          timeoutMessage,
          exitCodeOverride: CliExit.failed,
        );
      }
      if (left < wait) wait = left;
    }
    await _sleepOrInterrupt(wait, interrupt);
  }
}

Future<({Map<String, Object?> data, bool interrupted})> _waitForJob(
  CallAction action,
  CliEnvironment env,
  CliTerminal terminal,
  BridgeClient bridge,
  Map<String, Object?> initial,
  String programName,
) async {
  final jobId = (initial['jobId'] as num).toInt();
  final interrupt = _SigintWatcher()..start();
  final deadline = action.options.timeoutSeconds == null
      ? null
      : DateTime.now().add(Duration(seconds: action.options.timeoutSeconds!));
  final timeoutMessage = 'Timed out waiting for job $jobId.';
  final delays = env.waitPollDelays;
  var poll = 0;
  var missing = 0;
  var failedPolls = 0;
  try {
    while (true) {
      if (interrupt.isInterrupted) {
        await _sayStillRunning(terminal, programName, jobId);
        return (data: initial, interrupted: true);
      }
      final delay = poll < delays.length
          ? delays[poll]
          : const Duration(seconds: 5);
      await _waitForPollDelay(delay, interrupt, deadline, timeoutMessage);
      if (interrupt.isInterrupted) {
        await _sayStillRunning(terminal, programName, jobId);
        return (data: initial, interrupted: true);
      }
      poll++;
      if (!bridge.isConnected) {
        throw const WireError(
          'host_unavailable',
          'Airclone was closed while this was waiting.',
          exitCodeOverride: CliExit.refused,
        );
      }
      BridgeCallResult? answer;
      try {
        final remaining = deadline?.difference(DateTime.now());
        if (remaining != null && remaining <= Duration.zero) {
          throw WireError(
            'cancelled',
            timeoutMessage,
            exitCodeOverride: CliExit.failed,
          );
        }
        answer = await _callOrInterrupt(
          bridge,
          'transfers',
          const {'action': 'list'},
          interrupt,
          timeout: remaining,
          timeoutMessage: timeoutMessage,
        );
      } on WireError catch (error) {
        if (error.message.startsWith('Timed out')) rethrow;
        if (_isHostGone(error)) {
          throw WireError(
            error.code,
            'Airclone was closed while this was waiting.',
            exitCodeOverride: error.exitCodeOverride,
          );
        }
        failedPolls++;
        if (failedPolls >= 2) rethrow;
        continue;
      }
      if (answer == null) {
        await _sayStillRunning(terminal, programName, jobId);
        return (data: initial, interrupted: true);
      }
      failedPolls = 0;
      final rows = answer.data['transfers'];
      Map<String, Object?>? found;
      if (rows is List) {
        for (final raw in rows) {
          if (raw is! Map) continue;
          final row = raw.cast<String, Object?>();
          final id = row['jobId'];
          if (id is num && id.toInt() == jobId) {
            found = row;
            break;
          }
        }
      }
      if (found == null) {
        missing++;
        if (missing >= 3) {
          throw WireError(
            'not_found',
            'Job $jobId is no longer in the list.',
            exitCodeOverride: CliExit.failed,
          );
        }
        continue;
      }
      missing = 0;
      final state = found['state'] is String ? found['state'] as String : '';
      if (!_isTerminalStatus(state)) continue;
      final out = Map<String, Object?>.from(initial)..['status'] = state;
      final error = found['error'];
      if (error is String && error.isNotEmpty) out['error'] = error;
      return (data: out, interrupted: false);
    }
  } finally {
    await interrupt.cancel();
  }
}

Future<void> _sayStillRunning(
  CliTerminal terminal,
  String programName,
  int jobId,
) async {
  terminal.writeErr(
    'airclone: job $jobId is still running. Stop it with: $programName stop $jobId\n',
  );
  await terminal.flush();
}

Future<int> _runPagedCall(
  CallAction action,
  CliEnvironment env,
  CliTerminal terminal,
  BridgeClient bridge,
) async {
  final isList = action.renderKind == 'ls';
  final key = isList ? 'entries' : 'hits';
  final maxPage = isList ? 500 : 100;
  var remaining = action.options.limit;
  final args = Map<String, Object?>.from(action.args);
  final interrupt = _SigintWatcher()..start();
  final timeoutSeconds = action.options.timeoutSeconds;
  final deadline = timeoutSeconds == null
      ? null
      : DateTime.now().add(Duration(seconds: timeoutSeconds));
  final timeoutMessage = timeoutSeconds == null
      ? 'Timed out.'
      : 'Timed out after $timeoutSeconds seconds.';
  final collected = <Object?>[];
  Map<String, Object?>? combined;
  var truncated = false;
  var interrupted = false;
  String? lastCursor;
  try {
    while (true) {
      if (interrupt.isInterrupted) {
        interrupted = true;
        break;
      }
      if (remaining != null) {
        if (remaining <= 0) break;
        args['limit'] = remaining < maxPage ? remaining : maxPage;
      } else {
        args.remove('limit');
      }
      final remainingTime = deadline?.difference(DateTime.now());
      if (remainingTime != null && remainingTime <= Duration.zero) {
        throw WireError(
          'cancelled',
          timeoutMessage,
          exitCodeOverride: CliExit.failed,
        );
      }
      final result = await _callOrInterrupt(
        bridge,
        action.command,
        args,
        interrupt,
        timeout: remainingTime,
        timeoutMessage: timeoutMessage,
      );
      if (result == null) {
        interrupted = true;
        break;
      }
      final pageData = Map<String, Object?>.from(result.data);
      final rawItems = pageData[key];
      var items = rawItems is List ? List<Object?>.from(rawItems) : <Object?>[];
      if (remaining != null && items.length > remaining) {
        items = items.sublist(0, remaining);
      }
      pageData[key] = items;
      if (remaining != null) remaining -= items.length;
      final pageTruncated = result.truncated || pageData['truncated'] == true;
      final nextRaw = result.cursor ?? pageData['nextCursor'];
      final next = nextRaw is String && nextRaw.isNotEmpty ? nextRaw : null;
      if (combined == null) {
        combined = Map<String, Object?>.from(pageData)
          ..remove(key)
          ..remove('truncated')
          ..remove('nextCursor')
          ..remove('cursor');
      } else if (!isList && pageData['scanned'] != null) {
        combined['scanned'] = pageData['scanned'];
      }
      if (action.options.json) {
        collected.addAll(items);
      } else {
        final text = renderCallText(action, pageData);
        if (text.isNotEmpty) {
          terminal.writeOut('$text\n');
          await terminal.flush();
        }
      }
      if (interrupt.isInterrupted) {
        interrupted = true;
        break;
      }
      if (remaining != null && remaining <= 0) {
        truncated = pageTruncated || next != null;
        break;
      }
      if (next == null || next == lastCursor) {
        truncated = pageTruncated;
        break;
      }
      lastCursor = next;
      args['cursor'] = next;
    }
    if (action.options.json) {
      if (interrupted) {
        terminal.writeOut('${jsonError('cancelled', 'Interrupted.')}\n');
        await terminal.flush();
        return CliExit.interrupted;
      }
      final out = Map<String, Object?>.from(combined ?? {});
      out[key] = collected;
      out['truncated'] = truncated;
      terminal.writeOut('${jsonSuccess(out)}\n');
      await terminal.flush();
      return CliExit.ok;
    }
    return interrupted ? CliExit.interrupted : CliExit.ok;
  } finally {
    await interrupt.cancel();
  }
}

Future<int> _runSettings(
  SettingsAction action,
  CliEnvironment env,
  CliTerminal terminal,
) async {
  final json = action.options.json;
  if (action.needsConfirmation) {
    if (!terminal.stdinHasTerminal || !terminal.stdoutHasTerminal) {
      final message =
          'Changing settings needs a real terminal and a typed yes.';
      if (json) {
        terminal.writeOut('${jsonError(kTerminalRequiredCode, message)}\n');
      } else {
        terminal.writeErr('airclone: $message\n');
      }
      await terminal.flush();
      return CliExit.refused;
    }
    final promptOut = json ? terminal.writeErr : terminal.writeOut;
    for (final line in action.promptLines) {
      promptOut('$line\n');
    }
    promptOut('Type yes to confirm: ');
    await terminal.flush();
    final answer = await terminal.readLine();
    if (answer == null || answer.trim() != 'yes') {
      if (json) {
        terminal.writeOut(
          '${jsonError(kNotConfirmedCode, 'Nothing was changed.')}\n',
        );
      }
      await terminal.flush();
      return CliExit.refused;
    }
    if (!json) {
      terminal.writeOut('\n');
    }
  }
  final bridge = _bridgeFor(env, mode: 'cli', terminal: terminal);
  try {
    final result = await bridge.settings(action.action, action.args);
    final data = Map<String, Object?>.from(result.data);
    if (json) {
      terminal.writeOut('${jsonSuccess(data)}\n');
    } else {
      final text = action.needsConfirmation
          ? renderSettingsChangeText(action, data)
          : renderSettingsStatusText(action, data);
      if (text.isNotEmpty) terminal.writeOut('$text\n');
    }
    await terminal.flush();
    return CliExit.ok;
  } finally {
    await bridge.close();
  }
}
