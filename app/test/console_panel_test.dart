/// The console below the files, in each look, as somebody uses it: the button,
/// the keys, where the keyboard is, and what a command gets from the open folder.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/console_folder_name.dart';
import 'package:airclone/src/ui/console_pane.dart';
import 'package:airclone/src/ui/jobs_dock.dart';
import 'package:airclone/src/ui/layouts/layout_spec.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/console_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

Finder get _preview => find.byKey(const ValueKey('console-preview'));

ScrollPosition _previewPosition(WidgetTester t) => t
    .state<ScrollableState>(
      find.descendant(of: _preview, matching: find.byType(Scrollable)),
    )
    .position;

/// The suggestions.
Finder get _list => find.byKey(const ValueKey('console-popover'));

void main() {
  for (final look in ['explorer', 'mac', 'linux']) {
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

      // From the table of the look itself, so a key added there is in it too.
      testWidgets('no key of a command for the files works in it', (t) async {
        final client = ConsoleClient();
        final shell = await pumpConsole(t, look, client: client);
        await shell.keys(_K.keyA, ctrl: true);
        await shell.keys(_K.keyJ, ctrl: true);
        final keys = layoutSpec(AppLayout.values.byName(look)).keys;
        var pressed = 0;
        for (final c in AppCommands.all) {
          if (c.whileTyping) continue;
          for (final k in keys.of(c.id)) {
            // It runs what is typed here, which is nothing.
            if (k.trigger == _K.enter && k.isBare) continue;
            // Signs that a simulated keyboard has no key for.
            if ({_K.tilde, _K.question, _K.add}.contains(k.trigger)) continue;
            final held = [
              if (k.primary || k.control) _K.controlLeft,
              if (k.alt) _K.altLeft,
              if (k.shift) _K.shiftLeft,
            ];
            for (final h in held) {
              await t.sendKeyDownEvent(h);
            }
            await t.sendKeyEvent(k.trigger);
            for (final h in held.reversed) {
              await t.sendKeyUpEvent(h);
            }
            await t.pumpAndSettle();
            pressed++;
            final reason = '${c.id}: ${k.words}';
            expect(find.byType(Dialog), findsNothing, reason: reason);
            expect(shell.state(0).selectionCount, 6, reason: reason);
            expect(shell.state(0).path, 'Trips/2026', reason: reason);
            expect(client.writes, isEmpty, reason: reason);
            expect(client.commands, isEmpty, reason: reason);
            expect(find.byType(ConsolePane), findsOneWidget, reason: reason);
          }
        }
        expect(pressed, greaterThan(8));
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

      // The folder "Zoo" and one whose name has a space at its end that is no
      // blank, side by side: the wrong one must never be the one that goes.
      testWidgets('a name that ends in an unusual space keeps it', (t) async {
        final client = ConsoleClient();
        client.folders = {
          '': [
            for (final name in ['Zoo', 'Zoo\u00a0'])
              {'Name': name, 'Path': name, 'IsDir': true, 'Size': -1},
          ],
          'Zoo': const [],
          'Zoo\u00a0': const [],
        };
        final shell = await pumpConsole(t, look, client: client, path: '');
        final there = shell.state(0).openEntries.last;
        await shell.pane(0).enterDir(there);
        await t.pumpAndSettle();
        const at = 'photos-cloud:Zoo\u00a0';
        String line() => t.widget<TextField>(consoleInput()).controller!.text;
        Future<void> confirm() async {
          await t.testTextInput.receiveAction(TextInputAction.done);
          await t.pumpAndSettle();
          expect(find.text('rclone purge "$at"'), findsWidgets);
          await t.tap(find.text('Run anyway'));
          await t.pumpAndSettle();
          expect(client.commands.last.take(2), ['purge', at]);
        }

        await t.tap(consoleButton);
        await t.pumpAndSettle();
        await shell.enter('purge');
        await shell.keys(_K.tab);
        expect(line(), 'purge "$at"');
        await confirm();
        // The same line from the history.
        await shell.keys(_K.arrowUp);
        expect(line(), 'purge "$at"');
        await confirm();
        // And taken from the suggestions.
        await t.enterText(consoleInput(), 'purge zoo');
        await t.pump();
        await t.tap(find.text(at).last);
        await t.pump();
        expect(line(), 'purge "$at" ');
        await confirm();
        expect(client.commands, hasLength(3));
      }, variant: shellPlatform);

      testWidgets('while typing, all of the command is in sight', (t) async {
        const long =
            'Family pictures of the long summer/Trips to the coast and the '
            'islands/2026 with everybody';
        final client = ConsoleClient()..folders = {long: const []};
        await pumpConsole(
          t,
          look,
          client: client,
          dual: true,
          size: const Size(1280, 720),
          path: long,
        );
        await t.tap(consoleButton);
        await t.pumpAndSettle();
        for (final line in [
          'size',
          'mkdir',
          'mkdir "photos-cloud:$long/New" ',
          'copy work:a "photos-cloud:$long" ',
        ]) {
          await t.enterText(consoleInput(), line);
          await t.pumpAndSettle();
          expect(find.byIcon(Icons.close), findsWidgets);
          expect(_list, findsOneWidget, reason: '$line: suggestions are open');
          final at = _previewPosition(t);
          expect(at.maxScrollExtent, 0, reason: line);
          expect(
            t.getRect(_preview).bottom,
            lessThanOrEqualTo(t.getRect(consoleInput()).top),
          );
        }
        expect(t.takeException(), isNull);
      }, variant: shellPlatform);

      testWidgets('what Tab does is what the offer says', (t) async {
        final shell = await pumpConsole(t, look);
        const at = 'photos-cloud:Trips/2026';
        await t.tap(consoleButton);
        await t.pumpAndSettle();
        final field = t.widget<TextField>(consoleInput()).controller!;
        Finder offer(String key) => find.textContaining(
          'Insert the open folder$key:  ',
          findRichText: true,
        );

        // Straight after the word, with the suggestions open.
        await t.enterText(consoleInput(), 'purge');
        await t.pump();
        expect(_list, findsOneWidget);
        expect(offer(' (Tab)'), findsOneWidget);
        await shell.keys(_K.tab);
        expect(field.text, 'purge $at');

        // Another suggestion is highlighted: Tab is about that one.
        await t.enterText(consoleInput(), 'copy');
        await t.pump();
        await shell.keys(_K.arrowDown);
        expect(offer(''), findsOneWidget);
        await shell.keys(_K.tab);
        expect(field.text, 'copyto ');

        // And a name that is only begun is completed.
        await t.enterText(consoleInput(), 'delete Coa');
        await t.pump();
        expect(offer(''), findsOneWidget);
        await shell.keys(_K.tab);
        expect(field.text, 'delete $at/Coast ');
      }, variant: shellPlatform);

      for (final size in const [
        Size(1280, 688),
        Size(1280, 640),
        Size(1280, 600),
        Size(760, 500),
        Size(760, 420),
        Size(760, 330),
      ]) {
        final name = '${size.width.round()} x ${size.height.round()}';
        testWidgets('a low window, $name', (t) async {
          final shell = await pumpConsole(t, look, size: size, textScale: 1);
          // As large as it is by default in Windows Style.
          shell.set(jobsDockExpandedProvider, true);
          await t.pumpAndSettle();
          final before = t.takeException();
          if (consoleButton.evaluate().isEmpty) {
            await shell.keys(_K.keyJ, ctrl: true);
          } else {
            await t.tap(consoleButton);
          }
          await t.pumpAndSettle();
          if (before == null) expect(t.takeException(), isNull);
          final panel = t.getRect(find.byType(ConsolePane));
          for (final part in [
            find.byType(ConsoleFolderName),
            find.descendant(
              of: find.byType(ConsolePane),
              matching: find.byIcon(Icons.close),
            ),
            consoleInput(),
          ]) {
            expect(part.hitTestable(), findsOneWidget);
            expect(panel.contains(t.getRect(part).center), isTrue);
          }
          await t.enterText(consoleInput(), 'purge');
          await t.pump();
          expect(t.getSize(_preview).height, greaterThan(12));
          if (size.height >= 600) {
            await t.enterText(consoleInput(), '');
            await t.pump();
            await t.dragFrom(
              panel.topCenter - const Offset(0, 2),
              const Offset(0, 400),
            );
            await t.pumpAndSettle();
            final least = t.getSize(find.byType(ConsolePane)).height;
            await t.dragFrom(
              t.getRect(find.byType(ConsolePane)).topCenter -
                  const Offset(0, 2),
              const Offset(0, -400),
            );
            await t.pumpAndSettle();
            expect(
              t.getSize(find.byType(ConsolePane)).height,
              greaterThan(least),
              reason: 'its edge can be dragged',
            );
          }
          if (before == null) expect(t.takeException(), isNull);
        }, variant: shellPlatform);
      }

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
        expect(height(), greaterThanOrEqualTo(leastConsole(.5) - 12));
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

  for (final look in ['explorer', 'mac', 'linux']) {
    testWidgets('the transfers make room for it in a low window, $look', (
      t,
    ) async {
      final shell = await pumpConsole(
        t,
        look,
        size: const Size(1280, 560),
        textScale: 1,
      );
      // Explorer starts with the transfers closed; the user opens them.
      shell.set(jobsDockExpandedProvider, true);
      await t.pumpAndSettle();
      double dock() => t.getSize(find.byType(JobsDock)).height;
      final before = dock();
      expect(before, kDefaultJobsDockHeight);
      await t.tap(consoleButton);
      await t.pumpAndSettle();
      expect(dock(), kFoldedJobsDockHeight);
      expect(find.text('Close the console to see the list'), findsOneWidget);
      await shell.keys(_K.keyJ, ctrl: true);
      expect(dock(), before);
      expect(t.takeException(), isNull);
    }, variant: shellPlatform);
  }

  testWidgets('the console takes no button from the command bar in a split '
      'window', (t) async {
    final shell = await pumpConsole(t, 'explorer', dual: true);
    for (final (width, dual) in [(1280.0, true), (1024.0, false)]) {
      shell.set(singlePaneProvider, !dual);
      await shell.resize(Size(width, 800));
      await t.tap(find.text('lake.jpg').first);
      await t.pumpAndSettle();
      expect(consoleButton, findsOneWidget);
      for (final id in ['cut', 'copy', 'paste', 'rename', 'share', 'delete']) {
        expect(find.byKey(ValueKey(id)), findsOneWidget, reason: '$width $id');
      }
    }
  }, variant: shellPlatform);

  testWidgets('on a Mac, Option with an arrow is about the text', (t) async {
    final shell = await pumpConsole(t, 'explorer');
    Future<void> option(_K key) async {
      await t.sendKeyDownEvent(_K.altLeft);
      await t.sendKeyEvent(key);
      await t.sendKeyUpEvent(_K.altLeft);
      await t.pumpAndSettle();
    }

    await t.tap(consoleButton);
    await t.pumpAndSettle();
    await t.enterText(consoleInput(), 'size photos-cloud:Family');
    await shell.keys(_K.escape);
    for (final key in [_K.arrowLeft, _K.arrowUp, _K.arrowRight]) {
      await option(key);
      expect(shell.state(0).path, 'Trips/2026', reason: key.keyLabel);
    }
    await option(_K.arrowLeft);
    final field = t.widget<TextField>(consoleInput()).controller!;
    expect(field.selection.baseOffset, lessThan(field.text.length));

    // At the files it goes where it always did.
    await shell.keys(_K.keyJ, ctrl: true);
    await option(_K.arrowUp);
    expect(shell.state(0).path, 'Trips');
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  test('the least of both has room, or each has half', () {
    expect(clampConsoleHeight(20, 800), kMinConsoleHeight);
    expect(clampConsoleHeight(9999, 800), 800 - kMinAboveConsole);
    expect(clampConsoleHeight(300, 800), 300);
    expect(clampConsoleHeight(300, 280), 140);
    // Not half, where that would cut the input off.
    expect(clampConsoleHeight(300, 200), leastConsole(1));
    expect(clampConsoleHeight(300, 90), 90);
    expect(clampConsoleHeight(300, 0), 0);
    expect(clampConsoleHeight(20, 1200, scale: 2), kMinConsoleHeight * 2);
  });
}
