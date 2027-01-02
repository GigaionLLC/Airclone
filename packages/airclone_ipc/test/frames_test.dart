import 'dart:convert';

import 'package:airclone_ipc/airclone_ipc.dart';
import 'package:test/test.dart';

void expectBadFrame(Object? value, {String? reason}) {
  expect(
    () => ClientFrame.parse(value),
    throwsA(isA<BridgeFrameException>()),
    reason: reason ?? 'client frame: $value',
  );
  expect(
    () => AppFrame.parse(value),
    throwsA(isA<BridgeFrameException>()),
    reason: reason ?? 'app frame: $value',
  );
}

void main() {
  group('limits', () {
    test('match the frozen bridge contract', () {
      expect(BridgeLimits.version, 1);
      expect(BridgeLimits.maxClientFrameBytes, 1024 * 1024);
      expect(BridgeLimits.maxAppFrameBytes, 4 * 1024 * 1024);
      expect(BridgeLimits.maxIdLength, 64);
      expect(BridgeLimits.maxConsoleWords, 100);
      expect(BridgeLimits.maxConsoleWordChars, 4096);
      expect(BridgeLimits.maxOutputBytes, 64 * 1024);
    });
  });

  group('client frames round trip', () {
    test('hello', () {
      final frame = ClientFrame.parse(<String, Object?>{
        'v': 1,
        'op': 'hello',
        'client': <String, Object?>{'name': 'airclone-cli', 'version': '1.2.3'},
        'mode': 'cli',
        'only': 'look',
      });
      expect(frame, isA<BridgeHelloFrame>());
      final hello = frame as BridgeHelloFrame;
      expect(hello.name, 'airclone-cli');
      expect(hello.version, '1.2.3');
      expect(hello.mode, 'cli');
      expect(hello.only, 'look');
      expect(ClientFrame.parse(hello.toJson()).toJson(), hello.toJson());
      for (final only in <Object?>[null, 'look', 'read']) {
        final parsed =
            ClientFrame.parse(<String, Object?>{
                  'v': 1,
                  'op': 'hello',
                  'client': <String, Object?>{
                    'name': 'caf\u00e9 \u65e5\u672c\u8a9e',
                    'version': '0.1',
                  },
                  'mode': 'mcp',
                  'only': only,
                })
                as BridgeHelloFrame;
        expect(parsed.only, only);
        expect(parsed.name, 'caf\u00e9 \u65e5\u672c\u8a9e');
      }
    });

    test('call, cancel, settings, ping', () {
      final call =
          ClientFrame.parse(<String, Object?>{
                'op': 'call',
                'id': 'c1',
                'command': 'places',
                'args': <String, Object?>{'cursor': null, 'n': 1},
              })
              as BridgeCallFrame;
      expect(call.command, 'places');
      expect(call.args['n'], 1);
      expect(ClientFrame.parse(call.toJson()).toJson(), call.toJson());

      final cancel =
          ClientFrame.parse(<String, Object?>{'op': 'cancel', 'id': 'c1'})
              as BridgeCancelFrame;
      expect(cancel.id, 'c1');
      expect(ClientFrame.parse(cancel.toJson()).toJson(), cancel.toJson());

      for (final action in BridgeLimits.settingsActions) {
        final settings =
            ClientFrame.parse(<String, Object?>{
                  'op': 'settings',
                  'id': 's1',
                  'action': action,
                  'args': <String, Object?>{},
                })
                as BridgeSettingsFrame;
        expect(settings.action, action);
        expect(
          ClientFrame.parse(settings.toJson()).toJson(),
          settings.toJson(),
        );
      }

      final ping = ClientFrame.parse(<String, Object?>{'op': 'ping'});
      expect(ping, isA<BridgePingFrame>());
      expect(ClientFrame.parse(ping.toJson()).toJson(), <String, Object?>{
        'op': 'ping',
      });
    });

    test('id length limit boundary', () {
      final ok = 'x' * 64;
      expect(
        ClientFrame.parse(<String, Object?>{'op': 'cancel', 'id': ok}),
        isA<BridgeCancelFrame>(),
      );
      expectBadFrame(<String, Object?>{'op': 'cancel', 'id': 'x' * 65});
      expectBadFrame(<String, Object?>{'op': 'cancel', 'id': ''});
    });
  });

  group('app frames round trip', () {
    test('welcome and refused', () {
      final welcome =
          AppFrame.parse(<String, Object?>{
                'op': 'welcome',
                'v': 1,
                'app': '1.3.1',
                'assistant': true,
                'cli': false,
              })
              as BridgeWelcomeFrame;
      expect(welcome.app, '1.3.1');
      expect(welcome.assistant, isTrue);
      expect(welcome.cli, isFalse);
      expect(welcome.warning, isNull);
      expect(AppFrame.parse(welcome.toJson()).toJson(), welcome.toJson());

      final warned =
          AppFrame.parse(<String, Object?>{
                'op': 'welcome',
                'v': 1,
                'app': '1.3.1',
                'assistant': true,
                'cli': true,
                'warning':
                    'The rclone v1.75.2 program is not downloaded, so '
                    'rclone v1.76.1 runs instead.',
              })
              as BridgeWelcomeFrame;
      expect(
        warned.warning,
        'The rclone v1.75.2 program is not downloaded, so rclone v1.76.1 '
        'runs instead.',
      );
      expect(AppFrame.parse(warned.toJson()).toJson(), warned.toJson());

      final refused =
          AppFrame.parse(<String, Object?>{
                'op': 'refused',
                'code': 'off',
                'message': 'Assistant access is off.',
              })
              as BridgeRefusedFrame;
      expect(refused.code, 'off');
      expect(AppFrame.parse(refused.toJson()).toJson(), refused.toJson());
    });

    test('progress, asking, result, error, pong', () {
      final progress =
          AppFrame.parse(<String, Object?>{
                'op': 'progress',
                'id': 'c1',
                'done': 0,
                'total': null,
                'message': 'copying',
              })
              as BridgeProgressFrame;
      expect(progress.done, 0);
      expect(progress.total, isNull);
      expect(AppFrame.parse(progress.toJson()).toJson(), progress.toJson());

      final progressTotal =
          AppFrame.parse(<String, Object?>{
                'op': 'progress',
                'id': 'c1',
                'done': 5,
                'total': 10,
                'message': '',
              })
              as BridgeProgressFrame;
      expect(progressTotal.total, 10);

      final asking =
          AppFrame.parse(<String, Object?>{'op': 'asking', 'id': 'c1'})
              as BridgeAskingFrame;
      expect(asking.id, 'c1');
      expect(AppFrame.parse(asking.toJson()).toJson(), asking.toJson());

      final output =
          AppFrame.parse(<String, Object?>{
                'op': 'output',
                'id': 'c1',
                'stream': 'out',
                'data': base64Encode([0, 1, 2, 255]),
              })
              as BridgeOutputFrame;
      expect(output.id, 'c1');
      expect(output.stream, 'out');
      expect(output.bytes, [0, 1, 2, 255]);
      expect(AppFrame.parse(output.toJson()).toJson(), output.toJson());
      for (final bad in <Map<String, Object?>>[
        {'op': 'output', 'id': 'c1', 'stream': 'other', 'data': ''},
        {'op': 'output', 'id': 'c1', 'stream': 'out', 'data': 'not base64!'},
        {
          'op': 'output',
          'id': 'c1',
          'stream': 'out',
          'data': base64Encode(List<int>.filled(64 * 1024 + 1, 0)),
        },
      ]) {
        expect(
          () => AppFrame.parse(bad),
          throwsA(isA<BridgeFrameException>()),
          reason: '$bad',
        );
      }

      final result =
          AppFrame.parse(<String, Object?>{
                'op': 'result',
                'id': 'c1',
                'data': <String, Object?>{'ok': true},
                'truncated': false,
                'cursor': null,
              })
              as BridgeResultFrame;
      expect(result.data['ok'], isTrue);
      expect(result.cursor, isNull);
      expect(AppFrame.parse(result.toJson()).toJson(), result.toJson());

      final resultCursor =
          AppFrame.parse(<String, Object?>{
                'op': 'result',
                'id': 'c1',
                'data': <String, Object?>{},
                'truncated': true,
                'cursor': 'next',
              })
              as BridgeResultFrame;
      expect(resultCursor.cursor, 'next');

      final error =
          AppFrame.parse(<String, Object?>{
                'op': 'error',
                'id': 'c1',
                'code': 'not_found',
                'message': 'Not found.',
              })
              as BridgeErrorFrame;
      expect(error.id, 'c1');
      expect(error.code, 'not_found');
      expect(AppFrame.parse(error.toJson()).toJson(), error.toJson());

      final errorWithoutId =
          AppFrame.parse(<String, Object?>{
                'op': 'error',
                'id': null,
                'code': 'bad_frame',
                'message': 'bad',
              })
              as BridgeErrorFrame;
      expect(errorWithoutId.id, isNull);

      final pong = AppFrame.parse(<String, Object?>{'op': 'pong'});
      expect(pong, isA<BridgePongFrame>());
      expect(AppFrame.parse(pong.toJson()), isA<BridgePongFrame>());
    });
  });

  group('strict parsing: unknown keys are refused everywhere', () {
    final clientSamples = <Map<String, Object?>>[
      <String, Object?>{
        'v': 1,
        'op': 'hello',
        'client': <String, Object?>{'name': 'n', 'version': 'v'},
        'mode': 'cli',
        'only': null,
      },
      <String, Object?>{
        'op': 'call',
        'id': 'c',
        'command': 'places',
        'args': <String, Object?>{},
      },
      <String, Object?>{'op': 'cancel', 'id': 'c'},
      <String, Object?>{
        'op': 'settings',
        'id': 's',
        'action': 'status',
        'args': <String, Object?>{},
      },
      <String, Object?>{'op': 'ping'},
    ];
    final appSamples = <Map<String, Object?>>[
      <String, Object?>{
        'op': 'welcome',
        'v': 1,
        'app': '1',
        'assistant': true,
        'cli': true,
      },
      <String, Object?>{'op': 'refused', 'code': 'x', 'message': 'y'},
      <String, Object?>{
        'op': 'progress',
        'id': 'c',
        'done': 0,
        'total': null,
        'message': '',
      },
      <String, Object?>{'op': 'asking', 'id': 'c'},
      <String, Object?>{
        'op': 'result',
        'id': 'c',
        'data': <String, Object?>{},
        'truncated': false,
        'cursor': null,
      },
      <String, Object?>{'op': 'error', 'id': 'c', 'code': 'x', 'message': 'y'},
      <String, Object?>{'op': 'pong'},
    ];

    test('top-level extra key is refused on every client frame', () {
      for (final sample in clientSamples) {
        final withExtra = <String, Object?>{...sample, 'extra': true};
        expect(
          () => ClientFrame.parse(withExtra),
          throwsA(isA<BridgeFrameException>()),
          reason: 'extra key on ${sample['op']}',
        );
      }
    });

    test('top-level extra key is refused on every app frame', () {
      for (final sample in appSamples) {
        final withExtra = <String, Object?>{...sample, 'extra': true};
        expect(
          () => AppFrame.parse(withExtra),
          throwsA(isA<BridgeFrameException>()),
          reason: 'extra key on ${sample['op']}',
        );
      }
    });

    test('nested extra key in hello.client is refused', () {
      expectBadFrame(<String, Object?>{
        'v': 1,
        'op': 'hello',
        'client': <String, Object?>{'name': 'n', 'version': 'v', 'extra': 1},
        'mode': 'cli',
        'only': null,
      });
      expectBadFrame(<String, Object?>{
        'v': 1,
        'op': 'hello',
        'client': <String, Object?>{'name': 'n'},
        'mode': 'cli',
        'only': null,
      });
    });

    test('every required key missing is refused', () {
      for (final sample in clientSamples) {
        for (final key in sample.keys.toList()) {
          final missing = Map<String, Object?>.of(sample)..remove(key);
          expect(
            () => ClientFrame.parse(missing),
            throwsA(isA<BridgeFrameException>()),
            reason: 'missing $key on ${sample['op']}',
          );
        }
      }
      for (final sample in appSamples) {
        for (final key in sample.keys.toList()) {
          final missing = Map<String, Object?>.of(sample)..remove(key);
          expect(
            () => AppFrame.parse(missing),
            throwsA(isA<BridgeFrameException>()),
            reason: 'missing $key on ${sample['op']}',
          );
        }
      }
    });
  });

  group('strict parsing: wrong types and values are refused', () {
    test('not an object, missing op, unknown op', () {
      expectBadFrame(null);
      expectBadFrame('ping');
      expectBadFrame(<Object?>[]);
      expectBadFrame(<String, Object?>{});
      expectBadFrame(<String, Object?>{'op': 1});
      expectBadFrame(<String, Object?>{'op': 'nope'});
      expectBadFrame(<String, Object?>{
        'op': 'hello',
        'v': 1,
        'client': 'not-an-object',
        'mode': 'cli',
        'only': null,
      });
    });

    test('hello value checks', () {
      final base = <String, Object?>{
        'v': 1,
        'op': 'hello',
        'client': <String, Object?>{'name': 'n', 'version': 'v'},
        'mode': 'cli',
        'only': null,
      };
      for (final bad in <Object?>[2, '1', null, true]) {
        expectBadFrame(<String, Object?>{...base, 'v': bad});
      }
      for (final bad in <Object?>['other', 1, null]) {
        expectBadFrame(<String, Object?>{...base, 'mode': bad});
      }
      for (final bad in <Object?>['all', '', 1, true]) {
        expectBadFrame(<String, Object?>{...base, 'only': bad});
      }
      expectBadFrame(<String, Object?>{
        ...base,
        'client': <String, Object?>{'name': 1, 'version': 'v'},
      });
      expectBadFrame(<String, Object?>{
        ...base,
        'client': <String, Object?>{'name': 'n', 'version': false},
      });
    });

    test('call/cancel/settings/ping value checks', () {
      expectBadFrame(<String, Object?>{
        'op': 'call',
        'id': 5,
        'command': 'places',
        'args': <String, Object?>{},
      });
      expectBadFrame(<String, Object?>{
        'op': 'call',
        'id': 'c',
        'command': '',
        'args': <String, Object?>{},
      });
      expectBadFrame(<String, Object?>{
        'op': 'call',
        'id': 'c',
        'command': 'places',
        'args': <Object?>[],
      });
      expectBadFrame(<String, Object?>{
        'op': 'call',
        'id': 'c',
        'command': 7,
        'args': <String, Object?>{},
      });
      expectBadFrame(<String, Object?>{'op': 'cancel', 'id': 7});
      expectBadFrame(<String, Object?>{
        'op': 'settings',
        'id': 's',
        'action': 'all',
        'args': <String, Object?>{},
      });
      expectBadFrame(<String, Object?>{
        'op': 'settings',
        'id': 's',
        'action': 'status',
        'args': 'nope',
      });
    });

    test('welcome/refused/progress/asking/result/error value checks', () {
      expectBadFrame(<String, Object?>{
        'op': 'welcome',
        'v': 2,
        'app': '1',
        'assistant': true,
        'cli': true,
      });
      expectBadFrame(<String, Object?>{
        'op': 'welcome',
        'v': 1,
        'app': '1',
        'assistant': 'yes',
        'cli': true,
      });
      expectBadFrame(<String, Object?>{
        'op': 'welcome',
        'v': 1,
        'app': '1',
        'assistant': true,
        'cli': 1,
      });
      expectBadFrame(<String, Object?>{
        'op': 'welcome',
        'v': 1,
        'app': '1',
        'assistant': true,
        'cli': true,
        'warning': 7,
      });
      expectBadFrame(<String, Object?>{
        'op': 'refused',
        'code': 1,
        'message': 'm',
      });
      expectBadFrame(<String, Object?>{
        'op': 'progress',
        'id': 'c',
        'done': -1,
        'total': null,
        'message': '',
      });
      expectBadFrame(<String, Object?>{
        'op': 'progress',
        'id': 'c',
        'done': '0',
        'total': null,
        'message': '',
      });
      expectBadFrame(<String, Object?>{
        'op': 'progress',
        'id': 'c',
        'done': 0,
        'total': -2,
        'message': '',
      });
      expectBadFrame(<String, Object?>{
        'op': 'progress',
        'id': 'c',
        'done': 0,
        'total': '10',
        'message': '',
      });
      expectBadFrame(<String, Object?>{'op': 'asking', 'id': 3});
      expectBadFrame(<String, Object?>{
        'op': 'result',
        'id': 'c',
        'data': <Object?>[],
        'truncated': false,
        'cursor': null,
      });
      expectBadFrame(<String, Object?>{
        'op': 'result',
        'id': 'c',
        'data': <String, Object?>{},
        'truncated': 'no',
        'cursor': null,
      });
      expectBadFrame(<String, Object?>{
        'op': 'result',
        'id': 'c',
        'data': <String, Object?>{},
        'truncated': false,
        'cursor': 5,
      });
      expectBadFrame(<String, Object?>{
        'op': 'error',
        'id': 1,
        'code': 'x',
        'message': 'y',
      });
      expectBadFrame(<String, Object?>{
        'op': 'error',
        'id': 'c',
        'code': 1,
        'message': 'y',
      });
      expectBadFrame(<String, Object?>{'op': 'pong', 'id': 'c'});
    });
  });
}
