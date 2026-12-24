import 'package:airclone/src/ui/layout_kit/sides_fit.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Of a mouse and of a finger, as the Windows Style has them.
const _mouse = (head: 32.0, titles: 32.0, row: 32.0);
const _finger = (head: 48.0, titles: 0.0, row: 56.0);

SidesFit _fit(
  double w,
  double h, {
  double text = 1,
  bool touch = false,
  bool split = false,
  bool tv = false,
  double spare = 0,
  (bool, bool) consoles = (false, false),
  SidesFit? last,
}) => sidesFit(
  area: Size(w, h),
  textScale: text,
  touch: touch,
  tv: tv,
  split: split,
  heights: touch ? _finger : _mouse,
  spareWidth: spare,
  consoleA: consoles.$1,
  consoleB: consoles.$2,
  last: last,
);

void main() {
  const beside = SidesFit.beside;
  const stacked = SidesFit.stacked;
  const oneAtATime = SidesFit.oneAtATime;
  const no = SidesFit.no;

  test('beside each other as soon as both have room', () {
    expect(_fit(561, 200), beside);
    expect(_fit(560, 200), no);
    expect(_fit(601, 200, touch: true), beside);
    expect(_fit(600, 200, touch: true), no);
  });

  test('large text needs more: 420 and 450 a side at twice the size', () {
    expect(_fit(701, 300, text: 1.5), beside);
    expect(_fit(700, 300, text: 1.5), no);
    expect(_fit(841, 300, text: 2), beside);
    expect(_fit(840, 300, text: 2), no);
    expect(_fit(901, 300, text: 2, touch: true), beside);
    expect(_fit(900, 300, text: 2, touch: true), no);
  });

  test('narrow and high enough: one above the other', () {
    // Twice a head, the titles of the columns and three rows, and the line.
    const least = 2 * (32 + 32 + 3 * 32.0) + 1;
    expect(_fit(400, least), stacked);
    expect(_fit(400, least - 1), no);
    const phone = 2 * (48 + 3 * 56.0) + 1;
    expect(_fit(360, phone, touch: true), stacked);
    expect(_fit(360, phone - 1, touch: true), no);
  });

  test('a console needs its own room below the files', () {
    expect(_fit(400, 480), stacked);
    expect(_fit(400, 480, consoles: (true, false)), no);
    expect(_fit(400, 481, consoles: (true, false)), stacked);
    expect(_fit(400, 641, consoles: (true, true)), stacked);
    expect(_fit(400, 640, consoles: (true, true)), no);
    expect(_fit(400, 640, consoles: (true, true), text: 2), no);
  });

  test('room that runs out while split leaves one side at a time', () {
    expect(_fit(400, 200, split: true), oneAtATime);
    expect(_fit(400, 200), no);
  });

  test('a television has one at a time', () {
    expect(_fit(960, 540, tv: true), oneAtATime);
    expect(_fit(1920, 1080, tv: true, split: true), oneAtATime);
  });

  test('what the panes beside can give up counts', () {
    expect(_fit(400, 200, spare: 161), beside);
    expect(_fit(400, 200, spare: 160), no);
  });

  test('an edge trembling around a limit changes it once', () {
    for (final (least, height, below) in [
      (561.0, 200.0, oneAtATime),
      (561.0, 800.0, stacked),
    ]) {
      final seen = <SidesFit>[];
      SidesFit? last;
      for (final by in [40, 2, -1, 1, -2, 10, 23, 24, 1]) {
        last = _fit(least + by, height, split: true, last: last);
        if (seen.isEmpty || seen.last != last) seen.add(last);
      }
      expect(seen, [beside, below, beside]);
    }
    // One that gets lower too.
    final seen = <SidesFit>[];
    SidesFit? last;
    for (final by in [40, 2, -1, 1, -2, 10, 23, 24, 1]) {
      last = _fit(400, 321 + by.toDouble(), split: true, last: last);
      if (seen.isEmpty || seen.last != last) seen.add(last);
    }
    expect(seen, [stacked, oneAtATime, stacked]);
  });

  test('stacking when it gets narrow does not wait', () {
    expect(_fit(560, 321, split: true, last: beside), stacked);
  });
}
