import 'package:airclone/src/state/display_name.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('shows bidi and hidden controls as visible code points', () {
    expect(displayName('bad\u202Efdp.exe'), 'bad\u27E6U+202E\u27E7fdp.exe');
    for (final code in [
      ...Iterable.generate(32),
      ...Iterable.generate(33, (i) => i + 0x7F),
      0x00AD,
      0x034F,
      0x061C,
      0x180E,
      ...Iterable.generate(5, (i) => i + 0x200B),
      ...Iterable.generate(7, (i) => i + 0x2028),
      ...Iterable.generate(16, (i) => i + 0x2060),
      0xFEFF,
    ]) {
      final hex = code.toRadixString(16).toUpperCase().padLeft(4, '0');
      expect(
        displayName('a${String.fromCharCode(code)}b'),
        'a\u27E6U+$hex\u27E7b',
      );
    }
  });

  test('preserves normal names and joiners that shape words and emoji', () {
    for (final name in [
      'Quarterly report.txt',
      '\u0645\u0644\u0641.txt',
      '\u05E7\u05D5\u05D1\u05E5.txt',
      '\u0645\u06CC\u200C\u0631\u0648\u0645.txt',
      '\u0915\u094D\u200D\u0937.txt',
      '\u{1F469}\u{1F3FD}\u200D\u{1F4BB}.png',
      '\u{1F3F3}\uFE0F\u200D\u{1F308}.png',
    ]) {
      expect(displayName(name), name);
    }
  });
}
