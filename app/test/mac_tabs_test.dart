/// The tabs of the macOS Style layout.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/layout_kit/place_drop.dart';
import 'package:airclone/src/ui/mac/mac_place_drop.dart';
import 'package:airclone/src/ui/mac/mac_region.dart';
import 'package:airclone/src/ui/mac/mac_tabs.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

void main() {
  Finder tab(String label) =>
      find.descendant(of: find.byType(MacTabs), matching: find.text(label));
  Finder drop(String label) =>
      find.ancestor(of: tab(label), matching: find.byType(MacPlaceDropArea));
  WindowTabs tabs(Shell s) => s.container.read(windowTabsProvider.notifier);
  WindowTabsState all(Shell s) => s.container.read(windowTabsProvider);
  List<String> labels(Shell s) => [for (final x in all(s).tabs) x.label];

  /// One file of the box, to drop somewhere.
  Future<PaneDragData> alpha(Shell shell, Remote from) async => PaneDragData(
    from,
    '',
    [shell.state(0).entries.firstWhere((f) => f.name == 'alpha.txt')],
  );

  testWidgets('one tab is hidden, more are equally wide', (t) async {
    final shell = await pumpMac(t);
    expect(t.getSize(find.byType(MacTabs)).height, 0);
    tabs(shell).openNew(remote: kBox);
    tabs(shell).openNew(remote: kDrive, path: 'Photos');
    await t.pumpAndSettle();
    final widths = {
      for (final name in ['work', 'box', 'Photos'])
        t.getSize(drop(name)).width.round(),
    };
    expect(widths, hasLength(1));

    // The cross is there under the mouse, and a middle click closes too.
    final close = find.byTooltip('Close tab');
    expect(close, findsNothing);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: t.getCenter(tab('box')));
    await t.pumpAndSettle();
    expect(
      t.getCenter(close).dx,
      lessThan(t.getCenter(tab('box')).dx),
      reason: 'on the left',
    );
    await t.tap(close);
    await t.pumpAndSettle();
    expect(labels(shell), ['work', 'Photos']);
    await t.tap(tab('work'), buttons: kTertiaryButton);
    await t.pumpAndSettle();
    expect(labels(shell), ['Photos']);
    expect(t.getSize(find.byType(MacTabs)).height, 0);
  }, variant: shellPlatform);

  testWidgets('ten tabs from before list only the one in front', (t) async {
    final shell = await pumpMac(t);
    final before = shell.client.sent('operations/list').length;
    for (var i = 0; i < 9; i++) {
      tabs(shell).openNew(remote: kBox, path: 'Photos', background: true);
    }
    await t.pumpAndSettle();
    expect(all(shell).tabs, hasLength(10));
    expect(shell.client.sent('operations/list').length, before);
    expect(t.takeException(), isNull);
    // Shown for the first time, one is listed, and it is scrolled into view.
    tabs(shell).select(all(shell).tabs.last.id);
    await t.pumpAndSettle();
    expect(shell.client.sent('operations/list').length, before + 1);
  }, variant: shellPlatform);

  testWidgets('a tab is dragged to another place', (t) async {
    final shell = await pumpMac(t);
    tabs(shell).openNew(remote: kBox);
    tabs(shell).openNew();
    await t.pumpAndSettle();
    final wide = t.getSize(drop('work')).width;
    final mouse = await t.startGesture(
      t.getCenter(tab('work')),
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 10; i++) {
      await mouse.moveBy(Offset(wide / 10, 0));
      await t.pump();
    }
    await mouse.up();
    await t.pumpAndSettle();
    expect(labels(shell).take(2), ['box', 'work']);
    expect(all(shell).current, 1);
    expect(shell.state(0).remote, kDrive);
  }, variant: shellPlatform);

  testWidgets('a drop on a tab goes into the folder of that tab', (t) async {
    final shell = await pumpMac(t, open: kBox);
    // Behind, in columns: its open folder is not its first column.
    tabs(shell).openNew(remote: kDrive);
    await t.pumpAndSettle();
    shell.pane(0).setViewMode(ViewMode.columns);
    await shell.pane(0).openColumn('Photos');
    await t.pumpAndSettle();
    tabs(shell).select(all(shell).tabs.first.id);
    await t.pumpAndSettle();
    expect(shell.state(0).remote, kBox);

    final files = await alpha(shell, kBox);
    final area = t.widget<KitPlaceDropArea>(drop('Photos'));
    expect((area.place!.remote, area.place!.path), (kDrive, 'Photos'));
    t
        .widget<NativePaneDropRegion>(
          find.descendant(
            of: drop('Photos'),
            matching: find.byType(NativePaneDropRegion),
          ),
        )
        .onDrop!(files);
    await t.pumpAndSettle();
    final sent = shell.client.sent('operations/copyfile').single;
    expect((sent['srcFs'], sent['srcRemote']), ('box:', 'alpha.txt'));
    expect((sent['dstFs'], sent['dstRemote']), ('work:', 'Photos/alpha.txt'));
    expect(shell.client.writes, ['operations/copyfile']);
  }, variant: shellPlatform);

  testWidgets('files held over a tab bring it up, and leave the keyboard', (
    t,
  ) async {
    final shell = await pumpMac(t);
    tabs(shell).openNew(remote: kBox);
    await t.pumpAndSettle();
    // The keyboard is on something in the toolbar's search.
    final node = shell.container.read(paneFilterFocusProvider(0))
      ..requestFocus();
    await t.pumpAndSettle();
    final files = await alpha(shell, kBox);
    final area = t.state<KitPlaceDropAreaState>(drop('work'))
      ..over(files, t.getCenter(tab('work')));
    await t.pump(const Duration(milliseconds: 650));
    expect(all(shell).current, 1);
    await t.pump(const Duration(milliseconds: 100));
    expect(all(shell).current, 0);
    await t.pump();
    expect(area.mounted, isTrue);
    expect(node.hasFocus, isTrue);
    expect(shell.container.read(macKeepsKeyboardProvider), isFalse);
    await t.pumpAndSettle();
  }, variant: shellPlatform);

  testWidgets('the keyboard: Enter selects, the menu key has the menu', (
    t,
  ) async {
    final shell = await pumpMac(t);
    tabs(shell).openNew(remote: kBox);
    await t.pumpAndSettle();
    Focus.of(t.element(tab('work'))).requestFocus();
    await t.pumpAndSettle();
    // Not for the files that are selected elsewhere.
    shell.pane(0).selectTreeOnly('alpha.txt');
    await t.pumpAndSettle();
    await shell.press(LogicalKeyboardKey.delete);
    expect(find.byType(Dialog), findsNothing);
    await shell.press(LogicalKeyboardKey.contextMenu);
    expect(find.text('Close other tabs'), findsOneWidget);
    await shell.press(LogicalKeyboardKey.escape);
    await shell.press(LogicalKeyboardKey.enter);
    expect(all(shell).current, 0);
  }, variant: shellPlatform);
}
