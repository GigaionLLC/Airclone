import 'dart:math';

import 'package:airclone/src/state/text_fold.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Written as escapes: an editor that normalised this file would otherwise
  // turn both sides into the same characters and prove nothing.
  test('composed and decomposed spellings fold alike', () {
    const pairs = {
      '\u00C9': 'E\u0301', // É
      '\u00FC': 'u\u0308', // ü
      '\u1EC7': 'e\u0323\u0302', // ệ
      '\u03AC': '\u03B1\u0301', // ά
      '\u0439': '\u0438\u0306', // й
      '\u304C': '\u304B\u3099', // が
      '\u30D1': '\u30CF\u309A', // パ
      '\uAC00': '\u1100\u1161', // 가
      '\uAC01': '\u1100\u1161\u11A8', // 각
      '\uD7A3': '\u1112\u1175\u11C2', // the last syllable
    };
    pairs.forEach((composed, decomposed) {
      expect(foldName(composed), foldName(decomposed), reason: composed);
    });
  });

  test('letters without their accent or stroke', () {
    expect(foldName('CR\u00C8ME Br\u00FBl\u00E9e'), 'creme brulee');
    expect(
      foldName('Stra\u00DFe \u0141\u00F3d\u017A \u00D8'),
      'strasse lodz o',
    );
    expect(foldName('\u0130stanbul'), 'istanbul');
    expect(
      foldName('\u03A3\u03AF\u03C3\u03C5\u03C6\u03BF\u03C2'),
      '\u03C3\u03B9\u03C3\u03C5\u03C6\u03BF\u03C3',
    );
  });

  test('kana voicing, emoji and other scripts are left alone', () {
    expect(foldName('\u304C'), isNot(foldName('\u304B')));
    expect(foldName('\u{1F600}'), '\u{1F600}');
    expect(foldName('\u6587\u4EF6'), '\u6587\u4EF6');
  });

  test('folding twice changes nothing', () {
    for (var unit = 0; unit < 0xD800; unit++) {
      final once = foldName(String.fromCharCode(unit));
      expect(foldName(once), once, reason: unit.toRadixString(16));
    }
  });

  test('foldedStartsWith is the plain test, only quicker', () {
    const letters = [
      'a',
      'A',
      'b',
      '\u00E1',
      'a\u0301',
      '\u00DF',
      's',
      '\u304C',
      '\uAC01',
      '\u{1F600}',
      '\u{10400}', // a capital outside the basic plane
      '\uD83D', // half a pair
    ];
    final random = Random(7);
    String word(int most) => [
      for (var i = 0; i < random.nextInt(most); i++)
        letters[random.nextInt(letters.length)],
    ].join();
    for (var i = 0; i < 20000; i++) {
      final name = word(6);
      final prefix = foldName(word(4));
      expect(
        foldedStartsWith(name, prefix),
        foldName(name).startsWith(prefix),
        reason: '"$name" / "$prefix"',
      );
    }
  });

  test('foldedStartsWith does not read past the letters it needs', () {
    // Asked about every row on every key, so a folder of Japanese or accented
    // names must not have each name folded to its end.
    final name = '\u00E9' * 1000000;
    final watch = Stopwatch()..start();
    for (var i = 0; i < 200; i++) {
      expect(foldedStartsWith(name, 'q'), isFalse);
      expect(foldedStartsWith(name, 'ee'), isTrue);
    }
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });
}
