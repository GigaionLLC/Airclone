/// The console below the files together with the Split button and the list of
/// transfers: three things that want the same height.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/ui/commands/side_panes.dart';
import 'package:airclone/src/ui/console_folder_name.dart';
import 'package:airclone/src/ui/console_pane.dart';
import 'package:airclone/src/ui/jobs_dock.dart';
import 'package:airclone/src/ui/layout_kit/sides_fit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/console_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

const _why = 'Close the console to see the list';

void main() {
  double dock(WidgetTester t) => t.getSize(find.byType(JobsDock)).height;
  SidesFit fit(Shell shell) => shell.container.read(sidePanesProvider).sides;

  for (final look in ['airclone', 'explorer', 'mac', 'linux']) {
    group(look, () {
      for (final size in const [
        Size(1280, 688),
        Size(1280, 600),
        Size(1280, 480),
        Size(760, 688),
        Size(760, 560),
      ]) {
        final name = '${size.width.round()} x ${size.height.round()}';
        testWidgets('split with a console and the transfers, $name', (t) async {
          final shell = await pumpConsole(t, look, size: size, textScale: 1);
          await shell.keys(_K.keyS, ctrl: true, shift: true);
          expect(shell.container.read(singlePaneProvider), isFalse);
          final side = shell.container.read(activePaneProvider);
          await shell.pane(side).open(kBox);
          shell.set(jobsDockExpandedProvider, true);
          await t.pumpAndSettle();
          await shell.keys(_K.keyJ, ctrl: true);

          // Its title with the folder, its input and what it would run.
          final panel = t.getRect(find.byType(ConsolePane));
          for (final part in [find.byType(ConsoleFolderName), consoleInput()]) {
            expect(part.hitTestable(), findsOneWidget);
            expect(panel.contains(t.getRect(part).center), isTrue);
          }
          expect(shell.typing(), isTrue);
          if (dock(t) < kMinJobsDockHeight) {
            expect(find.text(_why), findsOneWidget);
          }
          expect(t.takeException(), isNull);

          // Without it the list is as large as before.
          await shell.keys(_K.keyJ, ctrl: true);
          expect(find.text(_why), findsNothing);
          expect(dock(t), greaterThanOrEqualTo(kMinJobsDockHeight));
          expect(t.takeException(), isNull);
        }, variant: shellPlatform);
      }

      testWidgets('the side in use keeps its place when the console opens and '
          'the transfers fold', (t) async {
        final shell = await pumpConsole(
          t,
          look,
          size: const Size(1280, 600),
          textScale: 1,
        );
        shell.set(jobsDockExpandedProvider, true);
        await shell.keys(_K.keyS, ctrl: true, shift: true);
        await shell.pane(1).open(kBox);
        await t.pumpAndSettle();
        final before = t.element(find.text('lake.jpg').first);
        await shell.keys(_K.keyJ, ctrl: true);
        expect(dock(t), kFoldedJobsDockHeight);
        shell.set(jobsDockExpandedProvider, false);
        await t.pumpAndSettle();
        expect(find.byType(ConsolePane), findsOneWidget);
        expect(shell.state(1).remote, kBox);
        expect(before.mounted, isTrue, reason: 'the same list as before');
      }, variant: shellPlatform);
    });
  }

  testWidgets('a console on the side that is not shown leaves the transfers as '
      'they are', (t) async {
    final shell = await pumpConsole(
      t,
      'airclone',
      size: const Size(760, 560),
      textScale: 1,
    );
    await shell.keys(_K.keyS, ctrl: true, shift: true);
    await shell.pane(1).open(kBox);
    shell.set(jobsDockExpandedProvider, true);
    await t.pumpAndSettle();
    expect(fit(shell), SidesFit.oneAtATime);
    final list = dock(t);
    await shell.keys(_K.keyJ, ctrl: true);
    expect(dock(t), kFoldedJobsDockHeight);
    shell.set(activePaneProvider, 0);
    await t.pumpAndSettle();
    expect(find.byType(ConsolePane), findsNothing);
    expect(dock(t), list);
    shell.set(activePaneProvider, 1);
    await t.pumpAndSettle();
    expect(find.byType(ConsolePane), findsOneWidget);
    expect(dock(t), kFoldedJobsDockHeight);
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  testWidgets('one above the other, the side with a console has the room for '
      'it', (t) async {
    final shell = await pumpConsole(
      t,
      'linux',
      size: const Size(760, 560),
      textScale: 1,
    );
    await shell.keys(_K.keyS, ctrl: true, shift: true);
    await shell.pane(1).open(kBox);
    await t.pumpAndSettle();
    await shell.keys(_K.keyJ, ctrl: true);
    expect(fit(shell), SidesFit.stacked);
    expect(
      t.getSize(find.byKey(const ValueKey('console'))).height,
      greaterThanOrEqualTo(kMinConsoleHeight),
    );
  }, variant: shellPlatform);

  testWidgets('Windows Style: words go before buttons do', (t) async {
    final shell = await pumpConsole(t, 'explorer', dual: true);
    bool has(String id) => find.byKey(ValueKey(id)).evaluate().isNotEmpty;
    bool worded(String id, Pattern word) => find
        .descendant(
          of: find.byKey(ValueKey(id)),
          matching: find.textContaining(word),
        )
        .evaluate()
        .isNotEmpty;
    await t.tap(find.text('lake.jpg').first);
    var words = 0, noNames = 0, bare = 0;
    for (var width = 1500.0; width >= 780; width -= 40) {
      await shell.resize(Size(width, 800));
      await t.pumpAndSettle();
      final reason = '$width';
      expect(has('console'), isTrue, reason: reason);
      final names =
          worded('console', 'Console') || worded('details', 'Details');
      final across = worded('copyToOther', 'Copy');
      if (names) expect(across, isTrue, reason: reason);
      if (names || across) {
        words++;
        for (final id in ['rename', 'share', 'sort', 'view', 'transfer']) {
          expect(has(id), isTrue, reason: '$reason $id');
        }
      }
      if (!names && across) noNames++;
      if (!names && !across && has('rename') && has('share')) bare++;
    }
    expect([words, noNames, bare], everyElement(greaterThan(0)));
  }, variant: shellPlatform);
}
