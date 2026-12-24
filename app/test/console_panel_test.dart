/// The console below the files, in each look, as somebody uses it: the button,
/// the keys, where the keyboard is, and what a command gets from the open folder.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/ui/console_pane.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/console_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

void main() {
  for (final look in ['airclone', 'explorer', 'mac', 'linux']) {
    group(look, () {
      testWidgets('the button opens it below the files and puts it away', (
        t,
      ) async {
        final shell = await pumpConsole(t, look);
        expect(consoleButton, findsOneWidget);
        expect(find.byType(ConsolePane), findsNothing);
        final file = t.getRect(find.text('lake.jpg').first);

        await t.tap(consoleButton);
        await t.pumpAndSettle();
        expect(find.byType(ConsolePane), findsOneWidget);
        expect(shell.typing(), isTrue, reason: 'it takes the keyboard');
        expect(find.text('in photos-cloud:Trips/2026'), findsOneWidget);
        expect(
          t.getRect(find.byType(ConsolePane)).top,
          greaterThan(file.bottom),
          reason: 'files and console are seen together',
        );
        expect(find.text('lake.jpg'), findsWidgets);

        await t.tap(consoleButton);
        await t.pumpAndSettle();
        expect(find.byType(ConsolePane), findsNothing);
        expect(t.takeException(), isNull);
      }, variant: shellPlatform);

      testWidgets('it tells a screen reader whether it is open', (t) async {
        final handle = t.ensureSemantics();
        await pumpConsole(t, look);
        bool? on() {
          bool? found;
          find.semantics
              .byPredicate((n) {
                if (n.isMergedIntoParent) return false;
                final data = n.getSemanticsData();
                if (!data.label.startsWith('Console') &&
                    !data.tooltip.startsWith('Console')) {
                  return false;
                }
                found ??=
                    data.flagsCollection.isToggled.toBoolOrNull() ??
                    data.flagsCollection.isSelected.toBoolOrNull();
                return true;
              })
              .evaluate()
              .toList();
          return found;
        }

        expect(on(), isFalse);
        await t.tap(consoleButton);
        await t.pumpAndSettle();
        expect(on(), isTrue);
        handle.dispose();
      }, variant: shellPlatform);

      testWidgets('Ctrl+J opens and closes it, and the files have the keys', (
        t,
      ) async {
        final shell = await pumpConsole(t, look);
        await shell.keys(_K.keyJ, ctrl: true);
        expect(find.byType(ConsolePane), findsOneWidget);
        expect(shell.typing(), isTrue);
        await shell.keys(_K.keyJ, ctrl: true);
        expect(find.byType(ConsolePane), findsNothing);

        await shell.keys(_K.keyA, ctrl: true);
        expect(shell.state(0).selectionCount, 6);

        await shell.keys(_K.keyJ, ctrl: true);
        await t.tap(find.byTooltip(RegExp('^Close the console')));
        await t.pumpAndSettle();
        expect(find.byType(ConsolePane), findsNothing);
      }, variant: shellPlatform);

      testWidgets('no key typed in it reaches the files', (t) async {
        final client = ConsoleClient();
        final shell = await pumpConsole(t, look, client: client);
        await shell.keys(_K.keyA, ctrl: true);
        expect(shell.state(0).selectionCount, 6);
        await shell.keys(_K.keyJ, ctrl: true);

        Future<void> all() async {
          for (final key in [
            _K.delete,
            _K.backspace,
            _K.space,
            _K.f2,
            _K.keyD,
            _K.home,
            _K.arrowDown,
            _K.enter,
          ]) {
            await shell.keys(key);
            expect(find.byType(Dialog), findsNothing, reason: key.keyLabel);
            expect(shell.state(0).path, 'Trips/2026', reason: key.keyLabel);
            expect(shell.state(0).selectionCount, 6, reason: key.keyLabel);
          }
          for (final key in [_K.keyA, _K.keyC, _K.keyX]) {
            await shell.keys(key, ctrl: true);
            expect(shell.state(0).selectionCount, 6, reason: key.keyLabel);
          }
          expect(client.writes, isEmpty);
          expect(find.byType(ConsolePane), findsOneWidget);
        }

        await all();
        // And on what is in it besides the input.
        final clear = Focus.of(
          t.element(
            find.descendant(
              of: find.byType(ConsolePane),
              matching: find.text('Clear'),
            ),
          ),
        )..requestFocus();
        await t.pumpAndSettle();
        expect(clear.hasFocus, isTrue);
        await all();
        expect(t.takeException(), isNull);
      }, variant: shellPlatform);

      testWidgets('a command gets the folder that is open at Enter', (t) async {
        final client = ConsoleClient();
        final shell = await pumpConsole(t, look, client: client);
        await t.tap(consoleButton);
        await t.pumpAndSettle();
        await t.enterText(consoleInput(), 'lsd');
        await t.pump();
        expect(find.text('rclone lsd photos-cloud:Trips/2026'), findsOneWidget);
        await shell.enter('lsd');
        expect(client.commands.last.take(2), [
          'lsd',
          'photos-cloud:Trips/2026',
        ]);

        await shell.pane(0).navigateTo('Trips/2026/Coast');
        await t.pumpAndSettle();
        expect(find.text('in photos-cloud:Trips/2026/Coast'), findsOneWidget);
        await shell.enter('lsd');
        expect(client.commands.last.take(2), [
          'lsd',
          'photos-cloud:Trips/2026/Coast',
        ]);
      }, variant: shellPlatform);

      testWidgets('a command that deletes does not get it by itself', (
        t,
      ) async {
        final client = ConsoleClient();
        final shell = await pumpConsole(t, look, client: client);
        await t.tap(consoleButton);
        await t.pumpAndSettle();
        await shell.enter('purge');
        expect(client.commands, isEmpty);
        expect(find.byType(AlertDialog), findsNothing);
        expect(
          t.widget<TextField>(consoleInput()).controller!.text,
          'purge',
          reason: 'the line stays, to be completed',
        );

        // Tab writes the folder into the line. Nothing runs by that.
        await shell.keys(_K.tab);
        expect(
          t.widget<TextField>(consoleInput()).controller!.text,
          'purge photos-cloud:Trips/2026',
        );
        expect(client.commands, isEmpty);

        // Enter asks first, with the whole command.
        await t.testTextInput.receiveAction(TextInputAction.done);
        await t.pumpAndSettle();
        final dialog = find.byType(AlertDialog);
        expect(
          find.descendant(
            of: dialog,
            matching: find.text('rclone purge photos-cloud:Trips/2026'),
          ),
          findsOneWidget,
        );
        expect(client.commands, isEmpty);

        // Going elsewhere now changes nothing in what was confirmed.
        await shell.pane(0).navigateTo('Family');
        await t.pump(const Duration(milliseconds: 300));
        await t.tap(find.text('Run anyway'));
        await t.pumpAndSettle();
        expect(client.commands.single.take(2), [
          'purge',
          'photos-cloud:Trips/2026',
        ]);
      }, variant: shellPlatform);

      testWidgets('each side of a split window has its own', (t) async {
        final shell = await pumpConsole(t, look, dual: true);
        // At the files of the right side.
        shell.set(activePaneProvider, 1);
        await t.pumpAndSettle();
        await t.tap(consoleButton);
        await t.pumpAndSettle();
        expect(shell.state(0).consolePanel, isNull);
        expect(shell.state(1).consolePanel, isNotNull);
        expect(shell.typing(1), isTrue);
        expect(find.text('in box:'), findsOneWidget);

        shell.set(activePaneProvider, 0);
        await t.pumpAndSettle();
        await t.tap(consoleButton);
        await t.pumpAndSettle();
        expect(find.byType(ConsolePane), findsNWidgets(2));
        expect(shell.typing(0), isTrue);

        // Clicking into the other console makes that side the active one, and
        // the button is about it.
        await t.tap(consoleInput(1));
        await t.pumpAndSettle();
        expect(shell.container.read(activePaneProvider), 1);
        await shell.keys(_K.keyJ, ctrl: true);
        expect(shell.state(1).consolePanel, isNull);
        expect(shell.state(0).consolePanel, isNotNull);
        expect(t.takeException(), isNull);
      }, variant: shellPlatform);

      testWidgets('its height is dragged, kept, and never too low', (t) async {
        final shell = await pumpConsole(t, look);
        await t.tap(consoleButton);
        await t.pumpAndSettle();
        double height() => t.getSize(find.byType(ConsolePane)).height;
        final before = height();
        final edge = t.getRect(find.byType(ConsolePane)).topCenter;
        await t.dragFrom(edge - const Offset(0, 2), const Offset(0, -80));
        await t.pumpAndSettle();
        expect(height(), closeTo(before + 80, 25));
        await t.dragFrom(
          t.getRect(find.byType(ConsolePane)).topCenter - const Offset(0, 2),
          const Offset(0, 700),
        );
        await t.pumpAndSettle();
        // With text of half the size, as these tests have.
        expect(height(), greaterThan(kMinConsoleHeight / 2 - 12));
        expect(shell.typing(), isTrue);
        final least = height();
        await shell.keys(_K.keyJ, ctrl: true);
        await shell.keys(_K.keyJ, ctrl: true);
        expect(height(), least);
        expect(t.takeException(), isNull);
      }, variant: shellPlatform);
    });
  }

  group('its tab', () {
    testWidgets('another tab has none, and it comes back with its own', (
      t,
    ) async {
      final shell = await pumpConsole(t, 'explorer');
      await t.tap(consoleButton);
      await t.pumpAndSettle();
      await shell.enter('ls');
      expect(find.text('one line'), findsOneWidget);
      await t.enterText(consoleInput(), 'size half');

      shell.pane(0).newTab();
      await t.pumpAndSettle();
      expect(find.byType(ConsolePane), findsNothing);

      shell.pane(0).switchTab(0);
      await t.pumpAndSettle();
      expect(find.text('one line'), findsOneWidget);
      expect(t.widget<TextField>(consoleInput()).controller!.text, 'size half');
      expect(shell.typing(), isFalse, reason: 'nobody asked for it now');
    }, variant: shellPlatform);

    testWidgets('closing it stops the command, hiding the console does not', (
      t,
    ) async {
      final client = ConsoleClient()..stays = true;
      final shell = await pumpConsole(t, 'explorer', client: client);
      shell.pane(0).newTab();
      shell.pane(0).switchTab(0);
      await t.pumpAndSettle();
      await t.tap(consoleButton);
      await t.pumpAndSettle();
      await shell.enter('ls');
      expect(find.text('Stop'), findsOneWidget);

      await t.tap(consoleButton);
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(ConsolePane), findsNothing);
      expect(client.stopped, 0);
      expect(
        find.text('A command is still running in the console.'),
        findsOneWidget,
      );

      shell.pane(0).closeTab(0);
      await t.pumpAndSettle();
      expect(client.stopped, 1);
      // Its end is not on the clock of a test.
      await t.runAsync(() => Future<void>.delayed(Duration.zero));
    }, variant: shellPlatform);

    testWidgets('it can move to a tab of its own, with what it runs', (
      t,
    ) async {
      final client = ConsoleClient()..stays = true;
      final shell = await pumpConsole(t, 'explorer', client: client);
      await t.tap(consoleButton);
      await t.pumpAndSettle();
      await shell.enter('ls');
      await t.tap(find.byTooltip('Move to a tab of its own'));
      await t.pump(const Duration(seconds: 1));
      expect(shell.state(0).activeIsConsole, isTrue);
      expect(find.text('one line'), findsOneWidget);
      expect(find.text('Stop'), findsOneWidget);
      expect(client.stopped, 0);
      shell.pane(0).switchTab(0);
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(ConsolePane), findsNothing);
    }, variant: shellPlatform);
  });

  testWidgets('beside search results it is in the folder that is searched', (
    t,
  ) async {
    final client = ConsoleClient();
    final shell = await pumpConsole(t, 'explorer', client: client);
    await t.tap(consoleButton);
    await t.pumpAndSettle();
    shell.pane(0)
      ..setSearchScope(SearchScope.subfolders)
      ..setFilter('dune');
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(shell.state(0).search.inSubfolders, isTrue);
    expect(find.text('in photos-cloud:Trips/2026'), findsOneWidget);

    // What was found is in another folder, so it is not among the suggestions.
    await t.tap(consoleInput());
    await t.enterText(consoleInput(), 'ls dune');
    await t.pumpAndSettle();
    expect(find.text('photos-cloud:Trips/2026/dune.jpg'), findsNothing);
    await shell.enter('lsd');
    expect(client.commands.last.take(2), ['lsd', 'photos-cloud:Trips/2026']);
  }, variant: shellPlatform);

  testWidgets('suggesting asks no remote for anything', (t) async {
    final client = ConsoleClient();
    await pumpConsole(t, 'explorer', client: client);
    await t.tap(consoleButton);
    await t.pumpAndSettle();
    client.calls.clear();
    for (final line in ['ls ', 'ls Co', 'ls photos-cloud:Family/', 'purge ']) {
      await t.enterText(consoleInput(), line);
      await t.pumpAndSettle();
    }
    // The speed in the status bar is asked of the engine all the time.
    expect(client.calls.where((c) => c.$1 != 'core/stats'), isEmpty);
    await t.enterText(consoleInput(), 'ls Co');
    await t.pumpAndSettle();
    expect(find.text('photos-cloud:Trips/2026/Coast'), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('no folder is open on the start page', (t) async {
    final client = ConsoleClient();
    final shell = await pumpConsole(t, 'explorer', client: client);
    shell.pane(0).clear();
    await t.pumpAndSettle();
    await t.tap(consoleButton);
    await t.pumpAndSettle();
    expect(find.text('no folder is open'), findsOneWidget);
    await shell.enter('ls');
    expect(client.commands, isEmpty);
  }, variant: shellPlatform);

  testWidgets('it says that only a part works with the built-in engine', (
    t,
  ) async {
    await pumpConsole(t, 'mac', client: ShellClient()..folders = photoFolders);
    expect(
      find.byTooltip(RegExp('runs only a part of the commands')),
      findsOneWidget,
    );
    await t.tap(consoleButton);
    await t.pumpAndSettle();
    expect(find.textContaining('runs only a part'), findsOneWidget);
  }, variant: shellPlatform);

  test('the least of both has room, or each has half', () {
    expect(clampConsoleHeight(20, 800), kMinConsoleHeight);
    expect(clampConsoleHeight(9999, 800), 800 - kMinAboveConsole);
    expect(clampConsoleHeight(300, 800), 300);
    expect(clampConsoleHeight(300, 200), 100);
    expect(clampConsoleHeight(20, 1200, scale: 2), kMinConsoleHeight * 2);
  });
}
