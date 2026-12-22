import 'dart:math';

import 'package:airclone/src/state/list_navigation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('list', () {
    int? go(ListMove move, int? from, {int count = 10, int page = 4}) =>
        ListNavigator().move(move, current: from, count: count, pageRows: page);

    test('moves by one, by page and to the ends, and stops there', () {
      expect(go(ListMove.down, 3), 4);
      expect(go(ListMove.up, 3), 2);
      expect(go(ListMove.down, 9), 9);
      expect(go(ListMove.up, 0), 0);
      expect(go(ListMove.pageDown, 3), 7);
      expect(go(ListMove.pageDown, 8), 9);
      expect(go(ListMove.pageUp, 3), 0);
      expect(go(ListMove.home, 5), 0);
      expect(go(ListMove.end, 5), 9);
    });

    test('Left and Right are free for the tree to use', () {
      expect(go(ListMove.left, 3), 3);
      expect(go(ListMove.right, 3), 3);
    });

    test('without a current row it starts at an end', () {
      expect(go(ListMove.down, null), 0);
      expect(go(ListMove.up, null), 0);
      expect(go(ListMove.end, null), 9);
    });

    test('an empty list, a stale row and a tiny pane are safe', () {
      expect(go(ListMove.down, null, count: 0), isNull);
      expect(go(ListMove.down, 5, count: 0), isNull);
      expect(go(ListMove.up, 50), 8);
      expect(go(ListMove.pageDown, 3, page: 0), 4);
    });
  });

  group('grid', () {
    // 0 1 2 3
    // 4 5 6 7
    // 8 9
    int? go(
      ListNavigator nav,
      ListMove move,
      int? from, {
      bool rtl = false,
      int columns = 4,
    }) => nav.move(
      move,
      current: from,
      count: 10,
      columns: columns,
      pageRows: 2,
      rightToLeft: rtl,
    );

    test('Left and Right run on to the next line and stop at the ends', () {
      final nav = ListNavigator();
      expect(go(nav, ListMove.right, 3), 4);
      expect(go(nav, ListMove.left, 4), 3);
      expect(go(nav, ListMove.left, 0), 0);
      expect(go(nav, ListMove.right, 9), 9);
    });

    test('right to left swaps Left and Right only', () {
      final nav = ListNavigator();
      expect(go(nav, ListMove.left, 3, rtl: true), 4);
      expect(go(nav, ListMove.right, 4, rtl: true), 3);
      expect(go(nav, ListMove.down, 1, rtl: true), 5);
      expect(go(nav, ListMove.home, 5, rtl: true), 0);
    });

    test('the column survives a last row that is too short', () {
      final nav = ListNavigator();
      expect(go(nav, ListMove.down, 7), 9);
      expect(go(nav, ListMove.down, 9), 9);
      expect(go(nav, ListMove.up, 9), 7);
      expect(go(nav, ListMove.pageDown, 3), 9);
      expect(go(nav, ListMove.pageUp, 9), 3);
    });

    test('a click in between forgets the column', () {
      final nav = ListNavigator();
      expect(go(nav, ListMove.down, 7), 9);
      expect(go(nav, ListMove.up, 8), 4);
    });

    test('a resized window forgets the column', () {
      final nav = ListNavigator();
      expect(go(nav, ListMove.down, 7), 9);
      // Now 0 1 2 / 3 4 5 / 6 7 8 / 9: row 9 is under row 6.
      expect(go(nav, ListMove.up, 9, columns: 3), 6);
    });

    test('a refresh that fills the last row forgets the column', () {
      final nav = ListNavigator();
      expect(go(nav, ListMove.down, 7), 9);
      // Row 9 now has a full line around it: straight down is 13, not 15.
      expect(nav.move(ListMove.down, current: 9, count: 20, columns: 4), 13);
    });

    test('Left and Right still work in one column', () {
      expect(go(ListNavigator(), ListMove.right, 3, columns: 1), 4);
    });
  });

  test('random moves match walking a drawn grid', () {
    for (var seed = 0; seed < 300; seed++) {
      final random = Random(seed);
      final count = 1 + random.nextInt(30);
      final columns = 1 + random.nextInt(7);
      final page = 1 + random.nextInt(4);
      final rtl = random.nextBool();
      // The grid as drawn, one list per line.
      final lines = <List<int>>[];
      for (var i = 0; i < count; i++) {
        if (i % columns == 0) lines.add([]);
        lines.last.add(i);
      }
      final nav = ListNavigator();
      var line = 0;
      var column = 0; // The one travelled in, not always the one stood on.
      int at() => lines[line][min(column, lines[line].length - 1)];
      for (var step = 0; step < 100; step++) {
        if (random.nextInt(10) == 0) {
          line = random.nextInt(lines.length);
          column = random.nextInt(lines[line].length);
          // A click on the row the keyboard is on is not a move.
          nav.move(
            ListMove.home,
            current: null,
            count: count,
            columns: columns,
          );
        }
        final move = ListMove.values[random.nextInt(ListMove.values.length)];
        final got = nav.move(
          move,
          current: at(),
          count: count,
          columns: columns,
          pageRows: page,
          rightToLeft: rtl,
        );
        void walkTo(int index) {
          line = lines.indexWhere((l) => l.contains(index));
          column = lines[line].indexOf(index);
        }

        void walkLines(int by) {
          final way = by.sign;
          for (var i = 0; i < by.abs(); i++) {
            if (line + way >= 0 && line + way < lines.length) line += way;
          }
        }

        switch (move) {
          case ListMove.up:
            walkLines(-1);
          case ListMove.down:
            walkLines(1);
          case ListMove.pageUp:
            walkLines(-page);
          case ListMove.pageDown:
            walkLines(page);
          case ListMove.home:
            walkTo(0);
          case ListMove.end:
            walkTo(count - 1);
          case ListMove.left:
            walkTo(rtl ? min(at() + 1, count - 1) : max(at() - 1, 0));
          case ListMove.right:
            walkTo(rtl ? max(at() - 1, 0) : min(at() + 1, count - 1));
        }
        expect(got, at(), reason: 'seed $seed, step $step, $move');
      }
    }
  });
}
