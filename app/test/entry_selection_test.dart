import 'dart:math';

import 'package:airclone/src/state/entry_selection.dart';
import 'package:flutter_test/flutter_test.dart';

/// Full paths, as the tree and search results use: the same leaf name twice.
const _order = ['a', 'a/x', 'a/y', 'b', 'b/x', 'c.txt'];

/// The slow and obvious version, for the random test: one flag per row.
class _Model {
  _Model(this.rows);
  List<String> rows;
  Set<String> on = {};
  String? anchor;
  String? focus;

  void only(String id) {
    on = {id};
    anchor = focus = id;
  }

  void flip(String id) {
    on.contains(id) ? on.remove(id) : on.add(id);
    anchor = focus = id;
  }

  void range(String id, {required bool add}) {
    final start = rows.contains(anchor)
        ? anchor!
        : rows.contains(focus)
        ? focus!
        : id;
    if (!add) on = {};
    var inside = false;
    for (final row in rows) {
      final edge = row == start || row == id;
      if (edge || inside) on.add(row);
      if (edge && start != id) inside = !inside;
    }
    anchor = start;
    focus = id;
  }

  void refresh(List<String> next) {
    if (!next.contains(focus) && focus != null) {
      final at = rows.indexOf(focus!);
      final after = rows.skip(at + 1).where(next.contains);
      final before = rows.take(at).where(next.contains);
      focus = after.isNotEmpty
          ? after.first
          : before.isNotEmpty
          ? before.last
          : null;
    }
    on = {
      for (final id in on)
        if (next.contains(id)) id,
    };
    if (!next.contains(anchor)) anchor = null;
    rows = next;
  }
}

void main() {
  group('click', () {
    test('selects only that row', () {
      final s = EntrySelection(selected: ['a', 'b']).click(_order, 'a/x');
      expect(s.selected, {'a/x'});
      expect((s.anchor, s.focus), ('a/x', 'a/x'));
    });

    test('toggle adds, then removes, and moves the anchor', () {
      var s = EntrySelection.only('a').click(_order, 'b', toggle: true);
      expect(s.selected, {'a', 'b'});
      expect(s.anchor, 'b');
      s = s.click(_order, 'a', toggle: true);
      expect(s.selected, {'b'});
      expect((s.anchor, s.focus), ('a', 'a'));
    });

    test('extend keeps its anchor, so a range turns around', () {
      var s = EntrySelection.only('a/y').click(_order, 'b/x', extend: true);
      expect(s.selected, {'a/y', 'b', 'b/x'});
      s = s.click(_order, 'a/x', extend: true);
      expect(s.selected, {'a/x', 'a/y'});
      expect((s.anchor, s.focus), ('a/y', 'a/x'));
    });

    test('toggle and extend add the range to what was there', () {
      final s = EntrySelection.only('a')
          .click(_order, 'b', toggle: true)
          .click(_order, 'c.txt', toggle: true, extend: true);
      expect(s.selected, {'a', 'b', 'b/x', 'c.txt'});
    });

    test('extend without an anchor is one row', () {
      final s = EntrySelection.empty.click(_order, 'b', extend: true);
      expect(s, EntrySelection.only('b'));
    });

    test('an anchor that is hidden now does not wipe an added range', () {
      final s = EntrySelection(
        selected: ['a'],
        anchor: 'gone',
      ).click(_order, 'b', toggle: true, extend: true);
      expect(s.selected, {'a', 'b'});
    });

    test('extend onto a row that just vanished changes nothing', () {
      final s = EntrySelection.only('a');
      expect(s.click(_order, 'gone', extend: true), same(s));
    });

    test('no click or move can select a row that is not in the list', () {
      final s = EntrySelection.only('a');
      expect(s.click(_order, 'gone'), same(s));
      expect(s.click(_order, 'gone', toggle: true), same(s));
      expect(s.moveTo(_order, 'gone'), same(s));
      expect(s.moveTo(_order, 'gone', keep: true), same(s));
    });
  });

  group('keyboard', () {
    test('a plain move selects', () {
      final s = EntrySelection.only('a').moveTo(_order, 'b');
      expect(s, EntrySelection.only('b'));
    });

    test('keep moves only the focus, then toggleFocused picks', () {
      var s = EntrySelection.only('a').moveTo(_order, 'b', keep: true);
      expect(s.selected, {'a'});
      expect((s.anchor, s.focus), ('a', 'b'));
      s = s.toggleFocused();
      expect(s.selected, {'a', 'b'});
      expect(s.toggleFocused().selected, {'a'});
    });

    test('selectFocused never deselects', () {
      final s = EntrySelection.only('a');
      expect(s.selectFocused(), same(s));
      expect(s.moveTo(_order, 'b', keep: true).selectFocused().selected, {
        'a',
        'b',
      });
      expect(EntrySelection.empty.selectFocused().isEmpty, isTrue);
      expect(EntrySelection.empty.toggleFocused().isEmpty, isTrue);
    });
  });

  test('a menu keeps a selection that holds the row, else takes the row', () {
    final two = EntrySelection(selected: ['a', 'b'], anchor: 'a', focus: 'a');
    expect(two.forMenu('b').selected, {'a', 'b'});
    expect(two.forMenu('b').focus, 'b');
    expect(two.forMenu('c.txt'), EntrySelection.only('c.txt'));
  });

  test('selectAll and clear leave the keyboard where it was', () {
    final all = EntrySelection.only('b').selectAll(_order);
    expect(all.selected, _order.toSet());
    expect((all.anchor, all.focus), ('b', 'b'));
    expect(all.clear().isEmpty, isTrue);
    expect(all.clear().focus, 'b');
    expect(EntrySelection.empty.selectAll(_order).focus, 'a');
    expect(EntrySelection.only('b').selectAll([]), EntrySelection.empty);
  });

  group('box', () {
    final start = EntrySelection(selected: ['a', 'b'], anchor: 'b', focus: 'b');

    test('replace, add and toggle work from the start of the drag', () {
      const touched = ['a/y', 'b'];
      expect(start.box(touched).selected, {'a/y', 'b'});
      expect(start.box(touched, mode: BoxMode.add).selected, {'a', 'a/y', 'b'});
      expect(start.box(touched, mode: BoxMode.toggle).selected, {'a', 'a/y'});
    });

    test('a box that shrinks to nothing restores add and toggle', () {
      expect(start.box([], mode: BoxMode.add), start);
      expect(start.box([], mode: BoxMode.toggle), start);
      expect(start.box([]).isEmpty, isTrue);
    });

    test('the keyboard follows into the box only when its row is out', () {
      expect(start.box(['a/y', 'b']).focus, 'b');
      expect(start.box(['a/x', 'a/y']).focus, 'a/x');
      expect(start.box(['a/x', 'a/y']).anchor, 'a/x');
    });
  });

  group('retain', () {
    test('keeps survivors and never selects something new', () {
      final s = EntrySelection(
        selected: ['a', 'b'],
        anchor: 'a',
        focus: 'b',
      ).retain(['b', 'new']);
      expect(s, EntrySelection(selected: ['b'], focus: 'b'));
    });

    test('a lost focus goes to the next row, else the one before', () {
      final s = EntrySelection.only('b');
      expect(s.retain(['a', 'c.txt'], previous: _order).focus, 'c.txt');
      expect(s.retain(['a', 'a/x'], previous: _order).focus, 'a/x');
      expect(s.retain([], previous: _order), EntrySelection.empty);
      expect(s.retain(['a']).focus, isNull);
      expect(s.retain(['a'], previous: _order).selected, isEmpty);
    });

    test('neighborOf picks the row to select after a delete', () {
      final left = {'a', 'a/x', 'c.txt'};
      expect(
        EntrySelection.neighborOf(_order, {'a/y', 'b', 'b/x'}, left),
        'c.txt',
      );
      expect(EntrySelection.neighborOf(_order, {'c.txt'}, left), 'a/x');
      expect(EntrySelection.neighborOf(_order, {'nope'}, left), isNull);
    });
  });

  test('the selected set cannot be changed from outside', () {
    final source = {'a'};
    final s = EntrySelection(selected: source);
    source.add('b');
    expect(s.selected, {'a'});
    expect(() => s.selected.add('b'), throwsUnsupportedError);
    final toggled = s.click(_order, 'b', toggle: true);
    expect(() => toggled.selected.clear(), throwsUnsupportedError);
  });

  test('random clicks, keys, boxes and refreshes match a simple model', () {
    for (var seed = 0; seed < 200; seed++) {
      final random = Random(seed);
      var nextId = 0;
      List<String> fresh(int n) => [
        for (var i = 0; i < n; i++) 'dir${i % 3}/${nextId++}',
      ];
      final model = _Model(fresh(1 + random.nextInt(12)));
      var s = EntrySelection.empty;
      for (var step = 0; step < 80; step++) {
        final rows = model.rows;
        final op = rows.isEmpty ? 8 : random.nextInt(9);
        final id = rows.isEmpty ? '' : rows[random.nextInt(rows.length)];
        switch (op) {
          case 0:
            s = s.click(rows, id);
            model.only(id);
          case 1:
            s = s.click(rows, id, toggle: true);
            model.flip(id);
          case 2:
            s = s.click(rows, id, extend: true);
            model.range(id, add: false);
          case 3:
            s = s.moveTo(rows, id, extend: true, keep: true);
            model.range(id, add: true);
          case 4:
            s = s.moveTo(rows, id, keep: true);
            model.focus = id;
          case 5:
            s = s.selectAll(rows);
            model.on = rows.toSet();
            if (!rows.contains(model.anchor)) model.anchor = rows.first;
            if (!rows.contains(model.focus)) model.focus = rows.first;
          case 6:
            s = s.clear();
            model.on = {};
          case 7:
            // A drag: several boxes, all applied to the same start.
            final mode = BoxMode.values[random.nextInt(3)];
            final before = s;
            var touched = <String>[];
            for (var move = 0; move < 3; move++) {
              final from = random.nextInt(rows.length);
              touched = rows.sublist(
                from,
                from + random.nextInt(rows.length - from + 1),
              );
              s = before.box(touched, mode: mode);
            }
            model.on = {
              for (final row in rows)
                if (switch (mode) {
                  BoxMode.replace => touched.contains(row),
                  BoxMode.add => before.contains(row) || touched.contains(row),
                  BoxMode.toggle =>
                    before.contains(row) != touched.contains(row),
                })
                  row,
            };
            final hit = touched.where(model.on.contains).firstOrNull;
            if (!model.on.contains(model.anchor)) {
              model.anchor = hit ?? model.anchor;
            }
            if (!model.on.contains(model.focus)) {
              model.focus = hit ?? model.focus;
            }
          case 8:
            final next = [
              ...rows.where((_) => random.nextInt(4) > 0),
              ...fresh(random.nextInt(4)),
            ]..shuffle(random);
            s = s.retain(next, previous: rows);
            model.refresh(next);
        }
        final why = 'seed $seed, step $step, op $op';
        expect(s.selected, model.on, reason: why);
        expect(s.anchor, model.anchor, reason: why);
        expect(s.focus, model.focus, reason: why);
        expect(model.rows, containsAll(s.selected), reason: why);
      }
    }
  });
}
