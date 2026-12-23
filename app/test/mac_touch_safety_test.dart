/// Fingers in the macOS Style: a tap and a hold are about what was on the screen
/// when they began, whatever the files do meanwhile.
library;

import 'dart:async';

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/mac/mac_compact_browse.dart';
import 'package:airclone/src/ui/mac/mac_compact_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_files.dart';
import 'support/mac_touch_rig.dart';
import 'support/shell_harness.dart';

const _hold = Duration(milliseconds: 550);

final _menu = find.byWidgetPredicate(
  (w) => w is MacSheetMenu || w is KitMenuPanel,
);

/// The folder is listed again with [change], while a finger is down.
Future<void> _changed(
  WidgetTester t,
  Shell shell,
  void Function(List<Map<String, dynamic>> files) change,
) async {
  change((shell.client as FilesClient).folders!['']!);
  unawaited(shell.pane(0).refresh());
  await t.pump();
  await t.pump(const Duration(milliseconds: 20));
}

void main() {
  for (final (form, size) in [('phone', kPhone), ('tablet', kTabletLow)]) {
    for (final view in [ViewMode.list, ViewMode.grid]) {
      Future<Shell> start(WidgetTester t) async {
        final shell = await pumpMacTouch(t, size: size);
        shell.pane(0).setViewMode(view);
        await t.pumpAndSettle();
        return shell;
      }

      group('$form, ${view.name}:', () {
        testWidgets('a tap opens the folder it began on, though rows moved', (
          t,
        ) async {
          final shell = await start(t);
          final finger = await shell.fingerOn('Photos');
          await _changed(
            t,
            shell,
            (all) => all.insert(0, file('Aaa', dir: true)),
          );
          await finger.up();
          await t.pumpAndSettle();
          expect(shell.state(0).path, 'Photos');
        }, variant: shellPlatform);

        testWidgets('and nothing, when that is gone or is a file now', (
          t,
        ) async {
          final shell = await start(t);
          var finger = await shell.fingerOn('Archive');
          await _changed(
            t,
            shell,
            (all) => all.removeWhere((f) => f['Name'] == 'Archive'),
          );
          await finger.up();
          await t.pumpAndSettle();
          expect(shell.state(0).path, isEmpty);
          finger = await shell.fingerOn('Photos');
          await _changed(t, shell, (all) {
            all
              ..removeWhere((f) => f['Name'] == 'Photos')
              ..add(file('Photos'));
          });
          await finger.up();
          await t.pumpAndSettle();
          expect(shell.state(0).path, isEmpty);
          expect(
            find.byWidgetPredicate((w) => '${w.runtimeType}' == '_QuickLook'),
            findsNothing,
            reason: 'nor is that file looked at',
          );
        }, variant: shellPlatform);

        testWidgets('a hold has the menu of what it began on', (t) async {
          final shell = await start(t);
          final finger = await shell.fingerOn('alpha.pdf');
          await _changed(
            t,
            shell,
            (all) => all.insert(0, file('Aaa', dir: true)),
          );
          await t.pump(_hold);
          await finger.up();
          await t.pumpAndSettle();
          await t.tap(find.text('Delete\u2026'));
          await t.pumpAndSettle();
          await t.tap(find.widgetWithText(FilledButton, 'Delete'));
          await t.pumpAndSettle();
          expect(shell.gone, ['work:alpha.pdf']);
        }, variant: shellPlatform);

        testWidgets('and none when that is gone', (t) async {
          final shell = await start(t);
          final finger = await shell.fingerOn('alpha.pdf');
          await _changed(
            t,
            shell,
            (all) => all.removeWhere((f) => f['Name'] == 'alpha.pdf'),
          );
          await t.pump(_hold);
          await finger.up();
          await t.pumpAndSettle();
          expect(_menu, findsNothing);
        }, variant: shellPlatform);

        testWidgets(
          'the menu goes on being about it, and so does the question',
          (t) async {
            final shell = await start(t);
            await shell.hold('alpha.pdf');
            await _changed(
              t,
              shell,
              (all) => all.insert(0, file('Aaa', dir: true)),
            );
            await t.pumpAndSettle();
            await t.tap(find.text('Delete\u2026'));
            await t.pumpAndSettle();
            await shell.pane(0).goTo(kBox, 'Photos');
            await t.pumpAndSettle();
            await t.tap(find.widgetWithText(FilledButton, 'Delete'));
            await t.pumpAndSettle();
            expect(shell.gone, ['work:alpha.pdf']);
          },
          variant: shellPlatform,
        );

        testWidgets('another tab or folder that comes to the front takes no '
            'part in it', (t) async {
          final shell = await start(t);
          final tabs = shell.container.read(windowTabsProvider.notifier);
          tabs.openNew(remote: kBox);
          await t.pumpAndSettle();
          shell.pane(0).setViewMode(view);
          await t.pumpAndSettle();
          // The same names are in both.
          for (final held in [false, true]) {
            final finger = await shell.fingerOn('Photos');
            final now = shell.container.read(windowTabsProvider);
            tabs.select(now.tabs[1 - now.current].id);
            // Before anything of it is drawn, and after.
            if (held) await t.pump();
            if (held) await t.pump(_hold);
            await finger.up();
            await t.pumpAndSettle();
            expect(shell.state(0).path, isEmpty, reason: 'held: $held');
            expect(_menu, findsNothing);
          }
          final finger = await shell.fingerOn('Photos');
          unawaited(shell.pane(0).navigateTo('Archive'));
          await finger.up();
          await t.pumpAndSettle();
          expect(shell.state(0).path, 'Archive');
        }, variant: shellPlatform);

        testWidgets('a press on what is still drawn of the tab before does '
            'nothing', (t) async {
          final shell = await start(t);
          final tabs = shell.container.read(windowTabsProvider.notifier);
          tabs.openNew(remote: kBox);
          await t.pumpAndSettle();
          final at = t.getCenter(rowOf('Photos'));
          tabs.select(shell.container.read(windowTabsProvider).tabs.first.id);
          await t.tapAt(at);
          await t.pumpAndSettle();
          expect(shell.state(0).remote, kDrive);
          expect(shell.state(0).path, isEmpty);
        }, variant: shellPlatform);

        testWidgets('in Select mode a tap picks what it began on', (t) async {
          final shell = await start(t);
          shell.pane(0).selectAll();
          await t.pumpAndSettle();
          shell.pane(0).clearSelection();
          await t.pumpAndSettle();
          await shell.tapSelect();
          final finger = await shell.fingerOn('alpha.pdf');
          await _changed(
            t,
            shell,
            (all) => all.insert(0, file('Aaa', dir: true)),
          );
          await finger.up();
          await t.pumpAndSettle();
          expect(shell.pickedPaths, {'alpha.pdf'});
          // Switched off while the finger is down, it neither picks nor opens.
          final other = await shell.fingerOn('Photos');
          shell.stopSelect();
          await other.up();
          await t.pumpAndSettle();
          expect(shell.pickedPaths, isEmpty);
          expect(shell.state(0).path, isEmpty);
        }, variant: shellPlatform);

        testWidgets('a tap that stops the files does only that', (t) async {
          final client = FilesClient();
          client.folders!['']!.addAll([
            for (var i = 0; i < 200; i++) file('Folder $i', dir: true),
          ]);
          final shell = await pumpMacTouch(t, size: size, client: client);
          shell.pane(0).setViewMode(view);
          await t.pumpAndSettle();
          final middle = Offset(size.width * .6, size.height * .6);
          await t.flingFrom(middle, const Offset(0, -200), 4000);
          await t.pump(const Duration(milliseconds: 60));
          final finger = await t.startGesture(middle);
          await t.pump(_hold);
          await finger.up();
          await t.pumpAndSettle();
          expect(shell.state(0).path, isEmpty);
          expect(_menu, findsNothing);
          // The next one does what it says.
          await t.tapAt(middle);
          await t.pumpAndSettle();
          expect(shell.state(0).path, isNotEmpty);
        }, variant: shellPlatform);
      });
    }
  }

  testWidgets('a drag that rows pass under drops where the label says', (
    t,
  ) async {
    final shell = await pumpMacTouch(t, size: kTabletLow);
    final finger = await shell.fingerOn('beta.txt');
    await t.pump(_hold);
    // The rows move while it only rests: under it is a folder now.
    await _changed(t, shell, (all) {
      for (var i = 0; i < 12; i++) {
        all.add(file('Aa $i', dir: true));
      }
    });
    await finger.up();
    await t.pumpAndSettle();
    expect(shell.client.writes, isEmpty);
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  testWidgets('a place in Browse, though others came in above it', (t) async {
    final shell = await pumpMacTouch(t, open: null);
    final row = find.byWidgetPredicate(
      (w) => w is MacPlaceLine && w.label == 'work',
    );
    final finger = await t.startGesture(t.getCenter(row));
    await t.pump(const Duration(milliseconds: 20));
    shell.pinFolder();
    await t.pump();
    await finger.up();
    await t.pumpAndSettle();
    expect(shell.state(0).remote, kDrive);
    expect(shell.state(0).path, isEmpty);
  }, variant: shellPlatform);

  testWidgets('late: a slow listing does not turn a tap into another one', (
    t,
  ) async {
    final client = FilesClient();
    final shell = await pumpMacTouch(t, client: client);
    client.wait = const Duration(seconds: 2);
    await (await shell.fingerOn('Photos')).up();
    await t.pump(const Duration(milliseconds: 100));
    // Where the rows were, nothing is until the new ones are there.
    await t.tapAt(const Offset(180, 300));
    await t.pump(const Duration(milliseconds: 100));
    expect(shell.state(0).path, 'Photos');
    client.wait = null;
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(shell.state(0).path, 'Photos');
    expect(namesOf(t), hasLength(3));
  }, variant: shellPlatform);
}
