/// What went wrong when macOS Style was used as a real app: each test is one
/// thing somebody ran into.
library;

import 'dart:convert';

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/layout_kit/place_drop.dart';
import 'package:airclone/src/ui/layout_kit/places.dart';
import 'package:airclone/src/ui/mac/mac_button.dart';
import 'package:airclone/src/ui/mac/mac_column.dart';
import 'package:airclone/src/ui/mac/mac_gallery_view.dart';
import 'package:airclone/src/ui/mac/mac_icon_view.dart';
import 'package:airclone/src/ui/mac/mac_quick_look.dart';
import 'package:airclone/src/ui/mac/mac_spec.dart';
import 'package:airclone/src/ui/mac/mac_status_bar.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/mac_files.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

BrowserState _state(Shell shell) => shell.container.read(paneProvider(0));

Finder _button(String label) =>
    find.byWidgetPredicate((w) => w is MacToolbarButton && w.label == label);

Future<void> _type(WidgetTester t, Shell shell, String text) async {
  await shell.press(LogicalKeyboardKey.keyF, ctrl: true);
  t.testTextInput.enterText(text);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Quick Look goes from one thing that was found to the next, in '
      'the order of the list', (t) async {
    final shell = await pumpMac(t, client: FilesClient());
    shell.pane(0)
      ..setFilter('o')
      ..setSearchScope(SearchScope.subfolders);
    await t.pumpAndSettle();
    final found = namesOf(t);
    expect(found.length, greaterThan(3));
    await clickFile(t, found.first);
    await shell.press(LogicalKeyboardKey.space);
    expect(find.byType(MacQuickLookPanel), findsOneWidget);
    expect(find.text('1 of ${found.length}'), findsOneWidget);
    for (final (i, name) in found.indexed.skip(1)) {
      await t.tap(_button('Next'));
      await t.pumpAndSettle();
      expect(_state(shell).search.selectedPath, endsWith(name));
      expect(find.text('${i + 1} of ${found.length}'), findsOneWidget);
    }
    // Nothing after the last one.
    expect(t.widget<MacToolbarButton>(_button('Next')).onPressed, isNull);
  }, variant: shellPlatform);

  testWidgets('what is folded out counts', (t) async {
    final shell = await pumpMac(t, client: FilesClient());
    shell.pane(0).setViewMode(ViewMode.tree);
    await t.pumpAndSettle();
    expect(macStatus(_state(shell)), '7 items');
    await shell.pane(0).expandNode('Photos');
    await shell.pane(0).expandNode('Photos/2025');
    await t.pumpAndSettle();
    expect(macStatus(_state(shell)), '11 items');
    await clickFile(t, 'beach.jpg');
    await clickFile(t, 'one.jpg', ctrl: true);
    await clickFile(t, 'beta.txt', ctrl: true);
    expect(macStatus(_state(shell)), '3 of 11 selected');
    // Folded in with something folded out in it.
    shell.pane(0).collapseNode('Photos');
    await t.pumpAndSettle();
    expect(macStatus(_state(shell)), endsWith('7 selected'));
  }, variant: shellPlatform);

  testWidgets('Enter searches the folders in this one when it has nothing of '
      'that name', (t) async {
    final shell = await pumpMac(t, client: FilesClient());
    await _type(t, shell, 'beach');
    expect(find.text('Nothing found'), findsOneWidget);
    await shell.press(LogicalKeyboardKey.enter);
    expect(namesOf(t), ['beach.jpg']);
    await shell.press(LogicalKeyboardKey.enter);
    expect(_state(shell).search.inSubfolders, isTrue);
    // With something found here Enter goes to that.
    shell.pane(0).closeSearch();
    await _type(t, shell, 'beta');
    await shell.press(LogicalKeyboardKey.enter);
    expect(_state(shell).search.inSubfolders, isFalse);
    expect(namesOf(t), ['beta.txt']);
  }, variant: shellPlatform);

  testWidgets('clearing a search brings the folder back', (t) async {
    final shell = await pumpMac(t, client: FilesClient());
    await _type(t, shell, 'beach');
    await shell.press(LogicalKeyboardKey.keyF, ctrl: true, shift: true);
    await clickFile(t, 'beach.jpg');
    await t.tap(_button('Clear the search'));
    await t.pumpAndSettle();
    expect(_state(shell).search.inSubfolders, isFalse);
    expect(namesOf(t), contains('beta.txt'));
  }, variant: shellPlatform);

  for (final cut in [false, true]) {
    testWidgets('${cut ? 'Cut' : 'Copy'} takes what is selected in all '
        'folders, and Paste puts all of it down', (t) async {
      final client = FilesClient();
      final shell = await pumpMac(t, client: client);
      shell.pane(0).setViewMode(ViewMode.tree);
      await shell.pane(0).expandNode('Photos');
      await shell.pane(0).expandNode('Photos/2025');
      await t.pumpAndSettle();
      await clickFile(t, 'beta.txt');
      await clickFile(t, 'one.jpg', ctrl: true);
      // It goes along with its folder.
      await clickFile(t, 'beach.jpg', ctrl: true);
      await clickFile(t, '2025', ctrl: true);
      await shell.press(
        cut ? LogicalKeyboardKey.keyX : LogicalKeyboardKey.keyC,
        ctrl: true,
      );
      expect(find.byType(SnackBar), findsNothing);
      await shell.pane(0).navigateTo('Archive');
      await t.pumpAndSettle();
      await shell.press(LogicalKeyboardKey.keyV, ctrl: true);
      final verb = cut ? 'move' : 'copy';
      expect(
        [
          for (final p in client.sent('operations/${verb}file'))
            (p['srcRemote'], p['dstRemote']),
        ],
        unorderedEquals([
          ('beta.txt', 'Archive/beta.txt'),
          ('Photos/one.jpg', 'Archive/one.jpg'),
          ('Photos/2025', 'Archive/2025'),
        ]),
      );
      expect(shell.container.read(clipboardControllerProvider).isEmpty, cut);
    }, variant: shellPlatform);
  }

  testWidgets('a drag takes what is selected in all folders, as it is on '
      'screen', (t) async {
    final client = FilesClient();
    final shell = await pumpMac(t, client: client);
    shell.pane(0).setViewMode(ViewMode.tree);
    await shell.pane(0).expandNode('Photos');
    await t.pumpAndSettle();
    await clickFile(t, 'beta.txt');
    await clickFile(t, 'one.jpg', ctrl: true);
    await clickFile(t, 'two.jpg', ctrl: true);
    final mouse = await t.startGesture(
      t.getCenter(rowText('beta.txt')),
      kind: PointerDeviceKind.mouse,
    );
    final drag = t.widget<KitFilesDraggable>(find.byType(KitFilesDraggable));
    // The way a drag of the system carries it.
    final data = PaneDragData.fromJson(
      jsonDecode(jsonEncode(drag.start()!.toJson())) as Map<String, dynamic>,
    );
    await mouse.up();
    final s = shell.scope();
    await dropOnPlace(
      s.context,
      s.ref,
      data,
      const KitPlace(
        kind: KitPlaceKind.remote,
        remote: kBox,
        path: 'Inbox',
        label: 'Box',
      ),
    );
    await t.pumpAndSettle();
    expect(
      [
        for (final p in client.sent('operations/copyfile'))
          (p['srcRemote'], p['dstFs'], p['dstRemote']),
      ],
      unorderedEquals([
        ('beta.txt', 'box:', 'Inbox/beta.txt'),
        ('Photos/one.jpg', 'box:', 'Inbox/one.jpg'),
        ('Photos/two.jpg', 'box:', 'Inbox/two.jpg'),
      ]),
    );
    expect(shell.client.writes, everyElement('operations/copyfile'));
  }, variant: shellPlatform);

  testWidgets('large text has room for names', (t) async {
    final shell = await pumpMac(t, client: FilesClient(), textScale: 2);
    // Of the layout the test starts in, whose bar has no room for test letters.
    t.takeException();
    Future<double> width(ViewMode mode, Type part) async {
      shell.pane(0).setViewMode(mode);
      await t.pumpAndSettle();
      return t.getSize(find.byType(part).first).width;
    }

    expect(await width(ViewMode.columns, MacColumn), greaterThan(380));
    expect(await width(ViewMode.gallery, MacStripTile), greaterThan(180));
    expect(await width(ViewMode.grid, MacIconTile), greaterThan(180));
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  testWidgets('a message leaves the path in view', (t) async {
    // The app gives its theme to the layout, which the harness does not.
    final base = AppTheme.build(Skin.macos, Brightness.light);
    final theme = macSpec.theme?.call(base, DeviceForm.desktop) ?? base;
    await t.pumpWidget(
      MaterialApp(
        theme: theme,
        home: const Scaffold(body: SizedBox.expand(key: ValueKey('page'))),
      ),
    );
    final page = find.byKey(const ValueKey('page'));
    ScaffoldMessenger.of(
      t.element(page),
    ).showSnackBar(const SnackBar(content: Text('Moved to Trash')));
    await t.pumpAndSettle();
    final said = t.getRect(find.text('Moved to Trash'));
    expect(said.bottom, lessThan(t.getRect(page).bottom - 2 * 28));
  });
}
