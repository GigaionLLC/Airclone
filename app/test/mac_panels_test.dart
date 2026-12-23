/// What floats in the window of the macOS Style layout has room at every size
/// of window and text, and gives way to what the narrow window has.
library;

import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/mac/mac_info.dart';
import 'package:airclone/src/ui/mac/mac_quick_look.dart';
import 'package:airclone/src/ui/mac/mac_style.dart';
import 'package:airclone/src/ui/mac/mac_toolbar.dart';
import 'package:airclone/src/ui/mac/mac_transfers_popover.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_look_client.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

class _Jobs extends JobsController {
  @override
  List<Job> build() => [
    for (final (id, status) in [
      (1, JobStatus.running),
      (2, JobStatus.failed),
      (3, JobStatus.queued),
    ])
      Job(
        id: id,
        type: JobType.values[id],
        source: 'work:A folder with a long name/a file with a long name $id',
        dest: 'box:$id/a file with a long name $id',
        status: status,
        bytes: 1 << 20,
        total: 4 << 20,
        speedBps: 1e6,
        error: status == JobStatus.failed ? 'permission denied' : null,
        rcMethod: 'operations/copyfile',
        rcParams: const {},
      ),
  ];
}

void main() {
  for (final text in [.5, 1.0]) {
    // The letters of the test font are twice as wide as real ones.
    testWidgets('no panel is cut off, text at ${(text * 200).round()}%', (
      t,
    ) async {
      final shell = await pumpMac(
        t,
        client: LookClient(),
        textScale: text,
        overrides: [jobsControllerProvider.overrideWith(_Jobs.new)],
      );
      shell.set(previewPaneVisibleProvider, true);
      for (final size in const [
        Size(1280, 800),
        Size(700, 480),
        Size(600, 480),
      ]) {
        await shell.resize(size);
        final reason = '$size at $text';
        for (final names in [
          ['a.txt'],
          ['Photos'],
          ['Photos', 'a.txt', 'd.bin'],
        ]) {
          shell.pane(0).clearSelection();
          names.forEach(shell.pane(0).toggleSelect);
          AppCommands.preview.call(shell.scope());
          AppCommands.getInfo.call(shell.scope());
          await t.pump();
          await t.pump(MacStyle.keyWait);
          await t.pumpAndSettle();
          expect(t.takeException(), isNull, reason: '$reason $names');
          for (final panel in [MacQuickLookPanel, MacInfoPanel]) {
            final box = t.getRect(find.byType(panel));
            expect(
              (Offset.zero & size).contains(box.topLeft) &&
                  box.right <= size.width &&
                  box.bottom <= size.height,
              isTrue,
              reason: '$reason $names $panel $box',
            );
          }
          await shell.press(LogicalKeyboardKey.escape);
          expect(find.byType(MacInfoPanel), findsNothing);
          shell.container.read(macQuickLookProvider.notifier).close();
          await t.pumpAndSettle();
        }
        // The button, or its line in the (...) menu.
        final button = find.byTooltip(RegExp('^Transfers'));
        if (button.evaluate().isEmpty) {
          await t.tap(find.byType(MacMoreButton));
          await t.pumpAndSettle();
          await t.tap(find.textContaining('Transfers: '));
        } else {
          await t.tap(button);
        }
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: reason);
        final list = t.getRect(find.byType(MacTransfersPopover));
        expect(list.right, lessThanOrEqualTo(size.width), reason: reason);
        expect(list.bottom, lessThanOrEqualTo(size.height), reason: reason);
        await shell.press(LogicalKeyboardKey.escape);
      }
    }, variant: shellPlatform);
  }

  testWidgets('a window too narrow for them has the ones of Airclone', (
    t,
  ) async {
    final shell = await pumpMac(t, client: LookClient());
    shell.pane(0).selectOnly('a.txt');
    AppCommands.preview.call(shell.scope());
    await t.pumpAndSettle();
    await shell.resize(const Size(590, 800));
    expect(find.byType(MacQuickLookPanel), findsNothing);
    showMacInfo(shell.scope());
    await t.pumpAndSettle();
    expect(shell.container.read(macInfoProvider), isEmpty);
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  testWidgets('a file that gets another name does not move the selection on', (
    t,
  ) async {
    final client = LookClient();
    final shell = await pumpMac(t, client: client);
    shell.pane(0).selectOnly('a.txt');
    AppCommands.preview.call(shell.scope());
    await t.pumpAndSettle();
    final rows = client.folders!['']!;
    rows
      ..removeWhere((e) => e['Path'] == 'a.txt')
      ..add(LookClient.entry('new.txt'));
    await shell.pane(0).refresh();
    await t.pumpAndSettle();
    expect(shell.state(0).hasSelection, isFalse);
    expect(find.text('Nothing selected'), findsWidgets);
  }, variant: shellPlatform);
}
