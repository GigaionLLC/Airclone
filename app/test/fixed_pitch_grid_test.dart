import 'dart:math';

import 'package:airclone/src/ui/fixed_pitch_grid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _grid = FixedPitchGridDelegate(
  columnPitch: 100,
  rowPitch: 80,
  columnGap: 10,
  rowGap: 6,
);

/// Every cell looked at one by one, against the drawn rectangles.
List<int> _slowHits(FixedPitchGridGeometry g, Rect box, int count) => [
  for (var i = 0; i < count; i++)
    if (g.rectOf(i) case final cell)
      if (box.left < cell.right &&
          box.right > cell.left &&
          box.top < cell.bottom &&
          box.bottom > cell.top)
        i,
];

void main() {
  test('the pitch is fixed: width only changes the number of columns', () {
    for (final (width, columns) in [
      (0.0, 1),
      (60.0, 1),
      (199.0, 1),
      (200.0, 2),
      (299.9, 2),
      (300.0, 3),
    ]) {
      final g = _grid.geometryFor(width);
      expect(g.columns, columns, reason: '$width');
      expect(g.rectOf(columns).top, 80);
    }
    expect(
      _grid.geometryFor(200).rectOf(1),
      const Rect.fromLTWH(100, 0, 90, 74),
    );
    expect(
      _grid.geometryFor(299).rectOf(1),
      const Rect.fromLTWH(100, 0, 90, 74),
    );
    expect(_grid.geometryFor(60).cellWidth, 60, reason: 'never overflows');
  });

  test('a width of exactly n pitches does not lose a column to rounding', () {
    for (var n = 1; n < 200; n++) {
      const pitch = 109.0 * 1.15;
      const delegate = FixedPitchGridDelegate(columnPitch: pitch, rowPitch: 10);
      var width = 0.0;
      for (var i = 0; i < n; i++) {
        width += pitch;
      }
      expect(delegate.geometryFor(width).columns, n);
    }
  });

  test('indexAt is null on blank space', () {
    final g = _grid.geometryFor(350); // 3 columns, 50 left over
    expect(g.indexAt(Offset.zero, 5), 0);
    expect(g.indexAt(const Offset(89, 73), 5), 0);
    expect(g.indexAt(const Offset(95, 10), 5), isNull, reason: 'column gap');
    expect(g.indexAt(const Offset(10, 77), 5), isNull, reason: 'row gap');
    expect(g.indexAt(const Offset(320, 10), 5), isNull, reason: 'left over');
    expect(g.indexAt(const Offset(110, 90), 5), 4);
    expect(g.indexAt(const Offset(210, 90), 5), isNull, reason: 'after last');
    expect(g.indexAt(const Offset(10, -1), 5), isNull);
    expect(g.indexAt(const Offset(10, 900), 5), isNull);
    expect(g.indexAt(Offset.zero, 0), isNull);
  });

  test('a point on the line between two touching cells is in one of them', () {
    const tight = FixedPitchGridDelegate(columnPitch: 100, rowPitch: 50);
    expect(tight.geometryFor(300).indexAt(const Offset(100, 50), 9), 4);
  });

  test('the corner of every cell hits it, also with uneven pitches', () {
    // Scaled text gives pitches that do not multiply and divide back exactly.
    final random = Random(1);
    for (var i = 0; i < 200; i++) {
      final g = FixedPitchGridDelegate(
        columnPitch: 75 + 75 * random.nextDouble(),
        rowPitch: 81 + 81 * random.nextDouble(),
        columnGap: 5,
        rowGap: 4,
      ).geometryFor(300 + 900 * random.nextDouble(), rightToLeft: i.isOdd);
      for (var item = 0; item < 1000; item += 7) {
        expect(
          g.indexAt(g.rectOf(item).topLeft, 1000),
          item,
          reason: '${g.delegate.columnPitch} x ${g.delegate.rowPitch}',
        );
      }
    }
  });

  test('a box that ends exactly at the grid edge touches nothing', () {
    final g = _grid.geometryFor(300);
    expect(g.indexesIn(const Rect.fromLTRB(0, -20, 50, 0), 6), isEmpty);
    expect(g.indexesIn(const Rect.fromLTRB(-20, 0, 0, 50), 6), isEmpty);
  });

  test('a box dragged up and left, and an endless one', () {
    final g = _grid.geometryFor(300);
    expect(g.indexesIn(const Rect.fromLTRB(150, 100, 50, 20), 9), [0, 1, 3, 4]);
    expect(g.indexesIn(Rect.largest, 7), [0, 1, 2, 3, 4, 5, 6]);
    expect(
      g.indexesIn(
        const Rect.fromLTRB(
          double.negativeInfinity,
          double.negativeInfinity,
          double.infinity,
          double.infinity,
        ),
        4,
      ),
      [0, 1, 2, 3],
    );
  });

  test('random boxes match checking every drawn cell', () {
    final random = Random(3);
    for (var i = 0; i < 5000; i++) {
      final columnPitch = 20.0 + random.nextInt(100);
      final rowPitch = 20.0 + random.nextInt(60);
      final g = FixedPitchGridDelegate(
        columnPitch: columnPitch,
        rowPitch: rowPitch,
        columnGap: random.nextInt(19).toDouble(),
        rowGap: random.nextInt(19).toDouble(),
      ).geometryFor(random.nextInt(500).toDouble(), rightToLeft: i.isOdd);
      final count = random.nextInt(60);
      // Whole numbers, so that edges meet exactly often enough to matter.
      Offset point() =>
          Offset(random.nextInt(620) - 60.0, random.nextInt(700) - 60.0);
      final box = Rect.fromPoints(point(), point());
      if (box.width == 0 || box.height == 0) continue;
      expect(
        g.indexesIn(box, count),
        _slowHits(g, box, count),
        reason: '$box in ${g.columns} columns, $count items, #$i',
      );
    }
  });

  for (final direction in TextDirection.values) {
    testWidgets('is drawn where the geometry says, ${direction.name}', (
      tester,
    ) async {
      final rtl = direction == TextDirection.rtl;
      await tester.pumpWidget(
        Directionality(
          textDirection: direction,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 350,
              height: 300,
              child: GridView.builder(
                gridDelegate: _grid,
                itemCount: 1000,
                itemBuilder: (_, i) => Text('$i', key: ValueKey(i)),
              ),
            ),
          ),
        ),
      );
      final g = _grid.geometryFor(350, rightToLeft: rtl);
      for (var i = 0; i < 12; i++) {
        expect(tester.getRect(find.byKey(ValueKey(i))), g.rectOf(i));
      }
      // The first column hugs the start side; the 50 left over are at the end.
      final first = tester.getRect(find.byKey(const ValueKey(0)));
      expect(rtl ? first.right : first.left, rtl ? 350 : 0);
      expect(find.byKey(const ValueKey(200)), findsNothing, reason: 'lazy');

      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      expect(position.maxScrollExtent, g.heightOf(1000) - 300);
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      expect(
        tester.getRect(find.byKey(const ValueKey(999))),
        g.rectOf(999).translate(0, -position.pixels),
      );
      expect(find.byKey(const ValueKey(0)), findsNothing);
    });
  }

  testWidgets('an empty grid and a changed pitch lay out', (tester) async {
    Widget grid(FixedPitchGridDelegate delegate, int count) => Directionality(
      textDirection: TextDirection.ltr,
      child: GridView.builder(
        gridDelegate: delegate,
        itemCount: count,
        itemBuilder: (_, i) => SizedBox(key: ValueKey(i)),
      ),
    );
    await tester.pumpWidget(grid(_grid, 0));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(grid(_grid, 3));
    await tester.pumpWidget(
      grid(const FixedPitchGridDelegate(columnPitch: 50, rowPitch: 40), 3),
    );
    expect(
      tester.getRect(find.byKey(const ValueKey(1))),
      const Rect.fromLTWH(50, 0, 50, 40),
    );
    expect(_grid.shouldRelayout(_grid), isFalse);
  });
}
