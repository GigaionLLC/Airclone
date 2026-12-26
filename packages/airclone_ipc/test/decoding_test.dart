import 'dart:convert';
import 'dart:typed_data';

import 'package:airclone_ipc/airclone_ipc.dart';
import 'package:airclone_ipc/src/framing.dart';
import 'package:test/test.dart';

Uint8List line(Map<String, Object?> frame) {
  final bytes = utf8.encode(jsonEncode(frame));
  final out = Uint8List(bytes.length + 1);
  out.setRange(0, bytes.length, bytes);
  out[bytes.length] = 0x0A;
  return out;
}

void main() {
  group('BridgeLineDecoder', () {
    test('splits frames at every byte boundary including multi-byte UTF-8', () {
      final frame = <String, Object?>{
        'v': 1,
        'op': 'hello',
        'client': <String, Object?>{
          'name': 'caf\u00e9 \u65e5\u672c\u8a9e \ud83d\ude42',
          'version': '1',
        },
        'mode': 'cli',
        'only': null,
      };
      final encoded = line(frame);
      for (var split = 0; split <= encoded.length; split++) {
        final decoder = BridgeLineDecoder(maxBytes: 1024 * 1024);
        final first = decoder.add(encoded.sublist(0, split));
        final second = decoder.add(encoded.sublist(split));
        final all = <Uint8List>[...first, ...second];
        expect(all, hasLength(1), reason: 'split at $split');
        expect(decodeFrameLine(all.single), frame, reason: 'split at $split');
        expect(decoder.hasPartialFrame, isFalse);
      }
    });

    test('several frames in one chunk come out in order', () {
      final decoder = BridgeLineDecoder(maxBytes: 1024 * 1024);
      final frames = <Map<String, Object?>>[
        <String, Object?>{
          'v': 1,
          'op': 'hello',
          'client': <String, Object?>{'name': 'n', 'version': 'v'},
          'mode': 'mcp',
          'only': null,
        },
        <String, Object?>{'op': 'ping'},
        <String, Object?>{'op': 'cancel', 'id': 'c1'},
        <String, Object?>{'op': 'cancel', 'id': 'c2'},
      ];
      final chunk = <int>[...frames.map((f) => line(f)).expand((b) => b)];
      final lines = decoder.add(chunk);
      expect(lines, hasLength(4));
      expect(lines.map(decodeFrameLine).toList(), frames);
      expect(decoder.hasPartialFrame, isFalse);
    });

    test('a long frame in very small parts takes no time', () {
      final decoder = BridgeLineDecoder(maxBytes: 1024 * 1024);
      final time = Stopwatch()..start();
      for (var i = 0; i < 1024 * 1024; i++) {
        decoder.add(const [0x20]);
        if (time.elapsed > const Duration(seconds: 5)) break;
      }
      expect(time.elapsed, lessThan(const Duration(seconds: 5)));
      expect(decoder.add(const [0x0A]), hasLength(1));
    });

    test('a very deep frame is read or refused, and nothing breaks', () {
      const deep = 500000;
      expect(
        () => decodeFrameLine(utf8.encode('[' * deep)),
        throwsA(isA<BridgeFrameException>()),
      );
      final frame = '{"op":"x","a":${'[' * deep}${']' * deep}}';
      expect(decodeFrameLine(utf8.encode(frame))['op'], 'x');
    });

    test('several frames split across chunks', () {
      final decoder = BridgeLineDecoder(maxBytes: 1024 * 1024);
      final one = line(<String, Object?>{'op': 'ping'});
      final two = line(<String, Object?>{'op': 'cancel', 'id': 'abcd'});
      final all = <int>[...one, ...two];
      final out = <Uint8List>[];
      out.addAll(decoder.add(all.sublist(0, 5)));
      out.addAll(decoder.add(all.sublist(5, one.length + 2)));
      out.addAll(decoder.add(all.sublist(one.length + 2)));
      expect(out.map(decodeFrameLine).toList(), <Map<String, Object?>>[
        <String, Object?>{'op': 'ping'},
        <String, Object?>{'op': 'cancel', 'id': 'abcd'},
      ]);
    });

    test('frame at exactly the limit is accepted, one byte over refused', () {
      Map<String, Object?> frameOfSize(int bytes) {
        final base = jsonEncode(<String, Object?>{
          'op': 'call',
          'id': 'c',
          'command': 'places',
          'args': <String, Object?>{'x': ''},
        });
        final padding = bytes - utf8.encode(base).length;
        return <String, Object?>{
          'op': 'call',
          'id': 'c',
          'command': 'places',
          'args': <String, Object?>{'x': 'a' * padding},
        };
      }

      const limit = 1024;
      final exact = line(frameOfSize(limit));
      expect(exact.length, limit + 1);
      final decoder = BridgeLineDecoder(maxBytes: limit);
      final lines = decoder.add(exact);
      expect(lines, hasLength(1));
      final parsed = ClientFrame.parse(decodeFrameLine(lines.single));
      expect(parsed, isA<BridgeCallFrame>());

      final over = line(frameOfSize(limit + 1));
      final decoder2 = BridgeLineDecoder(maxBytes: limit);
      expect(
        () => decoder2.add(over),
        throwsA(
          isA<BridgeFrameException>().having(
            (e) => e.code,
            'code',
            BridgeLimits.tooLargeCode,
          ),
        ),
      );

      final decoder3 = BridgeLineDecoder(maxBytes: limit);
      expect(
        () => decoder3.add(utf8.encode('a' * (limit + 1))),
        throwsA(
          isA<BridgeFrameException>().having(
            (e) => e.code,
            'code',
            BridgeLimits.tooLargeCode,
          ),
        ),
      );
    });

    test('limit is counted in UTF-8 bytes, not characters', () {
      final text = '{"op":"cancel","id":"${"\u00e9" * 10}"}';
      final bytes = utf8.encode(text);
      expect(bytes.length, greaterThan(text.length));
      final decoder = BridgeLineDecoder(maxBytes: text.length);
      expect(
        () => decoder.add(<int>[...bytes, 0x0A]),
        throwsA(isA<BridgeFrameException>()),
      );
    });
  });

  group('decodeFrameLine', () {
    test('rejects empty, invalid UTF-8, invalid JSON and non-objects', () {
      expect(
        () => decodeFrameLine(<int>[]),
        throwsA(isA<BridgeFrameException>()),
      );
      expect(
        () => decodeFrameLine(<int>[0xFF, 0xFE]),
        throwsA(isA<BridgeFrameException>()),
      );
      expect(
        () => decodeFrameLine(utf8.encode('{not json')),
        throwsA(isA<BridgeFrameException>()),
      );
      expect(
        () => decodeFrameLine(utf8.encode('[1,2]')),
        throwsA(isA<BridgeFrameException>()),
      );
      expect(
        () => decodeFrameLine(utf8.encode('"text"')),
        throwsA(isA<BridgeFrameException>()),
      );
    });

    test('accepts a JSON object with UTF-8 text', () {
      final map = decodeFrameLine(utf8.encode('{"op":"ping","note":"\u00e9"}'));
      expect(map['op'], 'ping');
      expect(map['note'], '\u00e9');
    });
  });

  group('encodeFrameLine', () {
    test('appends newline and enforces the byte limit', () {
      final small = encodeFrameLine(<String, Object?>{
        'op': 'ping',
      }, maxBytes: 100);
      expect(small.last, 0x0A);
      expect(decodeFrameLine(small.sublist(0, small.length - 1))['op'], 'ping');
      expect(
        () => encodeFrameLine(<String, Object?>{
          'op': 'call',
          'id': 'c',
          'command': 'x',
          'args': <String, Object?>{'x': 'a' * 200},
        }, maxBytes: 100),
        throwsA(
          isA<BridgeFrameException>().having(
            (e) => e.code,
            'code',
            BridgeLimits.tooLargeCode,
          ),
        ),
      );
    });

    test('rejects values that are not JSON-encodable', () {
      expect(
        () => encodeFrameLine(<String, Object?>{
          'op': 'ping',
          'bad': Object(),
        }, maxBytes: 100),
        throwsA(isA<BridgeFrameException>()),
      );
    });
  });

  group('ClientSessionValidator', () {
    Map<String, Object?> hello(String mode) => <String, Object?>{
      'v': 1,
      'op': 'hello',
      'client': <String, Object?>{'name': 'n', 'version': 'v'},
      'mode': mode,
      'only': null,
    };

    test('missing hello is an error', () {
      final validator = ClientSessionValidator();
      expect(
        () => validator.accept(<String, Object?>{'op': 'ping'}),
        throwsA(isA<BridgeFrameException>()),
      );
      expect(
        () => validator.accept(<String, Object?>{
          'op': 'call',
          'id': 'c',
          'command': 'places',
          'args': <String, Object?>{},
        }),
        throwsA(isA<BridgeFrameException>()),
      );
    });

    test('hello first, once, and settings only in cli mode', () {
      final cli = ClientSessionValidator();
      expect(cli.accept(hello('cli')), isA<BridgeHelloFrame>());
      expect(cli.helloSeen, isTrue);
      expect(cli.mode, 'cli');
      expect(
        cli.accept(<String, Object?>{
          'op': 'settings',
          'id': 's',
          'action': 'status',
          'args': <String, Object?>{},
        }),
        isA<BridgeSettingsFrame>(),
      );
      expect(
        () => cli.accept(hello('cli')),
        throwsA(isA<BridgeFrameException>()),
      );

      final mcp = ClientSessionValidator();
      mcp.accept(hello('mcp'));
      expect(
        () => mcp.accept(<String, Object?>{
          'op': 'settings',
          'id': 's',
          'action': 'status',
          'args': <String, Object?>{},
        }),
        throwsA(isA<BridgeFrameException>()),
      );
      expect(
        mcp.accept(<String, Object?>{'op': 'ping'}),
        isA<BridgePingFrame>(),
      );
    });
  });
}
