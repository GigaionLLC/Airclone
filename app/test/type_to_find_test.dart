import 'dart:math';

import 'package:airclone/src/state/text_fold.dart';
import 'package:airclone/src/state/type_to_find.dart';
import 'package:flutter_test/flutter_test.dart';

/// A list with a keyboard position, driven the way the UI will do it.
class _List {
  _List(this.names, {this.current});

  final List<String?> names;
  int? current;
  Duration now = Duration.zero;
  late final find = TypeToFind(clock: () => now);

  TypeToFindResult? key(String character) => _follow(
    find.type(
      character,
      count: names.length,
      nameAt: (i) => names[i],
      current: current,
    ),
  );

  TypeToFindResult? backspace() => _follow(
    find.backspace(
      count: names.length,
      nameAt: (i) => names[i],
      current: current,
    ),
  );

  TypeToFindResult? _follow(TypeToFindResult? result) {
    current = result?.index ?? current;
    return result;
  }

  void wait(int ms) => now += Duration(milliseconds: ms);
}

void main() {
  test('letters build a prefix and stay on a row that still fits', () {
    final list = _List(['alpha', 'bar', 'baz', 'bike'], current: 0);
    expect(list.key('b')!.index, 1);
    expect(list.key('a')!.index, 1);
    expect(list.key('z')!.index, 2);
    expect(list.find.prefix, 'baz');
  });

  test('a new prefix starts after the current row and wraps', () {
    final list = _List(['bar', 'baz', 'cat'], current: 0);
    expect(list.key('b')!.index, 1);
    list.wait(1000);
    expect(list.key('b')!.index, 0);
    list.wait(1000);
    expect(list.key('c')!.index, 2);
    list.wait(1000);
    expect(list.key('c')!.index, 2, reason: 'the only match finds itself');
  });

  test('with no current row it starts at the top', () {
    expect(_List(['bar', 'baz']).key('b')!.index, 0);
    expect(_List(['bar', 'baz'], current: 99).key('b')!.index, 0);
  });

  test('the same letter again steps through its names', () {
    final list = _List(['Ab', 'x', 'ác', 'Aa', 'z'], current: 4);
    expect([for (var i = 0; i < 4; i++) list.key('a')!.index], [0, 2, 3, 0]);
  });

  test('a doubled letter followed by another is a prefix again', () {
    final list = _List(['aab', 'ab', 'ac'], current: 2);
    expect(list.key('a')!.index, 0);
    expect(list.key('a')!.index, 1);
    expect(list.key('b')!.index, 0);
  });

  test('a miss keeps the prefix and says there is no match', () {
    final list = _List(['bar', 'baz'], current: 1);
    list.key('b');
    final miss = list.key('q')!;
    expect((miss.prefix, miss.index), ('bq', null));
    expect(list.key('x')!.index, isNull);
  });

  test('the timeout runs from the last key', () {
    final list = _List(['abc', 'c'], current: 1);
    list.key('a');
    list.wait(999);
    list.key('b');
    list.wait(999);
    expect(list.find.isActive, isTrue);
    expect(list.key('c')!.prefix, 'abc');
    list.wait(1000);
    expect(list.find.isActive, isFalse);
    expect(list.find.prefix, '');
    expect(list.key('c')!.prefix, 'c');
  });

  test('case and accents do not matter, composed or not', () {
    const composed = '\u00C9t\u00E9'; // Été
    const decomposed = 'E\u0301te\u0301';
    for (final name in [composed, decomposed]) {
      for (final typed in ['ete', '\u00E9t\u00C9']) {
        final list = _List(['x', name], current: 0);
        for (final c in typed.split('')) {
          expect(list.key(c)!.index, 1, reason: '$name / $typed');
        }
      }
    }
  });

  test('Space belongs to a prefix but never starts one', () {
    final list = _List([' x', 'my file', 'myth'], current: 0);
    expect(list.key(' '), isNull);
    expect(list.find.isActive, isFalse);
    list
      ..key('m')
      ..key('y');
    expect(list.key(' ')!.index, 1);
  });

  test('Backspace takes back one character, then is free again', () {
    final list = _List(['bar', '😀x', 'baz'], current: 0);
    expect(list.backspace(), isNull);
    expect(list.key('😀')!.index, 1);
    expect(list.backspace()!.prefix, '');
    expect(list.backspace(), isNull);
    list
      ..key('b')
      ..key('a')
      ..key('q');
    expect(list.backspace()!.prefix, 'ba');
    list.wait(1000);
    expect(list.backspace(), isNull);
  });

  test('control characters, lone accents and empty lists are not taken', () {
    final list = _List(['a']);
    for (final c in ['\n', '\t', '\u001B', '\u007F', '\b', '', '\u0301']) {
      expect(list.key(c), isNull, reason: c.codeUnits.toString());
    }
    expect(_List([]).key('a'), isNull);
    expect(_List([null, null]).key('a')!.index, isNull);
  });

  test('headings are skipped', () {
    expect(_List([null, 'x', null, 'a'], current: 1).key('a')!.index, 3);
  });

  test('a held key does not grow the prefix forever', () {
    final list = _List(['a']);
    for (var i = 0; i < 1000; i++) {
      list.key(i.isEven ? 'a' : 'b');
    }
    expect(list.find.prefix.length, TypeToFind.maxCharacters);
  });

  test('the default clock runs', () {
    final find = TypeToFind(timeout: const Duration(hours: 1));
    expect(find.type('a', count: 1, nameAt: (_) => 'a')!.index, 0);
    expect(find.isActive, isTrue);
  });

  test('random typing matches a simple model', () {
    const letters = ['a', 'B', '\u00E1', '\u00DF', 's', '1', ' '];
    for (var seed = 0; seed < 300; seed++) {
      final random = Random(seed);
      String word() => [
        for (var i = 0; i < 1 + random.nextInt(4); i++)
          letters[random.nextInt(letters.length)],
      ].join();
      final list = _List([
        for (var i = 0; i < 1 + random.nextInt(15); i++) word(),
      ]);
      var typed = <String>[];
      for (var step = 0; step < 60; step++) {
        if (random.nextInt(5) == 0) {
          list.wait(1000);
          typed = [];
        }
        final before = list.current;
        final c = letters[random.nextInt(letters.length)];
        final got = list.key(c);
        if (typed.isEmpty && c == ' ') {
          expect(got, isNull);
          continue;
        }
        typed.add(c);
        final folded = typed.map(foldName).toList();
        final repeated = folded.toSet().length == 1;
        final wanted = repeated ? folded.first : folded.join();
        // All rows in the order they are tried, first fit wins.
        final n = list.names.length;
        final first = before == null ? 0 : before + (repeated ? 1 : 0);
        final fits = [
          for (var i = first; i < first + n; i++) i % n,
        ].where((i) => foldName(list.names[i]!).startsWith(wanted));
        expect(
          got!.index,
          fits.firstOrNull,
          reason: 'seed $seed, step $step, $typed in ${list.names}',
        );
      }
    }
  });
}
