/// `airclone-cli console`: switches, checks in the app, child rclone, output,
/// stop, the job row, the log and the rule that assistants never get it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/assistant/activity_log.dart';
import 'package:airclone/src/assistant/commands.dart';
import 'package:airclone/src/assistant/console_action.dart';
import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/assistant/gate.dart';
import 'package:airclone/src/assistant/look_actions.dart';
import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_rig.dart';

class _Child {
  _Child([this._given]);
  final out = StreamController<List<int>>();
  final err = StreamController<List<int>>();
  final exit = Completer<int>();
  final RcloneCommand? _given;
  var stops = 0;
  bool get given => _given != null;

  late final RcloneCommand _own = RcloneCommand.forTest(
    stdout: out.stream,
    stderr: err.stream,
    exitCode: exit.future,
    stop: () async {
      stops++;
      if (!exit.isCompleted) exit.complete(143);
      if (!out.isClosed) await out.close();
      if (!err.isClosed) await err.close();
    },
  );

  RcloneCommand get command => _given ?? _own;

  Future<void> finish(int code) async {
    if (!out.isClosed) await out.close();
    if (!err.isClosed) await err.close();
    if (!exit.isCompleted) exit.complete(code);
  }
}

class _ConsoleEngine extends FakeEngine implements RcloneCommandHost {
  _ConsoleEngine() : super((_, _) => <String, dynamic>{});

  final starts = <(List<String>, String?)>[];
  _Child Function() next = _Child.new;
  _Child? last;

  @override
  Future<RcloneCommand> startCommand(
    List<String> args, {
    String? workingDirectory,
  }) async {
    starts.add((args, workingDirectory));
    final child = last = next();
    return child.command;
  }
}

class _Jobs implements ConsoleJobs {
  final started = <String>[];
  final stops = <int, Future<void> Function()>{};
  final finished = <(int, JobStatus, String?)>[];

  @override
  int start(String source) {
    started.add(source);
    return started.length - 1;
  }

  @override
  void onStop(int id, Future<void> Function() stop) => stops[id] = stop;

  @override
  void finish(int id, JobStatus status, {String? error}) =>
      finished.add((id, status, error));
}

class _Sink {
  final chunks = <(String, List<int>)>[];
  Completer<void>? wait;
  Future<void> call(String stream, List<int> bytes) async {
    chunks.add((stream, bytes));
    if (wait != null) await wait!.future;
  }
}

void main() {
  late _ConsoleEngine engine;
  late _Jobs jobs;
  late ConsoleRuns runs;
  late AssistantRig rig;
  late Directory work;

  setUp(() {
    engine = _ConsoleEngine();
    jobs = _Jobs();
    runs = ConsoleRuns();
    work = Directory.systemTemp.createTempSync('airclone-console-work');
    addTearDown(() => work.deleteSync(recursive: true));
    rig = AssistantRig(engine, consoleJobs: jobs, consoleRuns: runs);
  });

  Future<Answer> run(
    List<String> words, {
    CallStop? stop,
    OutputSink? output,
    String? cwd,
    Caller by = terminal,
  }) => rig.core.call(
    by,
    'console',
    {'words': words, 'cwd': cwd ?? work.path},
    stop: stop,
    output: output,
  );

  test('both switches are needed, and missing consoleEnabled is off', () async {
    await expectLater(run(['ls', 'x:']), refused(AssistantCode.consoleOff));
    await rig.cliOn();
    await expectLater(run(['ls', 'x:']), refused(AssistantCode.consoleOff));
    await rig.consoleOn();
    await expectLater(
      run(['ls', 'x:'], by: assistant),
      refused(AssistantCode.consoleForbidden),
    );

    final old = jsonEncode({
      'schema': 1,
      'enabled': true,
      'cliEnabled': true,
      'set': 'lookOnly',
      'places': <Object?>[],
    });
    rig.settings.file.parent.createSync(recursive: true);
    rig.settings.file.writeAsStringSync(old);
    final loaded = await rig.settings.load();
    expect(loaded.damaged, isFalse);
    expect(loaded.consoleEnabled, isFalse);
    await expectLater(run(['ls', 'x:']), refused(AssistantCode.consoleOff));
  });

  test('checks run in the app from the parsed words', () async {
    await rig.consoleOn();
    Future<void> refusedWith(List<String> words, String part) async {
      try {
        await run(words);
        fail('accepted $words');
      } on AssistantError catch (e) {
        expect(e.code, AssistantCode.consoleRefused, reason: '$words');
        expect(e.message, contains(part), reason: '$words');
      }
    }

    await refusedWith(['config', 'show'], 'Blocked');
    await refusedWith(['frobnicate', 'x:'], 'Unknown command');
    await refusedWith(['ls', 'x:', '--rc-no-auth'], 'Blocked');
    try {
      await run(['config', '--rc-pass', 'secret']);
      fail('accepted blocked verb with refused engine flag');
    } on AssistantError catch (e) {
      expect(e.code, AssistantCode.consoleRefused);
      expect(e.message, contains('--rc-pass'));
      expect(e.message, isNot(contains('not permitted in the console')));
    }
    await refusedWith(['ls', 'x:', '-vv'], 'Refused');
    await refusedWith(['ls', 'x:', '--log-level=DEBUG'], 'Refused');
    await refusedWith(['rcat', 'x:file'], 'standard input');
    expect(engine.starts, isEmpty);
  });

  test('cwd must be absolute and there', () async {
    await rig.consoleOn();
    await expectLater(
      run(['ls', 'x:'], cwd: 'relative/path'),
      refused(AssistantCode.consoleCwd),
    );
    await expectLater(
      run(['ls', 'x:'], cwd: '${work.path}/missing'),
      refused(AssistantCode.consoleCwd),
    );
    expect(engine.starts, isEmpty);
  });

  test('in-process engine is refused with where to choose the other', () async {
    await rig.consoleOn();
    final plain = AssistantRig(FakeEngine((_, _) => {}));
    await plain.consoleOn();
    await expectLater(
      plain.core.call(terminal, 'console', {
        'words': ['ls', 'x:'],
        'cwd': work.path,
      }),
      refused(AssistantCode.consoleEngine),
    );
    expect(AssistantCode.consoleEngine.text, contains('Settings → Engine'));
  });

  test(
    'runs the child with the exact words and cwd, streams and logs',
    () async {
      await rig.consoleOn();
      final child = _Child();
      engine.next = () => child;
      final sink = _Sink();
      final answer = run([
        'lsl',
        'work:',
        '--sftp-pass',
        'hunter2',
      ], output: sink.call);
      while (engine.starts.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(engine.starts.single.$1, [
        'lsl',
        'work:',
        '--sftp-pass',
        'hunter2',
      ]);
      expect(engine.starts.single.$2, work.path);
      child.out.add([0, 1, 2, 255]);
      child.err.add(utf8.encode('Authorization: Bearer SECRET\nerror line\n'));
      await child.finish(3);
      final result = await answer;
      expect(result.data['exitCode'], 3);
      expect(result.partly, isTrue);
      expect(sink.chunks.first.$1, 'out');
      expect(sink.chunks.first.$2, [0, 1, 2, 255]);
      final errBytes = [
        for (final (stream, bytes) in sink.chunks)
          if (stream == 'err') ...bytes,
      ];
      final errText = utf8.decode(errBytes);
      expect(errText, isNot(contains('SECRET')));
      expect(errText, contains('redacted'));
      expect(errText, contains('error line\n'));
      expect(jobs.started, ['rclone lsl work: --sftp-pass ‹redacted›']);
      expect(jobs.finished.single.$2, JobStatus.failed);
      final log = (await rig.log.changes()).single;
      expect(log.action, 'console');
      expect(log.path, 'rclone lsl work: --sftp-pass <redacted>');
      expect(log.outcome, Outcome.failed);
      expect(log.note, 'exit 3');
    },
  );

  test(
    'output chunks are at most 64 KiB and the reader gives back pressure',
    () async {
      await rig.consoleOn();
      final child = _Child();
      engine.next = () => child;
      final sink = _Sink();
      final gate = Completer<void>();
      sink.wait = Completer<void>();
      final answer = run(['cat', 'big'], output: sink.call);
      while (engine.starts.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final big = List<int>.filled(70 * 1024, 65);
      child.out.add(big);
      while (sink.chunks.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(sink.chunks.single.$2.length, 64 * 1024);
      // The reader stops: the second chunk waits for it.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(sink.chunks.length, 1);
      sink.wait!.complete();
      sink.wait = gate;
      while (sink.chunks.length < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(sink.chunks[1].$2.length, 70 * 1024 - 64 * 1024);
      gate.complete();
      await child.finish(0);
      expect((await answer).data['exitCode'], 0);
    },
  );

  test('200 MB stream with a reader that stops does not fill memory', () async {
    await rig.consoleOn();
    final out = StreamController<List<int>>();
    final exit = Completer<int>();
    var produced = 0;
    const chunk = 64 * 1024;
    const total = 200 * 1024 * 1024;
    Timer? timer;
    void produce() {
      if (exit.isCompleted || out.isClosed) return;
      if (out.isPaused) return;
      if (produced < total) {
        out.add(List<int>.filled(chunk, 65));
        produced += chunk;
      }
    }

    out.onListen = () {
      timer = Timer.periodic(const Duration(milliseconds: 1), (_) => produce());
    };
    out.onResume = produce;
    final child = RcloneCommand.forTest(
      stdout: out.stream,
      stderr: const Stream.empty(),
      exitCode: exit.future,
      stop: () async {
        if (!exit.isCompleted) exit.complete(143);
        timer?.cancel();
        if (!out.isClosed) await out.close();
      },
    );
    engine.next = () => _Child(child);
    final gate = Completer<void>();
    final sink = _Sink()..wait = gate;
    final stop = CallStop();
    final answer = run(['cat', 'big.bin'], output: sink.call, stop: stop);
    for (var i = 0; i < 400 && sink.chunks.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(sink.chunks, isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    // The reader stopped; the source did not run ahead to 200 MB.
    expect(produced, lessThan(5 * 1024 * 1024));
    gate.complete();
    stop.stop(AssistantCode.cancelled);
    await expectLater(answer, refused(AssistantCode.cancelled));
    expect(produced, lessThan(total));
  });

  test(
    'Stop, cancel and stopAll end the child; at most four at once',
    () async {
      await rig.consoleOn();
      final children = <_Child>[];
      final calls = <Future<Answer>>[];
      final queue = <_Child>[];
      engine.next = () => queue.removeAt(0);
      for (var i = 4; i < 8; i++) {
        final child = _Child();
        children.add(child);
        queue.add(child);
        calls.add(run(['ls', 'x$i:'], stop: CallStop()));
        // They can all end before the first of them is looked at below.
        calls.last.ignore();
      }
      // Wait for the 4th start, then the 5th is busy.
      for (var i = 0; i < 200 && engine.starts.length < 4; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(engine.starts.length, 4);
      final before = engine.starts.length;
      await expectLater(run(['ls', 'x:']), refused(AssistantCode.busy));
      expect(engine.starts.length, before);
      // Stop in the transfers list kills the child and ends the job canceled.
      await jobs.stops[0]!();
      expect(children[0].stops, 1);
      // Turning the switches off stops the rest.
      await runs.stopAll();
      for (final child in children.skip(1)) {
        expect(child.stops, greaterThanOrEqualTo(1));
      }
      for (final call in calls) {
        await expectLater(call, refused(AssistantCode.cancelled));
      }
    },
  );

  test('a cancelled call kills the child and says cancelled', () async {
    await rig.consoleOn();
    final child = _Child();
    engine.next = () => child;
    final stop = CallStop();
    final answer = run(['ls', 'x:'], stop: stop);
    while (engine.starts.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    stop.stop(AssistantCode.cancelled);
    await expectLater(answer, refused(AssistantCode.cancelled));
    expect(child.stops, 1);
    expect(jobs.finished.single.$2, JobStatus.canceled);
  });

  test('words and args bounds match the bridge frame', () {
    expect(
      () => checkArgs('console', {
        'words': List.filled(101, 'a'),
        'cwd': '/work',
      }),
      throwsA(isA<AssistantError>()),
    );
    expect(
      () => checkArgs('console', {
        'words': ['x' * 4097],
        'cwd': '/work',
      }),
      throwsA(isA<AssistantError>()),
    );
    checkArgs('console', {
      'words': ['ls', 'x:'],
      'cwd': '/work',
    });
  });

  test('callTime never ends a console command', () async {
    final tight = AssistantRig(
      engine,
      consoleJobs: jobs,
      consoleRuns: runs,
      callTime: const Duration(milliseconds: 40),
    );
    await tight.consoleOn();
    final child = _Child();
    engine.next = () => child;
    final answer = tight.core.call(terminal, 'console', {
      'words': ['ls', 'x:'],
      'cwd': work.path,
    });
    while (engine.starts.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await child.finish(0);
    final result = await answer;
    expect(result.data['exitCode'], 0);
    expect(jobs.finished.last.$2, JobStatus.success);
  });

  test('failing output sink or child output stream ends the child', () async {
    await rig.consoleOn();
    // The reader fails while the child is still running.
    final child = _Child();
    engine.next = () => child;
    Future<void> brokenSink(String stream, List<int> bytes) async {
      throw StateError('reader gone');
    }

    final answer = run(['cat', 'x:'], output: brokenSink);
    while (engine.starts.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    child.out.add([1, 2, 3]);
    await expectLater(answer, refused(AssistantCode.cancelled));
    expect(child.stops, 1);
    expect(jobs.finished.last.$2, JobStatus.canceled);

    // The child's own stdout stream errors while exitCode is still pending.
    final second = _Child();
    engine.next = () => second;
    final answer2 = run(['cat', 'x:'], output: _Sink().call);
    while (engine.starts.length < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    second.out.addError(StateError('broken read'));
    await expectLater(answer2, refused(AssistantCode.cancelled));
    expect(second.stops, 1);
  });
}
