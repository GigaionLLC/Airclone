/// [KitSides] on its own: how the two sides share the room, and what stays when
/// it changes.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/ui/commands/side_panes.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/layout_kit/sides.dart';
import 'package:airclone/src/ui/layout_kit/sides_fit.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Counts how often a side was made.
class _Files extends StatefulWidget {
  const _Files(this.pane);
  final int pane;
  static int made = 0;

  @override
  State<_Files> createState() => _FilesState();
}

class _FilesState extends State<_Files> {
  @override
  void initState() {
    super.initState();
    _Files.made++;
  }

  @override
  Widget build(BuildContext context) => ListView(
    key: ValueKey('files ${widget.pane}'),
    children: [
      for (var i = 0; i < 60; i++) SizedBox(height: 30, child: Text('$i')),
    ],
  );
}

const _head = 32.0;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _Files.made = 0;
  });

  Finder files(int pane) => find.byKey(ValueKey('files $pane'));

  Future<ProviderContainer> pump(
    WidgetTester t, {
    Size size = const Size(1001, 801),
    double? ratio,
    bool split = true,
    TextDirection direction = TextDirection.ltr,
    PaneSplitOrientation orientation = PaneSplitOrientation.adaptive,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(singlePaneProvider.notifier).state = !split;
    await container
        .read(paneSplitOrientationProvider.notifier)
        .set(orientation);
    if (ratio != null) {
      await container.read(paneSplitRatioProvider.notifier).set(ratio);
    }
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Directionality(
            textDirection: direction,
            child: Scaffold(
              body: KitSides(
                look: KitSidesLook(
                  heights: (head: _head, titles: 0, row: 30),
                  touch: false,
                  grip: 8,
                  line: Colors.grey,
                  accent: Colors.blue,
                  note: const TextStyle(),
                  noteFill: Colors.white,
                  link: const TextStyle(),
                  dropLabel: (KitDropTarget _) => const SizedBox(),
                ),
                noted: false,
                head: (_, pane, {onShow}) => GestureDetector(
                  onTap: onShow,
                  child: SizedBox(
                    height: _head,
                    child: Text(onShow == null ? 'head $pane' : 'name $pane'),
                  ),
                ),
                side: (_, pane) => _Files(pane),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    return container;
  }

  testWidgets('beside each other they share the width', (t) async {
    await pump(t, ratio: 0.4);
    expect(t.getRect(files(0)), const Rect.fromLTWH(0, _head, 400, 769));
    expect(t.getRect(files(1)), const Rect.fromLTWH(401, _head, 600, 769));
  });

  testWidgets('right to left the first is on the right', (t) async {
    await pump(t, ratio: 0.4, direction: TextDirection.rtl);
    expect(t.getRect(files(0)), const Rect.fromLTWH(601, _head, 400, 769));
    expect(t.getRect(files(1)), const Rect.fromLTWH(0, _head, 600, 769));
    // Dragged to the right it gets smaller.
    final grip = find.byKey(const ValueKey('grip'));
    await t.drag(grip, const Offset(100, 0));
    await t.pumpAndSettle();
    expect(t.getSize(files(0)).width, lessThan(330));
  });

  testWidgets('one above the other they share the height', (t) async {
    await pump(t, size: const Size(400, 801), ratio: 0.6);
    expect(t.getRect(files(0)), const Rect.fromLTWH(0, _head, 400, 448));
    expect(
      t.getRect(files(1)),
      const Rect.fromLTWH(0, 481 + _head, 400, 320 - _head),
    );
  });

  testWidgets('each keeps the least it needs', (t) async {
    final container = await pump(t, size: const Size(701, 801), ratio: 0.8);
    expect(t.getSize(files(1)).width, 280);
    // What the user chose is still there for a wider window.
    expect(container.read(paneSplitRatioProvider), 0.8);
  });

  testWidgets('what the user chose goes before what fits best', (t) async {
    await pump(t, orientation: PaneSplitOrientation.stacked);
    expect(t.getSize(files(0)).width, 1001);
  });

  testWidgets('one at a time, with both names above it', (t) async {
    final container = await pump(t, size: const Size(400, 200));
    expect(container.read(sidePanesProvider).sides, SidesFit.oneAtATime);
    expect(files(0), findsOneWidget);
    expect(files(1), findsNothing);
    await t.tap(find.text('name 1'));
    await t.pumpAndSettle();
    expect(container.read(activePaneProvider), 1);
    expect(files(0), findsNothing);
    expect(files(1), findsOneWidget);
  });

  testWidgets('a split, its end and a turn keep the side that was there', (
    t,
  ) async {
    final container = await pump(t, split: false);
    await t.drag(files(0), const Offset(0, -300));
    await t.pumpAndSettle();
    double at() => Scrollable.of(
      t.element(
        find.descendant(of: files(0), matching: find.byType(Text)).first,
      ),
    ).position.pixels;
    expect(at(), 300);
    expect(_Files.made, 1);

    container.read(singlePaneProvider.notifier).state = false;
    await t.pumpAndSettle();
    expect((at(), _Files.made), (300, 2));
    t.view.physicalSize = const Size(400, 801);
    await t.pumpAndSettle();
    expect(container.read(sidePanesProvider).sides, SidesFit.stacked);
    expect((at(), _Files.made), (300, 2));
    t.view.physicalSize = const Size(400, 180);
    await t.pumpAndSettle();
    expect(find.text('name 0'), findsOneWidget);
    expect((at(), _Files.made), (300, 2));
    container.read(singlePaneProvider.notifier).state = true;
    await t.pumpAndSettle();
    expect((at(), _Files.made), (300, 2));
  });

  testWidgets('says whether turning the screen would help', (t) async {
    final container = await pump(t, size: const Size(240, 240), split: false);
    var panes = container.read(sidePanesProvider);
    expect((panes.sides, panes.splitsTurned), (SidesFit.no, false));
    t.view.physicalSize = const Size(280, 240);
    await t.pumpAndSettle();
    panes = container.read(sidePanesProvider);
    expect((panes.sides, panes.splitsTurned), (SidesFit.no, true));
  });
}
