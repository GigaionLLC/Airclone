/// Small things of the Explorer layout that keep someone from a mistake: names
/// that can be told apart, a reason instead of nothing, the row under the mouse.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/ui/change_failure.dart';
import 'package:airclone/src/ui/command_palette.dart';
import 'package:airclone/src/ui/explorer/explorer_command_bar.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_drag.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_tile.dart';
import 'package:airclone/src/ui/explorer/explorer_icons.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_row_crumbs.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_row_path.dart';
import 'package:airclone/src/ui/explorer/explorer_pane_caption.dart';
import 'package:airclone/src/ui/explorer/explorer_place_drop.dart';
import 'package:airclone/src/ui/explorer/explorer_tabs.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/explorer_names.dart';
import 'support/shell_harness.dart';

const _music = LocalLocation(
  remote: Remote(
    name: 'Music',
    type: 'local',
    fs: 'C:/Users/me/Music/',
    isLocal: true,
  ),
  kind: LocalKind.music,
);

class _WithMusic extends UserLocations {
  @override
  List<LocalLocation> build() => const [kLocation, _music];
}

final _windows = TargetPlatformVariant.only(TargetPlatform.windows);

Future<Shell> _pump(
  WidgetTester t, {
  bool dual = false,
  List<Override> overrides = const [],
}) => pumpShell(
  t,
  dual: dual,
  size: const Size(1600, 900),
  prefs: {'show_experimental_layouts': true, 'layout_desktop': 'explorer'},
  overrides: overrides,
);

Finder _in(Type region, String text) =>
    find.descendant(of: find.byType(region), matching: find.text(text));

void main() {
  test('two folders with one name', () {
    String name(Remote r, String path, Remote other, String otherPath) =>
        explorerNameBeside((r, path), (other, otherPath), home: 'This PC');
    expect(name(kDrive, 'a/Docs', kBox, 'b'), 'Docs');
    expect(name(kDrive, 'a/Docs', kBox, 'b/docs'), 'Docs (work)');
    expect(name(kBox, 'b/docs', kDrive, 'a/Docs'), 'docs (box)');
    expect(name(kDrive, 'a/Docs', kDrive, 'b/Docs'), 'Docs (a)');
    expect(name(kDrive, 'Docs', kDrive, 'b/Docs'), 'Docs (work)');
    expect(name(kDrive, '1/x/Docs', kDrive, '2/x/Docs'), 'Docs (1/x)');
    expect(name(kDrive, 'a/Docs', kDrive, 'a/Docs'), 'Docs', reason: 'one');
    expect(
      explorerNameBeside((null, ''), (null, ''), home: 'This PC'),
      'This PC',
    );
    expect(name(kDrive, '', kBox, 'x/work'), 'work (Google Drive)');
    const cloud = Remote(name: 'Music', type: 'dropbox', fs: 'Music:');
    expect(name(_music.remote, '', cloud, ''), 'Music (This PC)');
    expect(name(cloud, '', _music.remote, ''), 'Music (Dropbox)');
    const other = Remote(
      name: 'Music',
      type: 'local',
      fs: 'D:/Music/',
      isLocal: true,
    );
    expect(name(_music.remote, '', other, ''), 'Music (C:/Users/me)');
    expect(name(other, '', _music.remote, ''), 'Music (D:)');
  });

  testWidgets('both sides of a split can be told apart', (t) async {
    final shell = await _pump(t, dual: true);
    for (final i in [0, 1]) {
      await shell.pane(i).navigateTo('Photos');
    }
    shell.set(activePaneProvider, 0);
    shell.pane(0).selectOnly('one.txt');
    await t.pumpAndSettle();
    expect(_in(ExplorerPaneCaption, 'Photos (work)'), findsOneWidget);
    expect(_in(ExplorerPaneCaption, 'Photos (box)'), findsOneWidget);
    expect(_in(ExplorerCommandBar, 'Copy to Photos (box)'), findsOneWidget);
    expect(_in(ExplorerCommandBar, 'Move to Photos (box)'), findsOneWidget);
    await shell.pane(1).navigateTo('');
    await t.pumpAndSettle();
    expect(_in(ExplorerPaneCaption, 'Photos'), findsOneWidget);
  }, variant: _windows);

  testWidgets('F2 on several says why nothing happens', (t) async {
    final shell = await _pump(t);
    await t.tap(find.text('alpha.txt'));
    await t.pump(const Duration(seconds: 1));
    shell.pane(0).selectAll();
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.f2);
    await t.pump();
    expect(find.text('Select one item to rename.'), findsOneWidget);
    await t.pumpAndSettle();
  }, variant: _windows);

  testWidgets('a slash in a new name is named as the reason', (t) async {
    final shell = await _pump(t);
    await t.tap(find.text('alpha.txt'));
    await t.pump(const Duration(seconds: 1));
    await t.sendKeyEvent(LogicalKeyboardKey.f2);
    await t.pumpAndSettle();
    final box = find.descendant(
      of: find.byType(ExplorerFileArea),
      matching: find.byType(EditableText),
    );
    await t.enterText(box, 'a/b.txt');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('A name cannot contain "/".'), findsOneWidget);
    expect(shell.client.writes, isEmpty);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
  }, variant: _windows);

  test('a name says nothing about why a change failed', () {
    const error = r'rename X:\Read only\access denied.txt: disk quota exceeded';
    expect(
      changeFailureReason(
        error,
        remote: 'Shop',
        isLocal: true,
        names: ['access denied.txt', 'Read only'],
      ),
      isNull,
    );
  });

  test('why a change failed, in words for people', () {
    String? why(String error, {bool local = false}) =>
        changeFailureReason(error, remote: 'Shop', isLocal: local);
    expect(
      why('move failed: 405 Method Not Allowed'),
      'Shop can only be read, not changed.',
    );
    expect(why('HTTP error 405'), 'Shop can only be read, not changed.');
    expect(
      why('rename x: Access is denied.', local: true),
      'You do not have permission to change it.',
    );
    expect(why('401 Unauthorized'), contains('password'));
    expect(why('dial tcp: no such host'), 'Shop did not answer.');
    expect(why('something about 405.txt'), isNull);
    expect(why('no idea'), isNull);
  });

  testWidgets('the palette has the commands, in the words of the menus', (
    t,
  ) async {
    final shell = await _pump(t);
    await t.tap(find.text('alpha.txt'));
    await t.pump(const Duration(seconds: 1));
    Future<List<String>> found(String query) async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyK);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      await t.enterText(find.byType(EditableText).last, query);
      await t.pump();
      return [
        for (final e
            in find
                .descendant(
                  of: find.byType(SingleChildScrollView).last,
                  matching: find.byType(Text),
                )
                .evaluate())
          (e.widget as Text).data!,
      ];
    }

    Future<void> close() async {
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
    }

    expect(await found('rename'), containsAllInOrder(['Rename', 'F2']));
    await close();
    final split = await found('split');
    expect(split, contains('View: Split'));
    expect(split, isNot(contains('Toggle dual-pane view')));
    await close();
    expect(await found('go to box'), contains('Go to box'));
    await close();
    expect(await found('sort date'), contains('Sort: Date modified'));
    await close();
    // Enter runs the first row.
    expect(await found('move'), isNot(contains('Delete')));
    await close();
    expect(await found('delete'), contains('Delete'));
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextButton, 'Cancel'), findsOneWidget);
    expect(shell.client.writes, isEmpty);
  }, variant: _windows);

  testWidgets('the palette finds Split by its other names', (t) async {
    final shell = await pumpShell(t);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyK);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    await t.enterText(find.byType(EditableText).last, 'dual');
    await t.pump();
    // The row is found by its other name; places stay apart from commands.
    expect(find.text('Split'), findsOneWidget);
    expect(
      PaletteAction(label: '', icon: Icons.add, run: () {}).isPlace,
      false,
    );
    expect(shell.state(0).remote, kDrive);
  }, variant: _windows);

  testWidgets('files dropped on a folder of the address go there', (t) async {
    final shell = await _pump(t);
    await shell.pane(0).navigateTo('Photos');
    await t.pumpAndSettle();
    final crumb = find.ancestor(
      of: _in(ExplorerCrumbs, 'work'),
      matching: find.byType(ExplorerPlaceDropArea),
    );
    final files = PaneDragData(kBox, 'Photos', shell.state(0).entries);
    t.state<ExplorerPlaceDropAreaState>(crumb).over(files, t.getCenter(crumb));
    await t.pump();
    expect(
      find.descendant(
        of: find.byType(ExplorerDropLabel),
        matching: find.text('Copy to work'),
      ),
      findsOneWidget,
    );
    t
        .widget<NativePaneDropRegion>(
          find.descendant(
            of: crumb,
            matching: find.byType(NativePaneDropRegion),
          ),
        )
        .onDrop!(files);
    await t.pumpAndSettle();
    expect(
      shell.client.sent('operations/copyfile').map((p) => p['dstRemote']),
      ['one.txt', 'two.txt'],
    );
  }, variant: _windows);

  testWidgets('a drop goes where its label said, wherever the window went', (
    t,
  ) async {
    final shell = await _pump(t);
    final area = find.ancestor(
      of: _in(ExplorerCrumbs, 'work'),
      matching: find.byType(ExplorerPlaceDropArea),
    );
    await shell.pane(0).navigateTo('Photos');
    await t.pumpAndSettle();
    final files = PaneDragData(kBox, 'Photos', [shell.state(0).entries.first]);
    final state = t.state<ExplorerPlaceDropAreaState>(area)
      ..over(files, t.getCenter(area));
    await t.pump();
    // Let go: the pointer is off it, and the files are still being read.
    t
        .widget<KitDragWatch>(
          find.descendant(of: area, matching: find.byType(KitDragWatch)),
        )
        .onLeft();
    final region = t.widget<NativePaneDropRegion>(
      find.descendant(of: area, matching: find.byType(NativePaneDropRegion)),
    );
    await shell.pane(0).open(kBox);
    await t.pumpAndSettle();
    expect(state.widget.place!.remote, kBox, reason: 'it is about box now');
    region.onDrop!(files);
    await t.pumpAndSettle();
    expect(
      [for (final p in shell.client.sent('operations/copyfile')) p['dstFs']],
      ['work:'],
    );
  }, variant: _windows);

  testWidgets('Music has its icon in the tab and the address too', (t) async {
    final shell = await _pump(
      t,
      overrides: [userLocationsProvider.overrideWith(_WithMusic.new)],
    );
    await shell.pane(0).open(_music.remote);
    await t.pumpAndSettle();
    for (final region in [ExplorerTabStrip, ExplorerTrail]) {
      final icon = t.widget<ExplorerPlaceIcon>(
        find.descendant(
          of: find.byType(region),
          matching: find.byType(ExplorerPlaceIcon),
        ),
      );
      expect(icon.kind, LocalKind.music, reason: '$region');
    }
  }, variant: _windows);

  testWidgets('after Ctrl and the wheel, the item under the mouse is lit', (
    t,
  ) async {
    final shell = await _pump(t);
    shell.container
        .read(explorerViewProvider.notifier)
        .choose(0, ExplorerView.details);
    await t.pumpAndSettle();
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    final items = find.byType(ExplorerFileItem);
    final at = t.getCenter(items.at(3));
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(at);
    await t.pumpAndSettle();
    List<String> lit() => [
      for (final w in t.widgetList<ExplorerFileItem>(items))
        if (w.hovered) w.file.name,
    ];
    expect(lit(), ['gamma.txt']);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    for (var i = 0; i < 6; i++) {
      final wheel = TestPointer(9, PointerDeviceKind.mouse)..hover(at);
      await t.sendEventToBinding(wheel.scroll(const Offset(0, -100)));
      await t.pumpAndSettle();
      final under = [
        for (final e in items.evaluate())
          if ((e.renderObject! as RenderBox).localToGlobal(Offset.zero) &
                  (e.renderObject! as RenderBox).size
              case final r when r.contains(at))
            (e.widget as ExplorerFileItem).file.name,
      ];
      expect(lit(), under, reason: 'step $i');
    }
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  }, variant: _windows);
}
