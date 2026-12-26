import 'dart:convert';

import 'package:airclone_wire/airclone_wire.dart';
import 'package:test/test.dart';

void main() {
  group('displayName', () {
    test('uses shown when provided', () {
      expect(
        displayName('evil\u001b[31m.txt', shown: 'evilU+001B[31m.txt'),
        'evilU+001B[31m.txt',
      );
    });

    test('escapes control, bidi and invisible signs as U+XXXX', () {
      expect(displayName('a\u001bb\u0007c\u007fd'), 'aU+001BbU+0007cU+007Fd');
      expect(displayName('x\u202Ey\u2066z'), 'xU+202EyU+2066z');
      expect(displayName('a\u200Bb\ufeffc'), 'aU+200BbU+FEFFc');
      expect(displayName('line\nfeed'), 'lineU+000Afeed');
    });

    test('keeps ordinary Unicode names intact', () {
      expect(
        displayName('Caf\u00e9 \u65e5\u672c\u8a9e \ud83d\ude00'),
        'Caf\u00e9 \u65e5\u672c\u8a9e \ud83d\ude00',
      );
    });
  });

  group('encodeJsonSafe', () {
    test('escapes controls and bidi inside JSON while keeping exact value', () {
      const value = {
        'name': 'evil\u001b[31m.txt',
        'path': 'dir/\u202etxt.exe',
        'shown': 'evilU+001B[31m.txt',
      };
      final encoded = encodeJsonSafe(value);
      expect(encoded, isNot(contains('\u001b')));
      expect(encoded, isNot(contains('\u202e')));
      expect(encoded, contains(r'\u001b'));
      expect(encoded, contains(r'\u202e'));
      expect((jsonDecode(encoded) as Map)['name'], value['name']);
      expect((jsonDecode(encoded) as Map)['path'], value['path']);
    });

    test('escapes C1 controls and DEL', () {
      final encoded = encodeJsonSafe('\u009b\u007f');
      expect(encoded, r'"\u009b\u007f"');
    });

    test('stays valid JSON for lone surrogates and normal Unicode', () {
      final encoded = encodeJsonSafe('a\ud800b\ud83d\ude00');
      expect(() => jsonDecode(encoded), returnsNormally);
      expect(jsonDecode(encoded), isA<String>());
      expect(encoded, contains(r'\ud800'));
      expect(encoded, contains('\ud83d\ude00'));
    });
  });

  group('truncateChars', () {
    test('never splits a code point and respects the limit', () {
      final text = 'a' * 10 + '\ud83d\ude00' * 10;
      final truncated = truncateChars(text, 15);
      expect(truncated.length, lessThanOrEqualTo(15));
      expect(truncated.runes.every((r) => r != 0xFFFD), isTrue);
      // Decoding back through UTF-8 works: no lone surrogate.
      expect(() => utf8.encode(truncated), returnsNormally);
    });

    test('keeps short strings untouched', () {
      expect(truncateChars('short', 50), 'short');
    });
  });

  group('format helpers', () {
    test('humanBytes uses decimal units like the plan examples', () {
      expect(humanBytes(2100000), '2.1 MB');
      expect(humanBytes(56700000000), '56.7 GB');
      expect(humanBytes(4200000), '4.2 MB');
      expect(humanBytes(0), '0 B');
      expect(humanBytes(null), '-');
      expect(humanBytes(-1), '-');
    });

    test('formatDate prints YYYY-MM-DD HH:MM from ISO', () {
      expect(formatDate('2026-12-20T12:00:00Z'), '2026-12-20 12:00');
      expect(formatDate(null), '-');
    });
  });
}
