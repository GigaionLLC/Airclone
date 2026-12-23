import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/layout_kit/rename_field.dart';
import 'package:airclone/src/ui/mac/mac_file_area.dart';
import 'package:airclone/src/ui/mac/mac_icon_view.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/mac_files.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

Future<Shell> _icons(WidgetTester t, FilesClient client) async {
  final shell = await pumpMac(t, client: client);
  AppCommands.viewIcons.call(shell.scope());
  await t.pumpAndSettle();
  expect(find.byType(MacIconView), findsOneWidget);
  return shell;
}

MacIconTile _tile(WidgetTester t, String name) => t.widget<MacIconTile>(
  find.byWidgetPredicate((w) => w is MacIconTile && w.item.file.name == name),
);

void main() {
  testWidgets('the arrows go by what stands where', (t) async {
    final shell = await _icons(t, FilesClient());
    await shell.resize(const Size(860, 700));
    final names = namesOf(t);
    final top = t.getTopLeft(rowOf(names.first)).dy;
    final across = names.where((n) => t.getTopLeft(rowOf(n)).dy == top).length;
    expect(across, lessThan(names.length));
    await shell.press(LogicalKeyboardKey.home);
    await shell.press(LogicalKeyboardKey.arrowRight);
    expect(shell.state(0).selected, {names[1]});
    await shell.press(LogicalKeyboardKey.arrowDown);
    expect(shell.state(0).selected, {
      names[(across + 1).clamp(0, names.length - 1)],
    });
    await shell.press(LogicalKeyboardKey.home);
    await shell.press(LogicalKeyboardKey.arrowRight, shift: true);
    expect(shell.state(0).selected, {names[0], names[1]});
  }, variant: shellPlatform);

  testWidgets('the room between icons is empty: a click there, and a box', (
    t,
  ) async {
    final shell = await _icons(t, FilesClient());
    await clickFile(t, 'Archive');
    expect(shell.state(0).selected, {'Archive'});
    final a = t.getRect(rowOf('Archive'));
    // Beside the picture, though inside its cell.
    await t.tapAt(
      a.topLeft + const Offset(4, 30),
      kind: PointerDeviceKind.mouse,
    );
    await t.pumpAndSettle();
    expect(shell.state(0).selected, isEmpty);

    final mouse = await t.startGesture(
      a.topLeft + const Offset(4, 4),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveTo(t.getRect(rowOf('Photos')).center);
    await t.pump();
    expect(shell.state(0).selected, {'Archive', 'Photos'});
    // It lets go again when the box shrinks.
    await mouse.moveTo(a.center);
    await t.pump();
    expect(shell.state(0).selected, {'Archive'});
    await mouse.up();
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('selection box')), findsNothing);
  }, variant: shellPlatform);

  testWidgets('Ctrl and the wheel change the size and never the view', (
    t,
  ) async {
    final shell = await _icons(t, FilesClient());
    expect(_tile(t, 'Photos').icon, 64);
    final at = t.getCenter(find.byType(MacFileArea));
    final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(at);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendEventToBinding(mouse.scroll(const Offset(0, -50)));
    await t.pumpAndSettle();
    expect(_tile(t, 'Photos').icon, 72);
    for (var i = 0; i < 40; i++) {
      await t.sendEventToBinding(mouse.scroll(const Offset(0, 50)));
    }
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(_tile(t, 'Photos').icon, 32);
    expect(shell.state(0).viewMode, ViewMode.grid);
  }, variant: shellPlatform);

  testWidgets('a right-click rings an item, and its menu is for that one', (
    t,
  ) async {
    final shell = await _icons(t, FilesClient());
    await clickFile(t, 'alpha.pdf');
    await clickFile(t, 'beta.txt', right: true);
    expect(shell.state(0).selected, {'alpha.pdf'});
    expect(_tile(t, 'beta.txt').item.ringed, isTrue);
    await t.tap(find.text('More'), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    await t.tap(find.text('Cut'), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    final clip = shell.container.read(clipboardControllerProvider);
    expect([for (final f in clip.files) f.name], ['beta.txt']);
    expect(_tile(t, 'beta.txt').item.faded, isTrue);
    expect(_tile(t, 'alpha.pdf').item.faded, isFalse);
  }, variant: shellPlatform);

  testWidgets('renaming and a new folder, below the icon', (t) async {
    final client = FilesClient();
    final shell = await _icons(t, client);
    await clickFile(t, 'beta.txt');
    await shell.press(LogicalKeyboardKey.enter);
    await t.enterText(find.byType(KitRenameField), 'gamma.txt');
    await shell.press(LogicalKeyboardKey.enter);
    expect(client.sent('operations/movefile').single['dstRemote'], 'gamma.txt');
    expect(shell.state(0).selected, {'gamma.txt'});

    AppCommands.newFolder.call(shell.scope());
    await t.pumpAndSettle();
    expect(shell.state(0).selected, {'untitled folder'});
    expect(find.byType(KitRenameField), findsOneWidget);
    await shell.press(LogicalKeyboardKey.escape);
    expect(find.byType(KitRenameField), findsNothing);
  }, variant: shellPlatform);

  testWidgets('a new folder in a folder is made there', (t) async {
    final client = FilesClient();
    final shell = await _icons(t, client);
    await shell.pane(0).navigateTo('Photos');
    await t.pumpAndSettle();
    AppCommands.newFolder.call(shell.scope());
    await t.pumpAndSettle();
    expect(
      client.sent('operations/mkdir').single['remote'],
      'Photos/untitled folder',
    );
    await t.enterText(find.byType(KitRenameField), 'Sea');
    await shell.press(LogicalKeyboardKey.enter);
    expect(client.folders!.keys, contains('Photos/Sea'));
  }, variant: shellPlatform);

  testWidgets(
    'a drag held over a folder goes into it, and back when it leaves',
    (t) async {
      final client = FilesClient();
      final shell = await _icons(t, client);
      final data = PaneDragData(kBox, '', [
        RcloneFile.fromJson(file('new.txt')),
      ]);
      KitDropMonitorState monitor() =>
          t.state<KitDropMonitorState>(find.byType(KitDropMonitor));
      final origin = t.getTopLeft(find.byType(KitDropMonitor));
      final at = t.getCenter(rowOf('Photos')) - origin;
      monitor().over(data, at);
      await t.pump(const Duration(milliseconds: 750));
      await t.pumpAndSettle();
      expect(shell.state(0).path, 'Photos');
      monitor().widget.onOver(null, null);
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(shell.state(0).path, '');

      // A drop in there stays there, and goes there.
      monitor().over(data, at);
      await t.pump(const Duration(milliseconds: 750));
      await t.pumpAndSettle();
      final area = t.getSize(find.byType(KitDropMonitor));
      monitor().over(data, Offset(area.width / 2, area.height - 10));
      await t.pump();
      expect(find.text('Copy to Photos'), findsOneWidget);
      t
          .widget<NativePaneDropRegion>(
            find.descendant(
              of: find.byType(MacFileArea),
              matching: find.byType(NativePaneDropRegion),
            ),
          )
          .onDrop!(data);
      monitor().widget.onOver(null, null);
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(shell.state(0).path, 'Photos');
      expect(
        client.sent('operations/copyfile').single['dstRemote'],
        'Photos/new.txt',
      );
    },
    variant: shellPlatform,
  );

  testWidgets('the slider is for the same size, in the icons alone', (t) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final pane = container.read(paneProvider(0).notifier);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.build(Skin.macos, Brightness.light),
          home: const Material(child: MacIconSizeSlider(pane: 0)),
        ),
      ),
    );
    expect(find.byType(Slider), findsNothing);
    pane.setViewMode(ViewMode.grid);
    await t.pump();
    t.widget<Slider>(find.byType(Slider)).onChanged!(160);
    expect(container.read(paneProvider(0)).gridSize, 160);
    await t.pump();
    expect(t.widget<Slider>(find.byType(Slider)).value, 160);
  }, variant: shellPlatform);
}
