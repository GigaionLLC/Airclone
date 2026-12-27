import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone_ipc/airclone_ipc.dart' show BridgeLimits;
import 'package:airclone_wire/airclone_wire.dart';
import 'package:test/test.dart';

import 'support/binary.dart';
import 'support/fake_bridge.dart';

class _Term implements CliTerminal {
  _Term({this.stdoutHasTerminal = false, this.stderrHasTerminal = false});
  @override
  bool stdinHasTerminal = false;
  @override
  bool stdoutHasTerminal;
  bool stderrHasTerminal;
  final out = <int>[];
  final err = <int>[];
  @override
  void writeOut(String text) => out.addAll(utf8.encode(text));
  @override
  void writeOutBytes(List<int> bytes) => out.addAll(bytes);
  @override
  void writeErr(String text) => err.addAll(utf8.encode(text));
  @override
  void writeErrBytes(List<int> bytes) => err.addAll(bytes);
  @override
  Future<void> flush() async {}
  @override
  Future<String?> readLine() async => null;
}

void main() {
  test(
    'console words stay whole; leading rclone is dropped; help is short',
    () {
      final action = parseCliArguments([
        'console',
        'rclone',
        'copy',
        './a work:b',
        '--checksum',
        '--json',
      ], workingDirectory: '/work');
      expect(action, isA<CallAction>());
      final call = action as CallAction;
      expect(call.command, 'console');
      expect(call.args, {
        'words': ['copy', './a work:b', '--checksum', '--json'],
        'cwd': '/work',
      });
      expect(call.options.json, isFalse);
      expect(call.options.dryRun, isFalse);

      for (final words in [
        ['console'],
        ['console', '--help'],
        ['console', '-h'],
      ]) {
        final help = parseCliArguments(words) as HelpAction;
        expect(help.text, contains('Usage: airclone-cli console'));
        expect(help.text, contains('Example: airclone-cli console lsl'));
      }
      expect(
        () => parseCliArguments(['console', 'rclone']),
        throwsA(isA<WireError>().having((e) => e.exitCode, 'exit', 2)),
      );
    },
  );

  test('console word and cwd bounds fit a client frame', () {
    WireError? bad(List<String> argv) {
      try {
        parseCliArguments(argv, workingDirectory: '/work');
        return null;
      } on WireError catch (e) {
        return e;
      }
    }

    expect(
      bad([
        'console',
        for (var i = 0; i <= BridgeLimits.maxConsoleWords; i++) 'a',
      ]),
      isNotNull,
    );
    expect(
      bad(['console', 'x' * (BridgeLimits.maxConsoleWordChars + 1)]),
      isNotNull,
    );
    expect(
      bad(['console', for (var i = 0; i < 32; i++) 'x' * 2049]),
      isNotNull,
    );
    expect(
      parseCliArguments([
        'console',
        for (var i = 0; i < 50; i++) 'a',
      ], workingDirectory: '/work'),
      isA<CallAction>(),
    );
  });

  test('console is not in the MCP catalog', () {
    expect(kMcpTools.map((t) => t.name), isNot(contains('console')));
  });

  test(
    'streams raw stdout to a pipe/sink and keeps the rclone exit code',
    () async {
      final temp = await Directory.systemTemp.createTemp(
        'airclone_console_test_',
      );
      final env = await baseEnv(temp);
      final app = FakeBridgeApp(Directory(env['XDG_RUNTIME_DIR']!));
      await app.start();
      addTearDown(() async {
        await app.close();
        await temp.delete(recursive: true);
      });
      final got = <Map<String, Object?>>[];
      app.onCall = (session, frame) async {
        got.add(frame);
        final id = '${frame['id']}';
        await session.sendOutput(id, 'out', [0xff, 0x0a, 0x1b, 0x41]);
        await session.sendOutput(id, 'err', utf8.encode('airclone: hidden\n'));
        await session.sendResult(id, {'exitCode': 7});
      };
      final term = _Term(stdoutHasTerminal: false);
      final code = await runAircloneCli(
        ['console', 'ls', 'work:'],
        environment: CliEnvironment(
          terminal: term,
          bridgeEnvironment: env,
          currentDirectory: '/work',
        ),
      );
      expect(code, 7);
      expect(term.out, [0xff, 0x0a, 0x1b, 0x41]);
      expect(utf8.decode(term.err), 'airclone: hidden\n');
      expect(got.single['op'], 'call');
      expect(got.single['command'], 'console');
      expect(got.single['args'], {
        'words': ['ls', 'work:'],
        'cwd': '/work',
      });
    },
  );

  test(
    'on a terminal controls are shown, except newline, tab and return',
    () async {
      final temp = await Directory.systemTemp.createTemp(
        'airclone_console_test_',
      );
      final env = await baseEnv(temp);
      final app = FakeBridgeApp(Directory(env['XDG_RUNTIME_DIR']!));
      await app.start();
      addTearDown(() async {
        await app.close();
        await temp.delete(recursive: true);
      });
      app.onCall = (session, frame) async {
        final id = '${frame['id']}';
        await session.sendOutput(
          id,
          'out',
          utf8.encode('a\tb\r\nc\x1b[31m\u0007\u009b'),
        );
        await session.sendResult(id, {'exitCode': 0});
      };
      final term = _Term(stdoutHasTerminal: true);
      final code = await runAircloneCli(
        ['console', 'ls', 'work:'],
        environment: CliEnvironment(
          terminal: term,
          bridgeEnvironment: env,
          currentDirectory: '/work',
        ),
      );
      expect(code, 0);
      expect(
        utf8.decode(term.out),
        'a\tb\r\nc\x1b[31m\u27E6U+0007\u27E7\u27E6U+009B\u27E7',
      );
    },
  );

  test(
    'terminal filter keeps colour, cursor-move and erase-line CSI, even split; positioning, clear and OSC/private stay marks',
    () async {
      final temp = await Directory.systemTemp.createTemp(
        'airclone_console_test_',
      );
      final env = await baseEnv(temp);
      final app = FakeBridgeApp(Directory(env['XDG_RUNTIME_DIR']!));
      await app.start();
      addTearDown(() async {
        await app.close();
        await temp.delete(recursive: true);
      });
      app.onCall = (session, frame) async {
        final id = '${frame['id']}';
        // rclone -P style sequences, split over frames, plus things a name
        // could carry that must not reach the terminal as controls.
        final parts = <String>[
          '\x1b[2',
          'K\x1b[1',
          'G\x1b[1A\x1b[38;5;',
          '196mred\x1b[0m\x1b]0;title\x07\x1b[?25l\x1b[10J'
              '\x1b[1;1H\x1b[2;3f\x1b[2J\x1b[3J',
        ];
        for (final part in parts) {
          await session.sendOutput(id, 'out', utf8.encode(part));
        }
        await session.sendResult(id, {'exitCode': 0});
      };
      final term = _Term(stdoutHasTerminal: true);
      final code = await runAircloneCli(
        ['console', 'copy', 'a', 'b', '-P'],
        environment: CliEnvironment(
          terminal: term,
          bridgeEnvironment: env,
          currentDirectory: '/work',
        ),
      );
      expect(code, 0);
      final text = utf8.decode(term.out);
      expect(text, contains('\x1b[2K\x1b[1G\x1b[1A\x1b[38;5;196mred\x1b[0m'));
      expect(text, isNot(contains('\x1b]')));
      expect(text, isNot(contains('\x1b[?25l')));
      expect(text, contains('\u27E6U+001B\u27E7]0;title\u27E6U+0007\u27E7'));
      expect(text, contains('\u27E6U+001B\u27E7[?25l'));
      for (final marked in ['10J', '1;1H', '2;3f', '2J', '3J']) {
        expect(text, contains('\u27E6U+001B\u27E7[$marked'));
        expect(text.contains('\x1b[$marked'), false, reason: marked);
      }
    },
  );

  test('stderr terminal filter is its own check, not stdout', () async {
    final temp = await Directory.systemTemp.createTemp(
      'airclone_console_test_',
    );
    final env = await baseEnv(temp);
    final app = FakeBridgeApp(Directory(env['XDG_RUNTIME_DIR']!));
    await app.start();
    addTearDown(() async {
      await app.close();
      await temp.delete(recursive: true);
    });
    app.onCall = (session, frame) async {
      final id = '${frame['id']}';
      await session.sendOutput(
        id,
        'err',
        utf8.encode('bad\x1b[31m.txt\x1b[2K\x1b]0;x\x07\n'),
      );
      await session.sendResult(id, {'exitCode': 1});
    };
    // stderr is a terminal, stdout is a pipe/indexed file.
    final term = _Term(stdoutHasTerminal: false, stderrHasTerminal: true);
    final code = await runAircloneCli(
      ['console', 'ls', 'work:'],
      environment: CliEnvironment(
        terminal: term,
        bridgeEnvironment: env,
        currentDirectory: '/work',
      ),
    );
    expect(code, 1);
    expect(term.out, isEmpty);
    final err = utf8.decode(term.err);
    expect(err, contains('bad\x1b[31m.txt\x1b[2K'));
    expect(err, isNot(contains('\x1b]0;x')));
    expect(err, contains('\u27E6U+001B\u27E7]0;x\u27E6U+0007\u27E7\n'));

    // stdout terminal, stderr pipe: stderr is left byte for byte.
    final term2 = _Term(stdoutHasTerminal: true, stderrHasTerminal: false);
    app.onCall = (session, frame) async {
      final id = '${frame['id']}';
      await session.sendOutput(id, 'err', utf8.encode('raw\x1b]x\n'));
      await session.sendResult(id, {'exitCode': 0});
    };
    final code2 = await runAircloneCli(
      ['console', 'ls', 'work:'],
      environment: CliEnvironment(
        terminal: term2,
        bridgeEnvironment: env,
        currentDirectory: '/work',
      ),
    );
    expect(code2, 0);
    expect(utf8.decode(term2.err), 'raw\x1b]x\n');
  });

  test('console ignores a --timeout word; the client has no timeout', () async {
    final temp = await Directory.systemTemp.createTemp(
      'airclone_console_test_',
    );
    final env = await baseEnv(temp);
    final app = FakeBridgeApp(Directory(env['XDG_RUNTIME_DIR']!));
    await app.start();
    addTearDown(() async {
      await app.close();
      await temp.delete(recursive: true);
    });
    List<String>? words;
    app.onCall = (session, frame) async {
      words = ((frame['args'] as Map)['words'] as List).cast<String>();
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      await session.sendResult('${frame['id']}', {'exitCode': 0});
    };
    final term = _Term();
    final watch = Stopwatch()..start();
    final code = await runAircloneCli(
      ['console', 'ls', 'x:', '--timeout', '1'],
      environment: CliEnvironment(
        terminal: term,
        bridgeEnvironment: env,
        currentDirectory: '/work',
      ),
    );
    expect(code, 0);
    expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(1000));
    expect(words, ['ls', 'x:', '--timeout', '1']);
  });

  test('slow output reader pauses the connection before the result', () async {
    final temp = await Directory.systemTemp.createTemp(
      'airclone_console_test_',
    );
    final env = await baseEnv(temp);
    final app = FakeBridgeApp(Directory(env['XDG_RUNTIME_DIR']!));
    await app.start();
    addTearDown(() async {
      await app.close();
      await temp.delete(recursive: true);
    });
    app.onCall = (session, frame) async {
      final id = '${frame['id']}';
      await session.sendOutput(id, 'out', [1]);
      await session.sendOutput(id, 'out', [2]);
      await session.sendResult(id, {'exitCode': 0});
    };
    final endpoint = BridgeEndpoint.forThisUser(environment: env);
    final client = BridgeClient(endpoint: endpoint, mode: 'cli');
    final gate = Completer<void>();
    final received = <int>[];
    var done = false;
    final call = await client.startCall(
      'console',
      {
        'words': ['cat', 'x:'],
        'cwd': '/work',
      },
      onOutput: (stream, bytes) async {
        received.add(bytes.single);
        await gate.future;
      },
    );
    unawaited(
      call.result.then((_) {
        done = true;
      }),
    );
    for (var i = 0; i < 200 && received.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(received, [1]);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(received, [1], reason: 'the second frame waits for the reader');
    expect(done, isFalse);
    gate.complete();
    final answer = await call.result;
    expect(received, [1, 2]);
    expect(answer.data['exitCode'], 0);
    expect(done, isTrue);
    await client.close();
  });
}
