/// A menu stays open while the window stays as it is, whatever else the system
/// tells of its edges. An iPad does that a moment after a tap.
library;

import 'dart:async';

import 'package:airclone/src/ui/layout_kit/menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<String> picked;

  Future<void> open(
    WidgetTester t, {
    double top = 40,
    double keyboard = 0,
  }) async {
    picked = [];
    t.view
      ..physicalSize = const Size(1640, 2360)
      ..devicePixelRatio = 2
      ..viewInsets = FakeViewPadding(bottom: keyboard);
    addTearDown(t.view.reset);
    late BuildContext context;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    unawaited(
      showKitMenuBelow(
        context,
        Rect.fromLTWH(40, top, 48, 48),
        [
          KitMenuItem(label: 'Rename', onSelected: () => picked.add('Rename')),
          KitMenuItem(
            label: 'Sort by',
            children: () => [
              KitMenuItem(label: 'Name', onSelected: () => picked.add('Name')),
            ],
          ),
        ],
        touch: true,
        style: (_) => const KitMenuStyle(
          background: Colors.white,
          border: Colors.black12,
          line: Colors.black12,
          text: Colors.black,
          quietText: Colors.black54,
          offText: Colors.black38,
          highlight: Colors.black12,
          checkIcon: Icons.check,
          submenuIcon: Icons.chevron_right,
          rowHeight: 48,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Rename'), findsOneWidget);
  }

  testWidgets('the edges to keep free and the bars of the system change', (
    t,
  ) async {
    await open(t);
    t.view.padding = const FakeViewPadding(top: 48, bottom: 40);
    t.view.viewPadding = const FakeViewPadding(top: 48, bottom: 40);
    await t.pumpAndSettle();
    expect(find.text('Rename'), findsOneWidget);

    await t.tap(find.text('Sort by'));
    await t.pumpAndSettle();
    t.view.padding = FakeViewPadding.zero;
    await t.pumpAndSettle();
    await t.tap(find.text('Name'));
    await t.pumpAndSettle();
    expect(picked, ['Name']);
  });

  testWidgets('the keyboard goes away, or shows only its bar', (t) async {
    await open(t, keyboard: 700);
    for (final height in [420.0, 110.0, 0.0, 110.0]) {
      t.view.viewInsets = FakeViewPadding(bottom: height);
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pumpAndSettle();
    expect(find.text('Rename'), findsOneWidget);
  });

  testWidgets('it closes when the keyboard comes over it', (t) async {
    await open(t, top: 800);
    t.view.viewInsets = const FakeViewPadding(bottom: 900);
    await t.pumpAndSettle();
    expect(find.text('Rename'), findsNothing);
  });

  testWidgets('it closes when the device is turned or the window resized', (
    t,
  ) async {
    await open(t);
    t.view.physicalSize = const Size(2360, 1640);
    await t.pumpAndSettle();
    expect(find.text('Rename'), findsNothing);
    expect(picked, isEmpty);
  });
}
