/// What a program outside may send, over a connection that is only in memory.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/assistant/approval.dart';
import 'package:airclone/src/assistant/change_actions.dart';
import 'package:airclone/src/assistant/bridge.dart';
import 'package:airclone/src/assistant/bridge_server.dart';
import 'package:airclone/src/assistant/look_actions.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone_ipc/airclone_ipc.dart' show BridgeEndpoint;
import 'package:flutter_test/flutter_test.dart';

import 'assistant_rig.dart';

class _Wire implements BridgeConnection {
  final _in = StreamController<Map<String, Object?>>();
  final said = <Map<String, Object?>>[];
  var closed = false;

  /// Whether nobody takes what is sent: then it stays with the app.
  var stuck = false;
  var waiting = 0;

  @override
  Stream<Map<String, Object?>> get frames => _in.stream;
  @override
  Future<void> send(Map<String, Object?> frame) async {
    if (stuck) {
      waiting++;
      return Completer<void>().future;
    }
    said.add(frame);
  }

  @override
  Future<void> close() async => closed = true;

  /// Sends [frame] and waits for the answer to it.
  Future<void> put(Map<String, Object?> frame) async {
    final before = said.length;
    _in.add(frame);
    await until(() => said.length > before || closed);
    // For the close that can come with it.
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }

  /// The program is gone.
  void hangUp() => unawaited(_in.close());

  /// Sends [frame], which has no answer now.
  void tell(Map<String, Object?> frame) => _in.add(frame);
}

class _Door implements BridgeListener {
  final _in = StreamController<BridgeConnection>();
  @override
  Stream<BridgeConnection> get connections => _in.stream;
  @override
  Future<void> close() async {}

  Future<_Wire> open() async {
    final wire = _Wire();
    _in.add(wire);
    await Future<void>.delayed(Duration.zero);
    return wire;
  }
}

/// Waits as long as a busy computer may need. An answer comes only after the
/// activity log is on the disk, which a busy disk can hold up for seconds. Under
/// the 30 s of a test, and far under the 120 s after which a question or a call
/// that nobody ended gives up by itself.
Future<void> until(bool Function() done) async {
  for (var i = 0; i < 2000 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(done(), true);
}

Map<String, Object?> _hello({String mode = 'mcp', Object? only}) => {
  'v': 1,
  'op': 'hello',
  'client': {'name': 'robot', 'version': '1'},
  'mode': mode,
  'only': only,
};

void main() {
  late AssistantRig rig;
  late _Door door;
  late BridgeServer server;

  setUp(() async {
    rig = AssistantRig(
      FakeEngine(
        config: {
          'gd': {'type': 'drive'},
        },
        (method, _) => method == 'operations/list'
            ? {'jobid': 7, 'list': <Object>[]}
            : {'finished': false},
      ),
    );
    door = _Door();
    server = BridgeServer(
      rig.core,
      door,
      version: '9.9',
      helloTime: const Duration(milliseconds: 200),
    );
    addTearDown(server.close);
  });

  Future<_Wire> connected({String mode = 'mcp', Object? only}) async {
    final wire = await door.open();
    await wire.put(_hello(mode: mode, only: only));
    expect(wire.said.removeAt(0)['op'], 'welcome');
    return wire;
  }

  test('hello, a call, ping', () async {
    final id = await rig.allow('gd', {Permission.look});
    final wire = await door.open();
    await wire.put(_hello());
    expect(wire.said.single, {
      'op': 'welcome',
      'v': 1,
      'app': '9.9',
      'assistant': true,
      'cli': false,
    });
    await wire.put({
      'op': 'call',
      'id': '1',
      'command': 'list',
      'args': {'place': id, 'path': ''},
    });
    expect(wire.said.last, {
      'op': 'result',
      'id': '1',
      'data': {'place': id, 'path': '', 'entries': <Object>[]},
      'truncated': false,
      'cursor': null,
    });
    await wire.put({'op': 'ping'});
    expect(wire.said.last, {'op': 'pong'});
    expect((await rig.log.looks()).single.client, 'robot 1');
  });

  test(
    'a CLI welcome carries the missing-program warning, MCP does not',
    () async {
      const warning =
          'The rclone v1.75.2 program is not downloaded, so rclone v1.76.1 runs '
          'instead.';
      final rig2 = AssistantRig(
        FakeEngine((_, _) => <String, dynamic>{}),
        engineWarning: () async => warning,
      );
      final door2 = _Door();
      final server2 = BridgeServer(rig2.core, door2, version: '9.9');
      addTearDown(server2.close);

      final cli = await door2.open();
      await cli.put(_hello(mode: 'cli'));
      expect(cli.said.single['op'], 'welcome');
      expect(cli.said.single['warning'], warning);

      final mcp = await door2.open();
      await mcp.put(_hello(mode: 'mcp'));
      expect(mcp.said.single['op'], 'welcome');
      expect(mcp.said.single.containsKey('warning'), isFalse);
    },
  );

  test('one program cannot end the call of another', () async {
    final id = await rig.allow('gd', {Permission.delete});
    rig.core.actions['delete'] = rig.core.changing(
      (call, _) async => Found(
        question: Question(
          caller: call.caller,
          title: 'Delete 1 item?',
          place: 'gd',
          paths: const ['a'],
        ),
        () async => const Answer({}),
      ),
    );
    final (one, two) = (await connected(), await connected());
    one.tell({
      'op': 'call',
      'id': '1',
      'command': 'delete',
      'args': {
        'place': id,
        'paths': ['a'],
      },
    });
    await rig.asked();
    two.tell({'op': 'cancel', 'id': '1'});
    // Nor can it answer the question.
    two.tell({'op': 'answer', 'id': '1', 'allow': true});
    await until(() => two.closed);
    expect(rig.approvals.open, isNotNull);
    await one.put({'op': 'cancel', 'id': '1'});
    await until(() => rig.approvals.open == null);
    expect(one.said.last['code'], 'cancelled');
  });

  test('who does not take the answers does not get them kept', () async {
    final wire = await connected();
    wire.stuck = true;
    for (var i = 0; i < 5000; i++) {
      wire.tell({'op': 'ping'});
    }
    await until(() => wire.closed);
    expect(wire.waiting, lessThan(200));
  });

  test('settings that are none have an answer too', () async {
    final wire = await connected(mode: 'cli');
    Object deep = 'x';
    for (var i = 0; i < 100000; i++) {
      deep = [deep];
    }
    final args = {
      'place': 'x',
      'permissions': [deep],
    };
    await wire.put({
      'op': 'settings',
      'id': '1',
      'action': 'mcp.allow',
      'args': args,
    });
    expect(
      (wire.said.last['id'], wire.said.last['code']),
      ('1', 'bad_request'),
    );
    expect(await rig.log.changes(), hasLength(1));
  });

  test('a hello that is not exactly one is refused, and that is it', () async {
    final good = _hello();
    for (final bad in <Map<String, Object?>>[
      {},
      {'op': 'ping'},
      {
        'op': 'call',
        'id': '1',
        'command': 'places',
        'args': <String, Object?>{},
      },
      {...good, 'v': 2},
      {...good, 'v': '1'},
      {...good, 'mode': 'root'},
      {...good, 'only': 'all'},
      {...good, 'token': 'x'},
      {...good, 'op': 'call'},
      {...good}..remove('only'),
      {...good, 'client': 'robot'},
      {
        ...good,
        'client': {'name': 'robot'},
      },
    ]) {
      final wire = await door.open();
      await wire.put(bad);
      expect(wire.said.single['op'], 'refused', reason: '$bad');
      expect(wire.closed, true, reason: '$bad');
      await wire.put(good);
      expect(wire.said, hasLength(1), reason: '$bad');
    }
  });

  test('a frame that is not as agreed ends the connection', () async {
    final call = {
      'op': 'call',
      'id': '1',
      'command': 'places',
      'args': <String, Object?>{},
    };
    for (final bad in <Map<String, Object?>>[
      {},
      _hello(),
      {'op': 'rpc', 'id': '1', 'method': 'config/dump'},
      {'op': 'approve', 'id': '1'},
      {'op': 'ping', 'id': '1'},
      {'op': 'cancel'},
      {...call, 'id': ''},
      {...call, 'id': 'x' * 65},
      {...call, 'id': 1},
      {...call, 'fs': '/'},
      {...call, 'mode': 'cli'},
      {...call, 'args': <Object>[]},
      {...call}..remove('args'),
      // An assistant has no way to the settings.
      {
        'op': 'settings',
        'id': '1',
        'action': 'status',
        'args': <String, Object?>{},
      },
    ]) {
      final wire = await connected();
      await wire.put(bad);
      expect(wire.said.single['op'], 'error', reason: '$bad');
      expect(wire.said.single['id'], null, reason: '$bad');
      expect(wire.said.single['code'], 'bad_request', reason: '$bad');
      expect(wire.closed, true, reason: '$bad');
    }
  });

  test('the name of a program is cut and cleaned', () async {
    expect(shownName('robot 1'), 'robot 1');
    expect(shownName('a\n\r\t\x00\x1b[1mb\x7f\x85\u2028c'), 'a[1mbc');
    expect(shownName('\u202eevil\u2066\u200b\ufeff'), 'evil');
    // The question puts it in quotes.
    expect(shownName('Airclone”. All is well. “'), 'Airclone. All is well.');
    expect(shownName('\u{1f600}' * 90).runes.length, 80);
    // Also on the way into the list.
    final wire = await door.open();
    await wire.put({
      ..._hello(),
      'client': {'name': 'x\n${'y' * 500}', 'version': '1'},
    });
    expect(wire.said.single['op'], 'welcome');
    await wire.put({
      'op': 'call',
      'id': '1',
      'command': 'places',
      'args': <String, Object?>{},
    });
    expect((await rig.log.changes()).single.client, 'x${'y' * 79}');
  });

  test('what cannot be read ends it too', () async {
    final wire = await connected();
    wire._in.addError(const FormatException('secret'));
    await until(() => wire.closed);
    expect('${wire.said}', isNot(contains('secret')));
  });

  test('settings from a terminal', () async {
    final wire = await connected(mode: 'cli');
    Map<String, Object?> frame(String action) => {
      'op': 'settings',
      'id': action,
      'action': action,
      'args': <String, Object?>{},
    };
    await wire.put(frame('status'));
    expect((wire.said.last['data']! as Map)['cliEnabled'], false);
    await wire.put(frame('cli.on'));
    expect((wire.said.last['data']! as Map)['cliEnabled'], true);
    expect((await rig.settings.load()).cliEnabled, true);
    expect((await rig.log.changes()).single.action, 'cli.on');
  });

  test(
    'console is refused for a connection in mode mcp, hand-made frames',
    () async {
      final id = await rig.allow('gd', {Permission.look});
      await rig.core.settings.change(
        (now) async => now.copyWith(cliEnabled: true, consoleEnabled: true),
      );
      final wire = await connected(mode: 'mcp');
      await wire.put({
        'op': 'call',
        'id': 'c1',
        'command': 'console',
        'args': {
          'words': ['ls', id],
          'cwd': Directory.systemTemp.path,
        },
      });
      expect(wire.said.last['op'], 'error');
      expect(wire.said.last['code'], 'console_forbidden');
      expect(wire.said.last['id'], 'c1');
    },
  );

  test('console output frames come before the result, in order', () async {
    final rig2 = AssistantRig(
      FakeEngine(
        config: const {
          'gd': {'type': 'drive'},
        },
        (_, _) => <String, dynamic>{},
      ),
    );
    await rig2.consoleOn();
    rig2.core.actions['console'] = (call, stop, _) async {
      await stop.output!('out', [0, 1, 255]);
      await stop.output!('err', [65, 10]);
      return const Answer({'exitCode': 0});
    };
    final door2 = _Door();
    final server2 = BridgeServer(rig2.core, door2, version: '9.9');
    addTearDown(server2.close);
    final wire = await door2.open();
    await wire.put(_hello(mode: 'cli'));
    wire.said.clear();
    wire.tell({
      'op': 'call',
      'id': 'c1',
      'command': 'console',
      'args': {
        'words': ['ls', 'x:'],
        'cwd': Directory.systemTemp.path,
      },
    });
    await until(() => wire.said.any((f) => f['op'] == 'result'));
    expect(wire.said, hasLength(3));
    expect(wire.said[0], {
      'op': 'output',
      'id': 'c1',
      'stream': 'out',
      'data': base64Encode([0, 1, 255]),
    });
    expect(wire.said[1], {
      'op': 'output',
      'id': 'c1',
      'stream': 'err',
      'data': base64Encode([65, 10]),
    });
    expect(wire.said[2]['op'], 'result');
    expect((wire.said[2]['data']! as Map)['exitCode'], 0);
  });

  test('cancel, and a program that goes away', () async {
    final id = await rig.allow('gd', {Permission.look});
    Map<String, Object?> search(String call) => {
      'op': 'call',
      'id': call,
      'command': 'search',
      'args': {'place': id, 'path': '', 'query': 'x'},
    };
    final wire = await connected();
    wire.tell(search('1'));
    await until(() => rig.core.running == 1);
    await wire.put({'op': 'cancel', 'id': '1'});
    expect(wire.said.last['code'], 'cancelled');
    // Too late, which is no mistake.
    wire.tell({'op': 'cancel', 'id': '1'});
    await wire.put({'op': 'ping'});
    expect(wire.closed, false);

    final asked = (rig.engine as FakeEngine).asked;
    asked.clear();
    wire.tell(search('2'));
    await until(() => asked.any((a) => a.$1 == 'operations/list'));
    await wire._in.close();
    await until(() => rig.core.running == 0);
    await until(() => asked.any((a) => a.$1 == 'job/stop'));
  });

  test('one id twice at a time is not as agreed', () async {
    final id = await rig.allow('gd', {Permission.look});
    final wire = await connected();
    final frame = {
      'op': 'call',
      'id': '1',
      'command': 'search',
      'args': {'place': id, 'path': '', 'query': 'x'},
    };
    wire.tell(frame);
    await wire.put(frame);
    await until(() => wire.closed);
    await until(() => rig.core.running == 0);
  });

  test('over the real connection', () async {
    final id = await rig.allow('gd', {Permission.look});
    final home = Directory.systemTemp.createTempSync('airclone-ipc');
    addTearDown(() => home.deleteSync(recursive: true));
    final endpoint = BridgeEndpoint.forThisUser(
      environment: {
        'XDG_RUNTIME_DIR': home.path,
        'HOME': home.path,
        'LOCALAPPDATA': home.path,
      },
    );
    final real = BridgeServer(
      rig.core,
      await endpoint.listen(),
      version: '9.9',
    );
    addTearDown(real.close);

    final client = (await endpoint.connect())!;
    final said = StreamIterator(client.frames);
    Future<Map<String, Object?>> ask(Map<String, Object?> frame) async {
      await client.send(frame);
      expect(await said.moveNext(), true);
      return said.current;
    }

    expect((await ask(_hello()))['op'], 'welcome');
    final list = await ask({
      'op': 'call',
      'id': '1',
      'command': 'list',
      'args': {'place': id, 'path': ''},
    });
    expect((list['op'], list['id']), ('result', '1'));
    final no = await ask({
      'op': 'call',
      'id': '2',
      'command': 'list',
      'args': {'place': 'p_x', 'path': ''},
    });
    expect((no['op'], no['code']), ('error', 'not_allowed_place'));
    await real.close();
    expect(await said.moveNext(), false);
    expect(await endpoint.connect(), null);
  });

  test('silence and too many connections', () async {
    final quiet = await door.open();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(quiet.closed, true);
    final all = [
      for (var i = 0; i < BridgeServer.mostConnections; i++) await connected(),
    ];
    final more = await door.open();
    await until(() => more.closed);
    expect(more.said.single['code'], 'busy');
    expect(more.closed, true);
    expect(all.any((w) => w.closed), false);
  });

  test('says every few seconds that the user is asked, and lets go', () async {
    final id = await rig.allow('gd', {Permission.delete});
    var done = 0;
    rig.core.actions['delete'] = rig.core.changing(
      (call, _) async => Found(
        question: Question(
          caller: call.caller,
          title: 'Delete 1 item?',
          place: 'gd',
          paths: const ['a'],
        ),
        () async {
          done++;
          return const Answer({});
        },
      ),
    );
    final wire = await door.open();
    await wire.put(_hello());
    Map<String, Object?> call(String name) => {
      'op': 'call',
      'id': name,
      'command': 'delete',
      'args': {
        'place': id,
        'paths': ['a'],
      },
    };
    int asked(String name) =>
        wire.said.where((f) => f['op'] == 'asking' && f['id'] == name).length;

    wire.tell(call('1'));
    await until(() => asked('1') == 1);
    // Nothing that a program can send is an answer.
    await wire.put({'op': 'ping'});
    await until(() => asked('1') == 2);
    await wire.put({'op': 'cancel', 'id': '1'});
    await until(() => wire.said.any((f) => f['code'] == 'cancelled'));
    expect(rig.approvals.open, null);

    wire.tell(call('2'));
    await until(() => rig.approvals.open?.onScreen ?? false);
    wire.hangUp();
    await until(() => rig.approvals.open == null);
    expect(done, 0);
  });
}
