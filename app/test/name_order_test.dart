import 'dart:math';

import 'package:airclone/src/state/name_order.dart';
import 'package:airclone/src/state/text_fold.dart';
import 'package:flutter_test/flutter_test.dart';

/// The rules written out the slow way: split into numbers and characters,
/// compare numbers as numbers, then fall back to the exact name.
int _reference(String a, String b) {
  // (class, value): 0 punctuation, 1 number, 2 letter.
  List<(int, BigInt)> parts(String name) => [
    for (final m in RegExp('[0-9]+|[^0-9]').allMatches(foldName(name)))
      if (m[0]!.codeUnitAt(0) case final unit)
        if (unit >= 0x30 && unit <= 0x39)
          (1, BigInt.parse(m[0]!))
        else
          (
            RegExp(r'[a-z\u00E0-\uFFFF]').hasMatch(m[0]!) &&
                    !'\u2013\u201C\u3001'.contains(m[0]!)
                ? 2
                : 0,
            BigInt.from(unit),
          ),
  ];
  final x = parts(a);
  final y = parts(b);
  for (var i = 0; i < min(x.length, y.length); i++) {
    if (x[i].$1 != y[i].$1) return x[i].$1.compareTo(y[i].$1);
    final byValue = x[i].$2.compareTo(y[i].$2);
    if (byValue != 0) return byValue;
  }
  if (x.length != y.length) return x.length.compareTo(y.length);
  return a.compareTo(b);
}

List<String> _sorted(List<String> names) => sortedByName(names, (n) => n);

void main() {
  test('numbers count as numbers', () {
    expect(_sorted(['p10', 'p9', 'p1', 'P2', 'p', 'p100', 'p2b', 'p2a']), [
      'p',
      'p1',
      'P2',
      'p2a',
      'p2b',
      'p9',
      'p10',
      'p100',
    ]);
    expect(_sorted(['v1.10', 'v1.9', 'v1.2.3']), ['v1.2.3', 'v1.9', 'v1.10']);
  });

  test('punctuation, then numbers, then letters', () {
    expect(
      _sorted([
        'b',
        '~x',
        '1',
        '\u00E9',
        '_a',
        'z',
        '\u2013x',
        '[a]',
        '\u0436',
      ]),
      ['[a]', '_a', '~x', '\u2013x', '1', 'b', '\u00E9', 'z', '\u0436'],
    );
  });

  test('case and accents only break ties', () {
    expect(_sorted(['b', 'B', '\u00E1 2', 'A 1', 'a 3', 'a']), [
      'a',
      'A 1',
      '\u00E1 2',
      'a 3',
      'B',
      'b',
    ]);
    // The two spellings of the same accented letter stay side by side.
    expect(_sorted(['ef', '\u00E9d', 'e\u0301e', 'ec']), [
      'ec',
      '\u00E9d',
      'e\u0301e',
      'ef',
    ]);
  });

  test('leading zeros are a tie, broken the same way every time', () {
    expect(_sorted(['7', '007', '07', '8', '6', '0', '00']), [
      '0',
      '00',
      '6',
      '007',
      '07',
      '7',
      '8',
    ]);
  });

  test('only identical names are equal', () {
    expect(compareNames('a', 'a'), 0);
    for (final (a, b) in [('a', 'A'), ('7', '07'), ('e', '\u00E9')]) {
      expect(compareNames(a, b), isNot(0));
      expect(compareNames(a, b).sign, -compareNames(b, a).sign);
    }
    expect(NameKey('a'), NameKey('a'));
    expect(NameKey('a'), isNot(NameKey('A')));
  });

  test('huge digit runs compare by value', () {
    // Around the length where the key changes its encoding, and well past any
    // integer type.
    for (final n in [18, 19, 20, 400, 32766, 32767, 32768, 200000]) {
      final small = 'x${'9' * n}';
      final big = 'x1${'0' * n}';
      expect(compareNames(small, big), lessThan(0), reason: '$n digits');
      expect(compareNames('$small.a', '$small.b'), lessThan(0));
      expect(compareNames('${small}z', big), lessThan(0));
      expect(compareNames('x${'0' * n}5', 'x6'), lessThan(0));
    }
  });

  test('entries with the same name keep their order', () {
    final items = [for (var i = 0; i < 200; i++) (i.isEven ? 'b' : 'a', i)];
    final sorted = sortedByName(items, (e) => e.$1);
    expect(sorted.map((e) => e.$2), [
      for (var i = 1; i < 200; i += 2) i,
      for (var i = 0; i < 200; i += 2) i,
    ]);
  });

  test(
    'random names match the written-out rules, whatever order they come',
    () {
      const pieces = [
        ...['a', 'A', 'b', 'z', '\u00E9', 'e', 'e\u0301', '\u00DF', '\u0436'],
        ...['0', '1', '9', '10', '007', '12345678901234567890123'],
        ...[' ', '_', '-', '.', '(', '~', ':', '\u2013', '\u201C', '\u3001'],
      ];
      for (var seed = 0; seed < 150; seed++) {
        final random = Random(seed);
        final names = [
          for (var i = 0; i < 40; i++)
            [
              for (var j = 0; j < random.nextInt(6); j++)
                pieces[random.nextInt(pieces.length)],
            ].join(),
        ];
        for (final a in names) {
          for (final b in names) {
            final got = compareNames(a, b).sign;
            expect(got, _reference(a, b).sign, reason: '"$a" and "$b"');
          }
        }
        final sorted = _sorted(names);
        for (var i = 0; i < sorted.length; i++) {
          for (var j = i; j < sorted.length; j++) {
            expect(compareNames(sorted[i], sorted[j]), lessThanOrEqualTo(0));
          }
        }
        expect(_sorted([...names]..shuffle(random)), sorted);
      }
    },
  );

  test('100,000 names sort quickly', () {
    final random = Random(1);
    final names = [
      for (var i = 0; i < 100000; i++)
        switch (i % 4) {
          0 => 'IMG_${random.nextInt(1000000)}.JPG',
          1 => 'Holiday 2024 (${random.nextInt(9999)}) copy.png',
          2 => 'R\u00E9sum\u00E9 ${random.nextInt(9999)} final.docx',
          _ => '2024-0${1 + random.nextInt(9)}-${random.nextInt(31)} notes.txt',
        },
    ];
    final watch = Stopwatch()..start();
    final sorted = _sorted(names);
    watch.stop();
    // ignore: avoid_print
    print('sorted ${sorted.length} names in ${watch.elapsedMilliseconds} ms');
    // Far above what it takes, for a busy test machine: this is here to catch
    // work that grows with the square of the folder.
    expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
  });
}
