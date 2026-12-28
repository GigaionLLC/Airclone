/// Reading a file, the list of transfers, and showing a folder: what goes out,
/// how much of it, and to whom.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/assistant/gate.dart';
import 'package:airclone/src/assistant/host.dart';
import 'package:airclone/src/assistant/look_actions.dart';
import 'package:airclone/src/assistant/read_action.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/places.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'assistant_rig.dart';

void main() {
  group('read_file', () {
    late AssistantRig rig;
    late String id;
    late int size;
    late Future<void> Function(HttpResponse to) give;
    var now = DateTime(2026);

    setUp(() async {
      HttpOverrides.global = null; // The binding answers every call with 400.
      size = 5;
      give = (to) async => to.write('hello');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((r) async {
        r.response.bufferOutput = false;
        try {
          await give(r.response);
          await r.response.close();
        } catch (_) {
          // The other side had enough.
        }
      });
      Map<String, Object?> file(String name) => {
        'Name': name,
        'Path': name,
        'IsDir': false,
        'Size': size,
        'MimeType': 'text/plain',
      };
      final engine = FakeEngine(
        config: {
          'gd': {'type': 'drive'},
          's3': {'type': 's3'},
        },
        (method, params) => method == 'operations/list'
            ? {
                'list': [file('a.txt')],
              }
            : {'item': file(params['remote'] as String)},
      )..files = 'http://127.0.0.1:${server.port}';
      rig = AssistantRig(engine, now: () => now);
      id = await rig.allow('gd', {Permission.read});
    });

    Future<Answer> read({
      Caller by = assistant,
      int? most,
      String? place,
      CallStop? stop,
    }) => rig.core.call(by, 'read_file', {
      'place': place ?? id,
      'path': 'a.txt',
      'maxBytes': ?most,
    }, stop: stop);

    /// Sends [part] again and again, until nobody listens.
    Future<void> Function(HttpResponse) endless(List<int> part) => (to) async {
      var gone = false;
      unawaited(
        to.done.then((_) {}, onError: (_) {}).whenComplete(() => gone = true),
      );
      while (!gone) {
        to.add(part);
        await to.flush();
        await Future<void>.delayed(Duration.zero);
      }
    };

    /// Sends [parts], then no more, and does not end the answer. Who waits for
    /// more of it waits for good.
    Future<void> Function(HttpResponse) thenNothing(List<List<int>> parts) =>
        (to) async {
          for (final part in parts) {
            to.add(part);
            await to.flush();
          }
          await Completer<void>().future;
        };

    test('the text, and in the list only how much it was', () async {
      final answer = await read();
      expect(answer.data, {
        'place': id,
        'path': 'a.txt',
        'bytes': 5,
        'mime': 'text/plain',
        'text': 'hello',
      });
      expect(answer.truncated, false);
      final row = (await rig.log.looks()).single;
      expect((row.path, row.note), ('a.txt', '5 bytes'));
      expect(rig.log.file.readAsStringSync(), isNot(contains('hello')));
    });

    test('ends where the file ended when it was looked at', () async {
      give = endless(utf8.encode('grows '));
      final answer = await read();
      expect((answer.data['text'], answer.truncated), ('grows', true));
      size = -1;
      expect((await read(most: 9)).data['text'], 'grows gro');
    });

    test('what is not text ends it at once', () async {
      size = 1 << 40;
      // Nothing comes after what no text has, so an answer means that no more
      // was waited for: not for the 256 KiB that were asked for either.
      give = thenNothing([
        [0x25, 0x50, 0x44, 0x46, 0x00],
      ]);
      await expectLater(read(), refused(AssistantCode.notText));
      // Also far behind the start.
      give = thenNothing([
        List.filled(40000, 0x41),
        [1],
      ]);
      await expectLater(read(), refused(AssistantCode.notText));
    });

    test('does not cut a letter in two', () async {
      size = 100;
      give = (to) async => to.add(utf8.encode('ab\u20ac\u{1f600}cd'));
      expect((await read(most: 4)).data['text'], 'ab');
      expect((await read(most: 5)).data['text'], 'ab\u20ac');
      expect((await read(most: 8)).data['text'], 'ab\u20ac');
      expect((await read(most: 9)).data['text'], 'ab\u20ac\u{1f600}');
    });

    test('an answer to an assistant has an end, also with odd text', () async {
      size = 200000;
      for (final part in ['"', '\u{1f600}', 'x\n']) {
        give = (to) async => to.add(utf8.encode(part * 60000));
        final answer = await read(most: 200000);
        expect(jsonEncode(answer.data).length, lessThan(kMaxAnswerChars));
        expect(answer.truncated, true);
        final text = answer.data['text']! as String;
        expect((part * 60000).startsWith(text), true);
        expect(text.runes.length, greaterThan(20000));
      }
      // In a terminal it is what was asked for.
      await rig.cliOn();
      give = (to) async => to.write('x' * 200000);
      final all = await read(by: terminal);
      expect((all.data['text']! as String).length, 200000);
    });

    test('4 MiB an hour from a place, whoever asks', () async {
      now = DateTime(2026);
      size = kMaxReadBytes;
      give = (to) async => to.write('x');
      await rig.cliOn();
      for (var i = 0; i < 16; i++) {
        now = now.add(const Duration(minutes: 1));
        await read(most: kMaxReadBytes, by: i.isEven ? assistant : terminal);
      }
      const other = Caller(name: 'new', cli: false);
      for (final by in [assistant, other, terminal]) {
        await expectLater(
          read(by: by, most: 1),
          refused(AssistantCode.readEnough),
        );
      }
      final s3 = await rig.allow('s3', {Permission.read});
      await read(place: s3);
      now = now.add(const Duration(minutes: 46));
      await read(most: 1);
    });

    test(
      'many at the same time get no more than one after the other',
      () async {
        size = kMaxReadBytes;
        give = (to) async => to.write('x');
        now = DateTime(2027);
        final all = await Future.wait([
          for (var i = 0; i < 20; i++)
            read(most: kMaxReadBytes).then((_) => true, onError: (_) => false),
        ]);
        expect(all.where((ok) => ok).length, 16);
      },
    );

    test('a call that is given up lets go of the file', () async {
      // A server that sends a little and then nothing, like a file that hangs.
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      final asked = Completer<void>();
      final gone = Completer<void>();
      server.listen((client) {
        client.write('HTTP/1.1 200 OK\r\nContent-Length: 1000\r\n\r\nabc');
        client.listen(
          (_) => asked.isCompleted ? null : asked.complete(),
          onDone: gone.complete,
          onError: (_) {},
        );
      });
      (rig.engine as FakeEngine).files = 'http://127.0.0.1:${server.port}';
      size = 1000;
      final stop = CallStop();
      final reading = expectLater(
        read(stop: stop),
        refused(AssistantCode.cancelled),
      );
      await asked.future;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(gone.isCompleted, false);
      stop.stop(AssistantCode.cancelled);
      await reading;
      await gone.future.timeout(const Duration(seconds: 5));
    });
  });

  group('transfers', () {
    late AssistantRig rig;
    Job job(int id, JobStatus status) => Job(
      id: id,
      type: JobType.copy,
      source: '/home/me/secret$id',
      dest: 'gd:private$id',
      status: status,
      bytes: 5,
      total: 10,
      error: status == JobStatus.failed ? '/home/me: token=abc' : null,
    );

    setUp(() async {
      rig = AssistantRig(FakeEngine((_, _) => {}));
      await rig.settings.change((s) async => s.copyWith(enabled: true));
      await rig.cliOn();
      rig.window.transfers = [
        job(0, JobStatus.running),
        job(1, JobStatus.running),
        job(2, JobStatus.failed),
      ];
      rig.core.startedByAssistants.addAll({1, 2});
    });
    Future<List<Object?>> ids(Caller by) async => [
      for (final t
          in (await rig.ask('transfers', {
                'action': 'list',
              }, by: by))['transfers']!
              as List)
        (t as Map)['jobId'],
    ];
    Future<Map<String, Object?>> stop(int id, {Caller by = assistant}) =>
        rig.ask('transfers', {'action': 'stop', 'jobId': id}, by: by);

    test('an assistant sees those of assistants, a terminal all', () async {
      expect(await ids(assistant), [3, 2]);
      expect(await ids(terminal), [3, 2, 1]);
      final all = await rig.ask('transfers', {'action': 'list'}, by: terminal);
      expect((all['transfers']! as List)[1], {
        'jobId': 2,
        'type': 'copy',
        'state': 'running',
        'bytes': 5,
        'total': 10,
        'speed': 0,
        'error': null,
      });
      for (final hidden in ['secret', 'private', '/home', 'token']) {
        expect(jsonEncode(all), isNot(contains(hidden)));
      }
    });

    test('and stops no other', () async {
      await expectLater(stop(1), refused(AssistantCode.notFound));
      await expectLater(stop(9), refused(AssistantCode.notFound));
      expect(rig.window.stopped, isEmpty);
      expect(await stop(2), {'stopped': true});
      expect(await stop(3), {'stopped': false});
      expect(await stop(1, by: terminal), {'stopped': true});
      expect(rig.window.stopped, [1, 0]);
      // Stopping is a change, listing is not.
      expect(
        [for (final e in await rig.log.changes()) e.note],
        ['job 1', 'job 3', 'job 2', 'job 9', 'job 1'],
      );
      await rig.log.clear();
      await ids(assistant);
      expect(await rig.log.changes(), isEmpty);
    });

    test('a connection for looking stops nothing', () async {
      const look = Caller(name: 'r', cli: false, only: {Permission.look});
      expect(await ids(look), [3, 2]);
      await expectLater(
        stop(2, by: look),
        refused(AssistantCode.notAllowedPermission),
      );
      expect(rig.window.stopped, isEmpty);
    });

    test('list and stop take what is theirs', () async {
      for (final args in <Map<String, Object?>>[
        {'action': 'stop'},
        {'action': 'list', 'jobId': 2},
        {'action': 'stop', 'jobId': 0},
      ]) {
        await expectLater(
          rig.ask('transfers', args),
          refused(AssistantCode.badRequest),
        );
      }
    });
  });

  group('open_in_airclone', () {
    test('shows a folder, and a file only where it is', () async {
      final rig = AssistantRig(
        FakeEngine(
          config: {
            'gd': {'type': 'drive'},
          },
          (method, params) => method == 'operations/fsinfo'
              ? {}
              : {
                  'item': switch (params['remote']) {
                    'Work' => {'Name': 'Work', 'Path': 'Work', 'IsDir': true},
                    'Work/run.exe' => {
                      'Name': 'run.exe',
                      'Path': 'Work/run.exe',
                      'IsDir': false,
                      'Size': 1,
                    },
                    _ => null,
                  },
                },
        ),
      );
      final id = await rig.allow('gd', {Permission.look});
      Future<Object?> open(String path) async => (await rig.ask(
        'open_in_airclone',
        {'place': id, 'path': path},
      ))['shown'];
      expect(await open(''), true);
      expect(await open('Work'), true);
      expect(await open('Work/run.exe'), true);
      expect(rig.window.shown, [
        ('gd', '', null),
        ('gd', 'Work', null),
        ('gd', 'Work', 'run.exe'),
      ]);
      await expectLater(open('gone'), refused(AssistantCode.notFound));
      expect(rig.window.shown, hasLength(3));
    });

    testWidgets('in a new tab, once', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('airclone/window'),
        (call) async {
          calls.add(call.method);
          return null;
        },
      );
      late RealWindow window;
      final read = Provider((ref) => window = RealWindow(ref));
      final box = ProviderContainer();
      addTearDown(box.dispose);
      box.read(read);
      const place = SavedPlace(
        label: 'gd',
        remote: Remote(name: 'gd', type: 'drive', fs: 'gd:'),
      );
      BrowserState pane() =>
          box.read(paneProvider(box.read(activePaneProvider)));
      final before = pane().tabs.length;
      await window.show(place, 'Work');
      await tester.pump();
      expect((pane().remote?.name, pane().openFolder), ('gd', 'Work'));
      expect(pane().tabs.length, before + 1);
      await window.show(place, 'Work');
      await tester.pump();
      expect(pane().tabs.length, before + 1);
      expect(calls.where((c) => c == 'show'), hasLength(2));
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
