import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone_wire/airclone_wire.dart';
import 'package:test/test.dart';

import 'support/binary.dart';
import 'support/fake_bridge.dart';

class TestTerminal implements CliTerminal {
  @override
  bool stdinHasTerminal;
  @override
  bool stdoutHasTerminal;
  String? answer;
  final StringBuffer out = StringBuffer();
  final StringBuffer err = StringBuffer();

  TestTerminal({this.stdinHasTerminal = true, this.stdoutHasTerminal = true});

  @override
  void writeOut(String text) => out.write(text);
  @override
  void writeOutBytes(List<int> bytes) =>
      writeOut(utf8.decode(bytes, allowMalformed: true));
  @override
  void writeErr(String text) => err.write(text);
  @override
  void writeErrBytes(List<int> bytes) =>
      writeErr(utf8.decode(bytes, allowMalformed: true));
  @override
  Future<void> flush() async {}
  @override
  Future<String?> readLine() async => answer;
}

void main() {
  late Directory temp;
  late Map<String, String> env;
  late FakeBridgeApp app;
  late Map<String, Object?> status;
  late List<Map<String, Object?>> settingsFrames;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('airclone_settings_test_');
    env = await baseEnv(temp);
    app = FakeBridgeApp(Directory(env['XDG_RUNTIME_DIR']!));
    await app.start();
    status = {
      'assistant': false,
      'cli': false,
      'damaged': false,
      'set': 'lookOnly',
      'places': [
        {
          'id': 'p_3fa9c2d18a01',
          'name': 'Google Drive',
          'permissions': ['look', 'read'],
          'shared': false,
          'paused': false,
        },
      ],
    };
    settingsFrames = [];
    app.onSettings = (session, frame) async {
      settingsFrames.add(frame);
      final action = frame['action'] as String;
      if (action == 'status') {
        await session.sendResult('${frame['id']}', status);
      } else {
        await session.sendResult('${frame['id']}', {
          'assistant': action == 'mcp.allow' ? true : status['assistant'],
          'cli': action == 'cli.on'
              ? true
              : action == 'cli.off'
              ? false
              : status['cli'],
          'damaged': false,
          'set': 'custom',
          'places': status['places'],
        });
      }
    };
  });

  tearDown(() async {
    await app.close();
    await temp.delete(recursive: true);
  });

  Future<({int code, TestTerminal terminal})> run(
    List<String> args, {
    TestTerminal? terminal,
    bool json = false,
  }) async {
    final term = terminal ?? TestTerminal();
    final code = await runAircloneCli([
      ...args,
      if (json) '--json',
    ], environment: CliEnvironment(terminal: term, bridgeEnvironment: env));
    return (code: code, terminal: term);
  }

  test(
    'cli status answers without a terminal and renders on/off and damaged',
    () async {
      final off = await run(
        ['cli', 'status'],
        terminal: TestTerminal(
          stdinHasTerminal: false,
          stdoutHasTerminal: false,
        ),
      );
      expect(off.code, 0);
      expect(
        off.terminal.out.toString(),
        'Commands in a terminal: off\nrclone commands in the terminal: off\n',
      );

      status['cli'] = true;
      final on = await run(
        ['cli', 'status'],
        terminal: TestTerminal(
          stdinHasTerminal: false,
          stdoutHasTerminal: false,
        ),
      );
      expect(
        on.terminal.out.toString(),
        'Commands in a terminal: on\nrclone commands in the terminal: off\n',
      );

      final json = await run(
        ['cli', 'status'],
        json: true,
        terminal: TestTerminal(
          stdinHasTerminal: false,
          stdoutHasTerminal: false,
        ),
      );
      final decoded = jsonDecode(json.terminal.out.toString()) as Map;
      expect(decoded['ok'], true);
      expect((decoded['data'] as Map)['cli'], true);

      status['damaged'] = true;
      final damaged = await run(
        ['cli', 'status'],
        terminal: TestTerminal(
          stdinHasTerminal: false,
          stdoutHasTerminal: false,
        ),
      );
      expect(
        damaged.terminal.out.toString(),
        'Assistant settings could not be read (damaged or unknown version), so the switches are off.\n'
        'Commands in a terminal: off\n'
        'rclone commands in the terminal: off\n',
      );
      expect(
        settingsFrames.every(
          (f) => f['action'] == 'status' && (f['args'] as Map).isEmpty,
        ),
        isTrue,
      );
    },
  );

  test(
    'mcp status shows master, places, permissions, paused and damaged',
    () async {
      status['assistant'] = true;
      final text = await run(
        ['mcp', 'status'],
        terminal: TestTerminal(
          stdinHasTerminal: false,
          stdoutHasTerminal: false,
        ),
      );
      expect(text.code, 0);
      expect(
        text.terminal.out.toString(),
        'Assistant access: on\n'
        'Places:\n'
        '  Google Drive (p_3fa9c2d18a01)  look, read\n',
      );

      ((status['places'] as List).first as Map)['paused'] = true;
      final paused = await run(
        ['mcp', 'status'],
        terminal: TestTerminal(
          stdinHasTerminal: false,
          stdoutHasTerminal: false,
        ),
      );
      expect(
        paused.terminal.out.toString(),
        contains(
          'This place changed since it was allowed: Google Drive. It is paused until you tick it again.',
        ),
      );

      status['damaged'] = true;
      final damaged = await run(
        ['mcp', 'status'],
        terminal: TestTerminal(
          stdinHasTerminal: false,
          stdoutHasTerminal: false,
        ),
      );
      expect(
        damaged.terminal.out.toString(),
        startsWith(
          'Assistant settings could not be read (damaged or unknown version), so the switches are off.\nAssistant access: off',
        ),
      );

      final json = await run(
        ['mcp', 'status'],
        json: true,
        terminal: TestTerminal(
          stdinHasTerminal: false,
          stdoutHasTerminal: false,
        ),
      );
      final decoded = jsonDecode(json.terminal.out.toString()) as Map;
      expect(decoded['ok'], true);
      expect((decoded['data'] as Map)['damaged'], true);
    },
  );

  test('mcp status shows dry run only in text and JSON', () async {
    status['assistant'] = true;
    ((status['places'] as List).first as Map)['dryRunOnly'] = true;
    final text = await run(
      ['mcp', 'status'],
      terminal: TestTerminal(stdinHasTerminal: false, stdoutHasTerminal: false),
    );
    expect(text.code, 0);
    expect(
      text.terminal.out.toString(),
      'Assistant access: on\n'
      'Places:\n'
      '  Google Drive (p_3fa9c2d18a01)  look, read  dry run only\n',
    );
    final json = await run(
      ['mcp', 'status'],
      json: true,
      terminal: TestTerminal(stdinHasTerminal: false, stdoutHasTerminal: false),
    );
    final decoded = jsonDecode(json.terminal.out.toString()) as Map;
    final data = decoded['data'] as Map;
    expect(((data['places'] as List).single as Map)['dryRunOnly'], isTrue);
  });

  test(
    'settings changes refuse without a real terminal and send nothing',
    () async {
      for (final args in [
        ['cli', 'on'],
        ['cli', 'off'],
        ['mcp', 'allow', 'Google Drive', 'look'],
        ['mcp', 'deny', 'Google Drive'],
        ['mcp', 'off'],
      ]) {
        final text = await run(
          args,
          terminal: TestTerminal(
            stdinHasTerminal: false,
            stdoutHasTerminal: true,
          )..answer = 'yes',
        );
        expect(text.code, 4, reason: '$args stdin not terminal');
        expect(text.terminal.out.toString(), isEmpty);
        expect(text.terminal.err.toString(), contains('real terminal'));

        final json = await run(
          args,
          json: true,
          terminal: TestTerminal(
            stdinHasTerminal: true,
            stdoutHasTerminal: false,
          )..answer = 'yes',
        );
        expect(json.code, 4, reason: '$args stdout not terminal');
        final decoded = jsonDecode(json.terminal.out.toString()) as Map;
        expect(decoded['ok'], false);
        expect((decoded['error'] as Map)['code'], 'terminal_required');
      }
      expect(settingsFrames, isEmpty);
      expect(app.sessions, isEmpty);
    },
  );

  test('typed yes is required: any other answer cancels with exit 4', () async {
    for (final answer in ['no', 'YES', '', 'y', 'yes please']) {
      final term = TestTerminal()..answer = answer;
      final result = await run(['cli', 'on'], terminal: term);
      expect(result.code, 4, reason: 'answer "$answer"');
      expect(result.terminal.out.toString(), contains('Type yes to confirm: '));
    }
    final eof = await run(['cli', 'on'], terminal: TestTerminal());
    expect(eof.code, 4);
    expect(settingsFrames, isEmpty);

    final jsonTerm = TestTerminal()..answer = 'nope';
    final json = await run(['mcp', 'off'], terminal: jsonTerm, json: true);
    expect(json.code, 4);
    expect(json.terminal.err.toString(), contains('Type yes to confirm: '));
    final decoded = jsonDecode(json.terminal.out.toString()) as Map;
    expect((decoded['error'] as Map)['code'], 'not_confirmed');
    expect(settingsFrames, isEmpty);
  });

  test('cli on/off prompt, sends typed settings frame and changes text', () async {
    final onTerm = TestTerminal()..answer = 'yes';
    final on = await run(['cli', 'on'], terminal: onTerm);
    expect(on.code, 0);
    expect(
      on.terminal.out.toString(),
      contains(
        'This will let commands in a terminal use all saved places and all actions.',
      ),
    );
    expect(
      on.terminal.out.toString(),
      contains('Delete, replace and sync still ask in an Airclone window.'),
    );
    expect(
      on.terminal.out.toString(),
      contains(
        'Any program that can run commands on this computer can use this switch too.',
      ),
    );
    expect(
      on.terminal.out.toString(),
      contains(
        'A program that controls your whole computer can change any setting; this cannot stop that.',
      ),
    );
    expect(on.terminal.out.toString(), contains('Commands in a terminal: on'));
    expect(settingsFrames.last['action'], 'cli.on');
    expect(settingsFrames.last['args'], isEmpty);

    final offTerm = TestTerminal()..answer = 'yes';
    final off = await run(['cli', 'off'], terminal: offTerm);
    expect(off.code, 0);
    expect(
      off.terminal.out.toString(),
      contains('Commands in a terminal: off'),
    );
    expect(settingsFrames.last['action'], 'cli.off');
  });

  test(
    'mcp allow, deny and off send typed args and canonical permissions',
    () async {
      final allowTerm = TestTerminal()..answer = 'yes';
      final allow = await run([
        'mcp',
        'allow',
        'Google Drive',
        'read,look',
      ], terminal: allowTerm);
      expect(allow.code, 0);
      expect(
        allow.terminal.out.toString(),
        contains(
          'This will allow the assistant to use "Google Drive" for: look, read.',
        ),
      );
      expect(
        allow.terminal.out.toString(),
        contains('It also turns Assistant access on if it is off.'),
      );
      expect(
        allow.terminal.out.toString(),
        contains('Allowed Google Drive: look, read'),
      );
      expect(settingsFrames.last['action'], 'mcp.allow');
      expect(settingsFrames.last['args'], {
        'place': 'Google Drive',
        'permissions': ['look', 'read'],
      });

      final allTerm = TestTerminal()..answer = 'yes';
      final all = await run([
        'mcp',
        'allow',
        'NAS:Backup',
        'all',
      ], terminal: allTerm);
      expect(all.code, 0);
      expect(settingsFrames.last['args'], {
        'place': 'NAS',
        'path': 'Backup',
        'permissions': ['look', 'read', 'add', 'move', 'delete', 'tasks'],
      });

      final folderTerm = TestTerminal()..answer = 'yes';
      final folder = await run([
        'mcp',
        'allow',
        'Google Drive:Backups/Photos',
        'look',
      ], terminal: folderTerm);
      expect(folder.code, 0);
      expect(
        folder.terminal.out.toString(),
        contains('"Google Drive:Backups/Photos"'),
      );
      expect(
        folder.terminal.out.toString(),
        contains('Allowed Google Drive:Backups/Photos: look'),
      );
      expect(settingsFrames.last['args'], {
        'place': 'Google Drive',
        'path': 'Backups/Photos',
        'permissions': ['look'],
      });

      final denyTerm = TestTerminal()..answer = 'yes';
      final deny = await run([
        'mcp',
        'deny',
        'Google Drive',
        'read',
      ], terminal: denyTerm);
      expect(deny.code, 0);
      expect(
        deny.terminal.out.toString(),
        contains('This will remove read from "Google Drive".'),
      );
      expect(
        deny.terminal.out.toString(),
        contains('Removed read from Google Drive'),
      );
      expect(settingsFrames.last['action'], 'mcp.deny');
      expect(settingsFrames.last['args'], {
        'place': 'Google Drive',
        'permissions': ['read'],
      });

      final denyAllTerm = TestTerminal()..answer = 'yes';
      final denyAll = await run([
        'mcp',
        'deny',
        'Google Drive',
      ], terminal: denyAllTerm);
      expect(denyAll.code, 0);
      expect(
        denyAll.terminal.out.toString(),
        contains(
          'This will remove "Google Drive" from the assistant\'s places.',
        ),
      );
      expect(denyAll.terminal.out.toString(), contains('Removed Google Drive'));
      expect(settingsFrames.last['args'], {'place': 'Google Drive'});

      final offTerm = TestTerminal()..answer = 'yes';
      final off = await run(['mcp', 'off'], terminal: offTerm);
      expect(off.code, 0);
      expect(
        off.terminal.out.toString(),
        contains('This will turn Assistant access off.'),
      );
      expect(settingsFrames.last['action'], 'mcp.off');
      expect(settingsFrames.last['args'], isEmpty);
    },
  );

  test('mcp allow shows control signs in the path as marks', () async {
    final term = TestTerminal()..answer = 'yes';
    final result = await run([
      'mcp',
      'allow',
      'Google Drive:evil\u001b[31m',
      'look',
    ], terminal: term);
    expect(result.code, 0);
    final out = result.terminal.out.toString();
    expect(out, contains('"Google Drive:evil\u27E6U+001B\u27E7[31m"'));
    expect(out.contains('\u001b'), false);
    expect(settingsFrames.last['args'], {
      'place': 'Google Drive',
      'path': 'evil\u001b[31m',
      'permissions': ['look'],
    });
  });

  test(
    'allow and deny say the place label the app returns, including the folder',
    () async {
      app.onSettings = (session, frame) async {
        settingsFrames.add(frame);
        final action = frame['action'] as String;
        final places = action == 'mcp.deny'
            ? <Map<String, Object?>>[
                {
                  'id': 'p_docs',
                  'name': 'Files:Docs',
                  'permissions': ['look'],
                  'shared': false,
                  'paused': false,
                },
              ]
            : <Map<String, Object?>>[
                {
                  'id': 'p_docs_folder',
                  'name': 'Files:Docs',
                  'permissions': ['look'],
                  'shared': false,
                  'paused': false,
                },
              ];
        await session.sendResult('${frame['id']}', {
          'assistant': true,
          'cli': false,
          'damaged': false,
          'set': 'custom',
          'places': places,
        });
      };

      final allowTerm = TestTerminal()..answer = 'yes';
      final allow = await run([
        'mcp',
        'allow',
        'Files:Docs/',
        'look',
      ], terminal: allowTerm);
      expect(allow.code, 0);
      expect(
        allow.terminal.out.toString(),
        contains('Allowed Files:Docs: look'),
      );
      expect(settingsFrames.last['args'], {
        'place': 'Files',
        'path': 'Docs/',
        'permissions': ['look'],
      });

      final denyTerm = TestTerminal()..answer = 'yes';
      final deny = await run([
        'mcp',
        'deny',
        'p_docs',
        'look',
      ], terminal: denyTerm);
      expect(deny.code, 0);
      expect(
        deny.terminal.out.toString(),
        contains('Removed look from Files:Docs'),
      );
      expect(settingsFrames.last['args'], {
        'place': 'p_docs',
        'permissions': ['look'],
      });

      final denyFolderTerm = TestTerminal()..answer = 'yes';
      final denyFolder = await run([
        'mcp',
        'deny',
        'Files:Docs',
      ], terminal: denyFolderTerm);
      expect(denyFolder.code, 0);
      expect(
        denyFolder.terminal.out.toString(),
        contains('Removed Files:Docs'),
      );
    },
  );

  test('settings frame is only sent after yes, never before', () async {
    final term = TestTerminal()..answer = 'yes';
    final code = await run([
      'mcp',
      'allow',
      'Google Drive',
      'look',
    ], terminal: term);
    expect(code.code, 0);
    expect(settingsFrames, hasLength(1));
    expect(settingsFrames.single['op'], 'settings');
    expect(settingsFrames.single['action'], 'mcp.allow');
  });

  test(
    'settings JSON mode keeps stdout pure JSON and prompt on stderr',
    () async {
      final term = TestTerminal()..answer = 'yes';
      final result = await run(['cli', 'on'], terminal: term, json: true);
      expect(result.code, 0);
      final decoded = jsonDecode(result.terminal.out.toString()) as Map;
      expect(decoded['ok'], true);
      expect(result.terminal.err.toString(), contains('Type yes to confirm: '));
      expect(result.terminal.err.toString(), contains('cannot stop that.'));
    },
  );

  test('cat shows control signs only when stdout is a terminal', () async {
    const raw = 'a\u001b[31m\u2028b\nc\td\u202ee';
    app.onCall = (session, frame) async {
      await session.sendResult('${frame['id']}', {
        'path': 'x',
        'bytes': raw.length,
        'mime': 'text/plain',
        'text': raw,
        'truncated': false,
      });
    };

    final terminalOut = TestTerminal(stdoutHasTerminal: true);
    final onTerminal = await run([
      'cat',
      'Google Drive:x',
    ], terminal: terminalOut);
    expect(onTerminal.code, 0);
    expect(terminalOut.out.toString(), displayText(raw));
    expect(
      terminalOut.out.toString(),
      'a\u27E6U+001B\u27E7[31m\u27E6U+2028\u27E7b\nc\td\u27E6U+202E\u27E7e',
    );
    expect(terminalOut.out.toString(), contains('\n'));
    expect(terminalOut.out.toString(), contains('\t'));

    final pipeOut = TestTerminal(stdoutHasTerminal: false);
    final toPipe = await run(['cat', 'Google Drive:x'], terminal: pipeOut);
    expect(toPipe.code, 0);
    expect(pipeOut.out.toString(), raw);

    final jsonOut = TestTerminal(stdoutHasTerminal: true);
    final asJson = await run(
      ['cat', 'Google Drive:x'],
      terminal: jsonOut,
      json: true,
    );
    expect(asJson.code, 0);
    expect((jsonDecode(jsonOut.out.toString()) as Map)['data']['text'], raw);
    expect(jsonOut.out.toString(), isNot(contains('\u001b')));
    expect(jsonOut.out.toString(), isNot(contains('\u2028')));
    expect(jsonOut.out.toString(), contains('\\u001b'));
  });

  test(
    'compiled binary refuses settings change when stdin is a pipe, exit 4',
    () async {
      final binary = await compileCliBinary();
      final result = await runCliBinary(
        binary,
        ['cli', 'on'],
        environment: env,
        stdinText: 'yes\n',
      );
      expect(result.exitCode, 4);
      expect(result.stdout, isEmpty);
      expect(result.stderr, contains('real terminal'));
      expect(settingsFrames, isEmpty);
    },
  );
}
