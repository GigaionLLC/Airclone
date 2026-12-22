import 'dart:io';

import 'package:airclone/src/ui/layout_kit/box_select.dart';
import 'package:airclone/src/ui/layout_kit/item_layout.dart';
import 'package:airclone/src/ui/layout_kit/menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the kit knows no layout', () {
    for (final f in Directory('lib/src/ui/layout_kit').listSync()) {
      final text = (f as File).readAsStringSync();
      expect(
        RegExp(r"import '[^']*(explorer/|mac/|linux/|fluentui)").hasMatch(text),
        isFalse,
        reason: f.path,
      );
    }
  });

  testWidgets('a menu takes the look it is given', (t) async {
    final page = GlobalKey();
    await t.pumpWidget(MaterialApp(home: SizedBox.expand(key: page)));
    var chosen = 0;
    showKitMenu(
      page.currentContext!,
      const Offset(100, 100),
      [
        KitMenuItem(label: 'Open', onSelected: () => chosen++),
        const KitMenuSeparator(),
        const KitMenuItem(label: 'Rename', blocked: 'Nothing is selected'),
      ],
      style: (_) => const KitMenuStyle(
        background: Color(0xFF101010),
        border: Color(0xFF202020),
        line: Color(0xFF303030),
        text: Color(0xFF404040),
        quietText: Color(0xFF505050),
        offText: Color(0xFF606060),
        highlight: Color(0xFF707070),
        highlightedText: Color(0xFFFFFFFF),
        checkIcon: Icons.check,
        submenuIcon: Icons.chevron_right,
        rowHeight: 24,
        separatorHeight: 11,
        fontSize: 13,
      ),
    );
    await t.pumpAndSettle();
    TextStyle look(String label) => t.widget<Text>(find.text(label)).style!;
    expect(look('Open').color, const Color(0xFF404040));
    expect(look('Open').fontSize, 13);
    expect(look('Rename').color, const Color(0xFF606060));
    // One row and the separator lie between the two.
    expect(
      t.getCenter(find.text('Rename')).dy - t.getCenter(find.text('Open')).dy,
      24 + 11,
    );

    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    expect(look('Open').color, const Color(0xFFFFFFFF));
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(chosen, 1);
    expect(find.text('Open'), findsNothing);
  });

  test('rows and cells: where items are', () {
    final rows = KitItemLayout.rows(200, 20, inset: const Offset(10, 4));
    expect(rows.rect(2), const Rect.fromLTWH(10, 44, 180, 20));
    expect(rows.indexAt(const Offset(50, 45), 3), 2);
    expect(rows.indexAt(const Offset(5, 45), 3), isNull);

    final across = KitItemLayout.cells(
      const Size(220, 100),
      const Size(100, 40),
      sideways: true,
    );
    expect(across.lanes, 2);
    expect(across.rect(2).topLeft, const Offset(110, 10));
  });

  test('a selection box stays in the view, which scrolls', () async {
    expect(
      selectionBox(
        const Offset(10, 510),
        const Offset(50, 999),
        const Size(100, 200),
        const Offset(0, 500),
      ),
      const Rect.fromLTRB(10, 510, 50, 700),
    );
    final moved = <Offset>[];
    final edge = KitEdgeScroll(moved.add)
      ..at(const Offset(50, 190), const Size(100, 200));
    await Future<void>.delayed(const Duration(milliseconds: 80));
    edge.at(const Offset(50, 100), const Size(100, 200));
    final n = moved.length;
    expect(moved, isNotEmpty);
    expect(moved.first, const Offset(0, 14));
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(moved, hasLength(n));
  });
}
