/// The tabs of the Linux Style layout: how they share the strip, close, change
/// places and come to the front, and that a drop goes into the folder of the tab
/// it was let go on.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/layout_kit/place_drop.dart';
import 'package:airclone/src/ui/linux/linux_header.dart';
import 'package:airclone/src/ui/linux/linux_tabs.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

final _strip = find.byType(LinuxTabs);

Map<String, dynamic> _entry(String path, {bool dir = false}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : 2048,
};

ShellClient _client() => ShellClient()
  ..features = {'Move': true, 'Copy': true}
  ..folders = {
    '': [_entry('a', dir: true), _entry('b', dir: true), _entry('x.txt')],
    'a': [_entry('a/one.txt')],
    'b': [_entry('b/two.txt')],
  };

/// Tabs on the top of work, on a, on b and on All locations; the first is in
/// front, and the others were never shown.
Future<Shell> _pump(WidgetTester t, {ShellClient? client}) async {
  final shell = await pumpLinux(t, client: client ?? _client());
  _win(shell)
    ..openNew(remote: kDrive, path: 'a', background: true)
    ..openNew(remote: kDrive, path: 'b', background: true)
    ..openNew(background: true);
  await t.pumpAndSettle();
  return shell;
}

WindowTabs _win(Shell s) => s.container.read(windowTabsProvider.notifier);
WindowTabsState _state(Shell s) => s.container.read(windowTabsProvider);
List<String> _labels(Shell s) => [
  for (final x in _state(s).tabs) x.sides.single.isHome ? '-' : x.label,
];

Finder _tab(String name) =>
    find.descendant(of: _strip, matching: find.text(name));

/// The place a tab takes, with its gaps.
Rect _slot(WidgetTester t, String name) => t.getRect(
  find
      .ancestor(
        of: _tab(name),
        matching: find.byType(AnimatedPositionedDirectional),
      )
      .first,
);

Finder _area(String name) =>
    find.ancestor(of: _tab(name), matching: find.byType(KitPlaceDropArea));

PaneDragData _file(String folder, String name) => PaneDragData(kDrive, folder, [
  RcloneFile.fromJson(_entry(folder.isEmpty ? name : '$folder/$name')),
]);

void _over(WidgetTester t, String tab, PaneDragData files) => t
    .state<KitPlaceDropAreaState>(_area(tab))
    .over(files, t.getCenter(_area(tab)));

/// The pointer goes on, or has let go.
void _left(WidgetTester t, String tab) => t
    .widget<KitDragWatch>(
      find.descendant(of: _area(tab), matching: find.byType(KitDragWatch)),
    )
    .onLeft();

void _letGo(WidgetTester t, String tab, PaneDragData files) => t
    .widget<NativePaneDropRegion>(
      find.descendant(
        of: _area(tab),
        matching: find.byType(NativePaneDropRegion),
      ),
    )
    .onDrop!(files);

void main() {
  testWidgets('none with one tab; else they share the strip', (t) async {
    final shell = await pumpLinux(t, client: _client());
    expect(t.getSize(_strip).height, 0);
    _win(shell).openNew(remote: kDrive, path: 'a', background: true);
    await t.pumpAndSettle();
    final strip = t.getRect(_strip);
    expect((strip.top, strip.height), (46, 40));
    expect(strip.left, t.getRect(find.byType(LinuxHeader)).left);
    final (one, two) = (_slot(t, 'work'), _slot(t, 'a'));
    expect(one.width, two.width);
    // The tab itself is 2 less on each side: 6 from the edges, 4 apart.
    expect(one.left, strip.left + 4);
    expect(two.right, strip.right - 4);
    expect(two.left, one.right);
    // The name is in the middle, with or without the x.
    expect(t.getCenter(_tab('work')).dx, closeTo(one.center.dx, .5));
    expect(t.getCenter(_tab('a')).dx, closeTo(two.center.dx, .5));
    await t.tap(find.byTooltip('Close work'));
    await t.pumpAndSettle();
    expect(t.getSize(_strip).height, 0);
    expect(shell.state(0).path, 'a');
  }, variant: shellPlatform);

  testWidgets('a tab behind is listed when it is first shown', (t) async {
    final client = _client();
    final shell = await _pump(t, client: client);
    List<Object?> asked() => [
      for (final p in client.sent('operations/list')) p['remote'],
    ];
    expect(asked(), isNot(anyOf(contains('a'), contains('b'))));
    await t.tap(_tab('a'));
    await t.pumpAndSettle();
    expect(asked().where((p) => p == 'a'), hasLength(1));
    expect(asked(), isNot(contains('b')));
    await t.tap(_tab('work'));
    await t.tap(_tab('a'));
    await t.pumpAndSettle();
    expect(asked().where((p) => p == 'a'), hasLength(1));
    // The keyboard is on the files of the tab.
    await shell.press(_K.keyA, ctrl: true);
    expect(shell.state(0).selected, {'one.txt'});
  }, variant: shellPlatform);

  testWidgets('x on the front one and under the pointer; middle click closes', (
    t,
  ) async {
    final shell = await _pump(t);
    expect(find.byTooltip('Close work'), findsOneWidget);
    expect(find.byTooltip('Close b'), findsNothing);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(t.getCenter(_tab('b')));
    await t.pumpAndSettle();
    expect(find.byTooltip('Close b'), findsOneWidget);
    // Its x closes it without showing it first.
    await t.tap(find.byTooltip('Close b'));
    await t.pumpAndSettle();
    expect(_labels(shell), ['work', 'a', '-']);
    expect(_state(shell).current, 0);
    await t.tap(
      _tab('a'),
      buttons: kMiddleMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await t.pumpAndSettle();
    expect(_labels(shell), ['work', '-']);
    expect(_state(shell).current, 0);
    expect(shell.client.writes, isEmpty);
  }, variant: shellPlatform);

  testWidgets('a tab is dragged to another place', (t) async {
    final shell = await _pump(t);
    final width = _slot(t, 'a').width;
    final drag = await t.startGesture(
      t.getCenter(_tab('a')),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(const Offset(30, 0));
    await t.pump();
    await drag.moveBy(Offset(width * .4 - 30, 0));
    await t.pump();
    expect(_labels(shell), ['work', 'a', 'b', '-']);
    await drag.moveBy(Offset(width * .3, 0));
    await t.pump();
    expect(_labels(shell), ['work', 'b', 'a', '-']);
    // Far past the end it stops there.
    await drag.moveBy(Offset(width * 9, 0));
    await t.pump();
    expect(_labels(shell), ['work', 'b', '-', 'a']);
    expect(_slot(t, 'a').right, lessThanOrEqualTo(t.getRect(_strip).right));
    await drag.up();
    await t.pumpAndSettle();
    expect(_slot(t, 'a').left, greaterThan(_slot(t, 'b').left));
    // A press takes it to the front, and it stays there.
    expect(_state(shell).current, 3);
    expect(shell.state(0).path, 'a');
  }, variant: shellPlatform);

  testWidgets('a drop on a tab behind goes into its folder', (t) async {
    final client = _client();
    final shell = await _pump(t, client: client);
    final files = _file('', 'x.txt');
    // All locations is no folder, and neither is the one they come from.
    for (final tab in [linuxPlaces, 'work']) {
      _over(t, tab, files);
      await t.pump();
      expect(find.textContaining('Move to'), findsNothing, reason: tab);
      _left(t, tab);
    }
    _letGo(t, 'work', files);
    await t.pumpAndSettle();
    expect(client.writes, isEmpty);

    _over(t, 'b', files);
    await t.pump();
    expect(find.text('Move to b'), findsOneWidget);
    _letGo(t, 'b', files);
    await t.pumpAndSettle();
    final sent = client.sent('operations/movefile').single;
    expect(
      (sent['srcFs'], sent['srcRemote'], sent['dstFs'], sent['dstRemote']),
      ('work:', 'x.txt', 'work:', 'b/x.txt'),
    );
    expect(_state(shell).current, 0);
  }, variant: shellPlatform);

  testWidgets('a drop goes into the active side of a split tab', (t) async {
    final client = _client();
    final shell = await pumpLinux(t, client: client);
    AppCommands.splitView.call(shell.scope());
    await t.pumpAndSettle();
    await shell.pane(0).navigateTo('b');
    await shell.pane(1).goTo(kBox, 'a');
    shell.set(activePaneProvider, 1);
    _win(shell).openNew(remote: kDrive);
    await t.pumpAndSettle();
    final files = _file('', 'x.txt');
    _over(t, 'a', files);
    _letGo(t, 'a', files);
    await t.pumpAndSettle();
    final sent = client.sent('operations/copyfile').single;
    expect((sent['dstFs'], sent['dstRemote']), ('box:', 'a/x.txt'));
  }, variant: shellPlatform);

  testWidgets('files held over a tab bring it to the front', (t) async {
    final shell = await _pump(t);
    final files = _file('', 'x.txt');
    _over(t, 'b', files);
    // A remote is asked for its files then, so it takes longer.
    await t.pump(const Duration(milliseconds: 900));
    expect(_state(shell).current, 0);
    await t.pump(const Duration(milliseconds: 200));
    await t.pumpAndSettle();
    expect(_state(shell).current, 2);
    expect(shell.state(0).path, 'b');
    expect(shell.client.writes, isEmpty);
  }, variant: shellPlatform);

  testWidgets('by keyboard: arrows, and the menu of the tab', (t) async {
    final shell = await _pump(t);
    void focus(String name) => Focus.of(t.element(_tab(name))).requestFocus();
    focus('work');
    await t.pumpAndSettle();
    await shell.press(_K.arrowRight);
    expect(_state(shell).current, 1);
    focus('b');
    await t.pumpAndSettle();
    await shell.press(_K.contextMenu);
    final rows = t
        .widget<KitMenuPanel>(find.byType(KitMenuPanel))
        .level
        .rows
        .whereType<KitMenuItem>()
        .map((r) => r.label);
    expect(rows, containsAll(['Duplicate tab', 'Move tab left', 'Close tab']));
    // It is about the tab it was opened on, not the one in front.
    await t.tap(find.text('Close tab'));
    await t.pumpAndSettle();
    expect(_labels(shell), ['work', 'a', '-']);
  }, variant: shellPlatform);

  testWidgets('many tabs scroll, and the one in front is in sight', (t) async {
    final shell = await pumpLinux(
      t,
      client: _client(),
      size: const Size(700, 600),
    );
    for (var i = 0; i < 20; i++) {
      _win(shell).openNew(remote: kDrive, path: 'f$i', background: true);
    }
    await t.pumpAndSettle();
    final strip = t.getRect(_strip);
    for (final n in [19, 0, 11]) {
      _win(shell).select(_state(shell).tabs[n + 1].id);
      await t.pumpAndSettle();
      final slot = _slot(t, 'f$n');
      expect(slot.width, 96);
      expect(slot.left, greaterThanOrEqualTo(strip.left), reason: 'f$n');
      expect(slot.right, lessThanOrEqualTo(strip.right), reason: 'f$n');
    }
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);
}
