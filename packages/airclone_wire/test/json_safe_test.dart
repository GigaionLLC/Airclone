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

    test('escapes control, bidi and invisible signs as in the app', () {
      expect(
        displayName('a\u001bb\u0007c\u007fd'),
        'a\u27E6U+001B\u27E7b\u27E6U+0007\u27E7c\u27E6U+007F\u27E7d',
      );
      expect(
        displayName('x\u202Ey\u2066z'),
        'x\u27E6U+202E\u27E7y\u27E6U+2066\u27E7z',
      );
      expect(
        displayName('a\u200Bb\ufeffc'),
        'a\u27E6U+200B\u27E7b\u27E6U+FEFF\u27E7c',
      );
      expect(displayName('line\nfeed'), 'line\u27E6U+000A\u27E7feed');
    });

    test('names every sign from the app display_name list', () {
      final signs = <int>[
        for (var c = 0x0000; c <= 0x001F; c++) c,
        for (var c = 0x007F; c <= 0x009F; c++) c,
        0x00AD,
        0x034F,
        0x061C,
        0x180E,
        for (var c = 0x200B; c <= 0x200F; c++) c,
        for (var c = 0x2028; c <= 0x202E; c++) c,
        for (var c = 0x2060; c <= 0x206F; c++) c,
        0xFEFF,
      ];
      // The four the review named are all in that list.
      for (final sign in [0x2028, 0x2029, 0x180E, 0x034F]) {
        expect(signs, contains(sign));
      }
      for (final sign in signs) {
        final char = String.fromCharCode(sign);
        final hex = sign.toRadixString(16).toUpperCase().padLeft(4, '0');
        final shown = displayName('a${char}b');
        expect(shown, 'a\u27E6U+$hex\u27E7b', reason: 'display U+$hex');
        final json = encodeJsonSafe(char);
        expect(json, isNot(contains(char)), reason: 'json raw U+$hex');
        expect(
          json,
          contains('\\u${sign.toRadixString(16).padLeft(4, '0')}'),
          reason: 'json escape U+$hex',
        );
        expect(jsonDecode(json), char);
      }
    });

    test('displayText keeps newline and tab but shows other control signs', () {
      expect(
        displayText('a\u001b\t\n\u2028b'),
        'a\u27E6U+001B\u27E7\t\n\u27E6U+2028\u27E7b',
      );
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

    test('escapes C1 controls, DEL and the new separators/joiners', () {
      expect(encodeJsonSafe('\u009b\u007f'), r'"\u009b\u007f"');
      expect(
        encodeJsonSafe('\u2028\u2029\u180e\u034f'),
        r'"\u2028\u2029\u180e\u034f"',
      );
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
