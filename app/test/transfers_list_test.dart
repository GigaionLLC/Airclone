/// When the list of transfers opens by itself, where, and what turns that off.
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_bars.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_transfers.dart';
import 'package:airclone/src/ui/explorer/explorer_transfers.dart';
import 'package:airclone/src/ui/layout_kit/transfers_open.dart';
import 'package:airclone/src/ui/linux/linux_bottom_bar.dart';
import 'package:airclone/src/ui/linux/linux_jobs_bubble.dart';
import 'package:airclone/src/ui/linux/linux_jobs_row.dart';
import 'package:airclone/src/ui/mac/mac_transfers_popover.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/linux_rig.dart' show pumpLinux;
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

/// The real one without its poll of the engine.
class TestJobs extends JobsController {
  @override
  List<Job> build() => const [];
}

const _mode = 'open_transfers_on_start';
const _notice = 'Without the 1 link in it: inner.';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('when', () {
    late ProviderContainer c;
    late DateTime now;
    JobsController jobs() => c.read(jobsControllerProvider.notifier);
    TransfersShown shown() => c.read(transfersListProvider);
    TransfersList list() => c.read(transfersListProvider.notifier);
    int start({JobType type = JobType.copy, bool inBackground = false}) =>
        jobs()
            .add(
              type: type,
              source: 'work:a',
              dest: 'box:a',
              inBackground: inBackground,
            )
            .id;
    void end(int id, [JobStatus how = JobStatus.success]) =>
        jobs().markDone(id, how);

    setUp(() {
      now = DateTime(2026);
      c = ProviderContainer(
        overrides: [
          jobsControllerProvider.overrideWith(TestJobs.new),
          transferClockProvider.overrideWithValue(() => now),
          jobsDockExpandedProvider.overrideWith((_) => false),
        ],
      );
      c.listen(transfersListProvider, (_, _) {});
    });
    tearDown(() => c.dispose());

    test('every kind of transfer the user starts opens it', () {
      for (final type in JobType.values) {
        final id = start(type: type);
        expect(
          shown().isOpen,
          type != JobType.command,
          reason: 'a ${type.name}',
        );
        end(id);
        list().close();
        now = now.add(const Duration(minutes: 1));
      }
    });

    test(
      'what the app starts by itself does not, but trying it again does',
      () {
        final id = start(inBackground: true);
        expect(shown(), TransfersShown.closed);
        jobs().update(id, rcMethod: 'sync/copy', rcParams: const {});
        end(id, JobStatus.failed);
        jobs().beginRetry(id);
        expect(shown(), TransfersShown.byItself);
      },
    );

    test('closed stays closed until the batch is over', () {
      final first = start();
      list().close();
      final second = start();
      expect(shown(), TransfersShown.closed);
      end(first);
      end(second);
      // The next file of the same paste.
      now = now.add(const Duration(seconds: 1));
      end(start());
      expect(shown(), TransfersShown.closed);
      now = now.add(const Duration(minutes: 1));
      start();
      expect(shown(), TransfersShown.byItself);
    });

    test('not when it is off, nor beside the dock', () async {
      await c.read(openTransfersProvider.notifier).set(false);
      end(start());
      expect(shown(), TransfersShown.closed);
      await c.read(openTransfersProvider.notifier).set(true);
      now = now.add(const Duration(minutes: 1));
      c.read(jobsDockExpandedProvider.notifier).state = true;
      start();
      expect(shown(), TransfersShown.closed);
    });

    test('the choice is kept', () async {
      expect(c.read(openTransfersProvider), isTrue);
      await c.read(openTransfersProvider.notifier).set(false);
      final again = ProviderContainer();
      addTearDown(again.dispose);
      again.read(openTransfersProvider);
      await pumpEventQueue();
      expect(again.read(openTransfersProvider), isFalse);
    });
  });

  // -- In the window -----------------------------------------------------------

  Future<Shell> explorer(WidgetTester t, Size size, {double text = .5}) =>
      pumpShell(
        t,
        skin: Skin.windows,
        size: size,
        textScale: text,
        prefs: const {
          'layout_desktop': 'explorer',
          'show_experimental_layouts': true,
        },
        overrides: [jobsControllerProvider.overrideWith(TestJobs.new)],
      );
  JobsController jobsOf(Shell s) =>
      s.container.read(jobsControllerProvider.notifier);
  Future<int> start(WidgetTester t, Shell s) async {
    final id = jobsOf(
      s,
    ).add(type: JobType.copy, source: 'work:Photos', dest: 'box:Photos').id;
    jobsOf(s).update(id, bytes: 45, total: 100);
    await t.pumpAndSettle();
    return id;
  }

  final box = find.byKey(const ValueKey('open-transfers'));
  final strip = find.byKey(const ValueKey('transfers-strip'));
  final button = find.byType(ExplorerTransfersButton);

  for (final name in ['explorer', 'mac', 'linux']) {
    final jobs = [jobsControllerProvider.overrideWith(TestJobs.new)];
    Future<Shell> open(WidgetTester t, Size size) => switch (name) {
      'mac' => pumpMac(t, size: size, overrides: jobs),
      'linux' => pumpLinux(t, size: size, overrides: jobs),
      _ => explorer(t, size),
    };
    final panel = switch (name) {
      'mac' => find.byType(MacTransfersPopover),
      'linux' => find.byType(LinuxJobsBubble),
      _ => box,
    };

    testWidgets('$name: opens without the keyboard, once per batch', (t) async {
      for (final size in const [Size(1280, 800), Size(700, 600)]) {
        final s = await open(t, size);
        await t.tap(find.text('alpha.txt').last);
        await t.pumpAndSettle();
        final had = FocusManager.instance.primaryFocus;
        await start(t, s);
        expect(panel, findsOneWidget, reason: '$size');
        expect(FocusManager.instance.primaryFocus, same(had));
        final screen = Offset.zero & size;
        expect(screen.expandToInclude(t.getRect(box)), screen);
        // The arrows still go through the files.
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await t.pumpAndSettle();
        List<String> picked() => [for (final f in s.scope().files) f.name];
        expect(picked(), ['beta.txt']);
        // A press on the files closes it, and is a press on the files.
        await t.tap(find.text('gamma.txt').last);
        await t.pumpAndSettle();
        expect(panel, findsNothing);
        expect(picked(), ['gamma.txt']);
        await start(t, s);
        expect(panel, findsNothing, reason: 'closed for this batch');
        await t.pumpWidget(const SizedBox());
      }
    }, variant: shellPlatform);

    testWidgets('$name: goes when all is well, not when used', (t) async {
      final s = await open(t, const Size(1280, 800));
      final id = await start(t, s);
      await t.pump(const Duration(minutes: 1));
      expect(panel, findsOneWidget, reason: 'it still runs');
      jobsOf(s).markDone(id, JobStatus.success);
      await t.pump();
      await t.pump(KitTransfersLeave.after);
      await t.pumpAndSettle();
      expect(panel, findsNothing);
      s.container.read(jobsControllerProvider.notifier).clearFinished();
      s.container.read(transfersListProvider.notifier).open();
      await t.pumpAndSettle();
      expect(panel, findsOneWidget);
      await t.pump(const Duration(minutes: 1));
      expect(panel, findsOneWidget, reason: 'asked for');
    }, variant: shellPlatform);

    testWidgets('$name: says what was left out, and stays for it', (t) async {
      for (final size in const [Size(1280, 800), Size(700, 600)]) {
        final s = await open(t, size);
        final id = await start(t, s);
        jobsOf(s).update(id, notice: _notice);
        await t.pumpAndSettle();
        expect(find.text(_notice), findsNothing, reason: 'not before the end');
        jobsOf(s).markDone(id, JobStatus.success);
        await t.pumpAndSettle();
        await t.pump(KitTransfersLeave.after * 2);
        await t.pumpAndSettle();
        expect(find.text(_notice), findsOneWidget, reason: '$size');
        // With others: which one it is about.
        final other = jobsOf(
          s,
        ).add(type: JobType.copy, source: 'work:Notes', dest: 'box:Notes').id;
        jobsOf(s).markDone(other, JobStatus.success);
        await t.pumpAndSettle();
        expect(
          find.text('1 of them is not complete. Photos. $_notice'),
          findsOneWidget,
          reason: '$size',
        );
        jobsOf(s).clearFinished();
        await t.pumpWidget(const SizedBox());
      }
    }, variant: shellPlatform);

    testWidgets('$name: waits behind a question', (t) async {
      final s = await open(t, const Size(1280, 800));
      final home = s.scope().context;
      showDialog<void>(
        context: home,
        builder: (_) => const AlertDialog(content: Text('Replace it?')),
      ).ignore();
      await t.pumpAndSettle();
      await start(t, s);
      expect(panel, findsNothing);
      Navigator.of(home).pop();
      await t.pumpAndSettle();
      expect(panel, findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('$name: the check box turns it off', (t) async {
      final s = await open(t, const Size(1280, 800));
      await start(t, s);
      await t.tap(box);
      await t.pumpAndSettle();
      expect(panel, findsOneWidget, reason: 'it was used');
      final p = await SharedPreferences.getInstance();
      expect(p.getBool(_mode), isFalse);
    }, variant: shellPlatform);
  }

  testWidgets('narrow: the strip and the list say what was left out', (
    t,
  ) async {
    final s = await explorer(t, const Size(420, 700));
    final id = await start(t, s);
    jobsOf(s).update(id, notice: _notice);
    jobsOf(s).markDone(id, JobStatus.success);
    await t.pumpAndSettle();
    await t.pump(KitTransfersLeave.after * 2);
    await t.pumpAndSettle();
    expect(
      find.descendant(of: strip, matching: find.text(_notice)),
      findsOneWidget,
    );
    await t.tap(find.text('Show all'));
    await t.pumpAndSettle();
    expect(find.text(_notice), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('Airclone Style says what was left out', (t) async {
    final s = await pumpShell(
      t,
      overrides: [
        jobsControllerProvider.overrideWith(TestJobs.new),
        jobsDockExpandedProvider.overrideWith((_) => true),
      ],
    );
    final id = await start(t, s);
    jobsOf(s).update(id, notice: _notice);
    await t.pumpAndSettle();
    expect(find.text(_notice), findsNothing);
    jobsOf(s).markDone(id, JobStatus.success);
    await t.pumpAndSettle();
    expect(find.text(_notice), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('the button has its name, progress and failures', (t) async {
    final s = await explorer(t, const Size(1000, 700));
    await s.container.read(openTransfersProvider.notifier).set(false);
    final at = t.getRect(button);
    final id = await start(t, s);
    expect(box, findsNothing);
    Finder on(String text) =>
        find.descendant(of: button, matching: find.text(text));
    expect(on('Transfers'), findsOneWidget);
    expect(on('45%'), findsOneWidget);
    expect(t.getRect(button).right, at.right);
    jobsOf(s).markDone(id, JobStatus.failed, error: 'no');
    await t.pumpAndSettle();
    expect(on('1 failed'), findsOneWidget);
    await t.tap(button);
    await t.pumpAndSettle();
    expect(box, findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('it is the first row of the Transfer menu', (t) async {
    await explorer(t, const Size(1280, 700));
    await t.tap(find.byKey(const ValueKey('transfer')));
    await t.pumpAndSettle();
    await t.tap(find.text('Show transfers'));
    await t.pumpAndSettle();
    expect(box, findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('narrow: a strip over the bar, which covers no file', (t) async {
    final s = await explorer(t, const Size(420, 700));
    await start(t, s);
    expect(strip, findsOneWidget);
    expect(box, findsOneWidget);
    final bar = find.byType(ExplorerCompactBottomBar);
    expect(t.getRect(strip).bottom, t.getRect(bar).top);
    await t.tap(find.text('gamma.txt').last);
    await t.pumpAndSettle();
    expect(strip, findsOneWidget, reason: 'it is in nobody\'s way');
    // Also with a file selected.
    final all = find.byKey(const ValueKey('compact transfers'));
    expect(all.hitTestable(), findsOneWidget);
    await t.tap(find.byTooltip('Hide transfers'));
    await t.pumpAndSettle();
    expect(strip, findsNothing);
    await start(t, s);
    expect(strip, findsNothing);

    await t.tap(all);
    await t.pumpAndSettle();
    expect(find.byType(ExplorerCompactTransfers), findsOneWidget);
    expect(box, findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byType(ExplorerCompactTransfers), findsNothing);
    expect(strip, findsNothing);
  }, variant: shellPlatform);

  testWidgets('narrow: Transfers does not move when a file is selected', (
    t,
  ) async {
    for (final size in const [Size(360, 700), Size(560, 380)]) {
      final s = await explorer(t, size);
      final at = find.byKey(const ValueKey('compact transfers'));
      final before = t.getRect(at);
      s.pane(0).selectOnly('alpha.txt');
      await t.pumpAndSettle();
      expect(t.getRect(at), before, reason: '$size');
      await t.pumpWidget(const SizedBox());
    }
  }, variant: shellPlatform);

  testWidgets('narrow: More is at the top right, Settings one step', (t) async {
    final s = await explorer(t, const Size(360, 700));
    for (final picked in [false, true]) {
      if (picked) s.pane(0).selectOnly('alpha.txt');
      await t.pumpAndSettle();
      final more = find.byKey(const ValueKey('compact more'));
      final at = t.getRect(more);
      expect(at.right, greaterThan(350));
      expect(at.top, lessThan(20));
      await t.tap(more);
      await t.pumpAndSettle();
      for (final row in [
        'Select all',
        'Folder size',
        'Open network stream',
        'Mount',
        'Saved tasks',
        'Show transfers',
        'Command palette',
        'Keyboard shortcuts',
        'Settings',
      ]) {
        final it = find.textContaining(row, skipOffstage: false);
        if (it.evaluate().isEmpty) {
          await t.scrollUntilVisible(
            find.textContaining(row),
            150,
            scrollable: find.byType(Scrollable).last,
          );
        }
        expect(it, findsWidgets, reason: '$row, picked: $picked');
      }
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
    }
    s.pane(0).clearSelection();
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('compact settings')));
    await t.pumpAndSettle();
    expect(find.byType(SettingsContent), findsOneWidget);
    expect(find.text('Open the list when a transfer starts'), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('the macOS Style in a narrow window has the strip too', (
    t,
  ) async {
    final s = await pumpMac(
      t,
      size: const Size(420, 700),
      overrides: [jobsControllerProvider.overrideWith(TestJobs.new)],
    );
    await start(t, s);
    expect(strip, findsOneWidget);
    await t.tap(find.text('Show all'));
    await t.pumpAndSettle();
    expect(strip, findsNothing);
    expect(find.textContaining('Photos'), findsWidgets);
  }, variant: shellPlatform);

  testWidgets('Linux Style: from its button, the menu and a narrow window', (
    t,
  ) async {
    final s = await pumpLinux(
      t,
      overrides: [jobsControllerProvider.overrideWith(TestJobs.new)],
    );
    final list = find.byType(LinuxJobsBubble);
    // The button does not wait for a transfer.
    await t.tap(find.byType(LinuxJobsRow));
    await t.pumpAndSettle();
    expect(list, findsOneWidget);
    expect(box, findsOneWidget);
    // Asked for, it has the keyboard, and gives it back.
    s.pane(0).selectOnly('alpha.txt');
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.delete);
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(list, findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    expect([for (final f in s.scope().files) f.name], ['beta.txt']);

    await t.tap(find.byTooltip('Main menu'));
    await t.pumpAndSettle();
    await t.tap(find.text('Show transfers'));
    await t.pumpAndSettle();
    expect(list, findsOneWidget);
    // Choosing a limit in its menu is not a press beside it.
    await t.tap(find.text('Limit: none'));
    await t.pumpAndSettle();
    await t.tap(find.text('No limit'));
    await t.pumpAndSettle();
    expect(list, findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();

    await s.resize(const Size(400, 700));
    await start(t, s);
    expect(strip, findsOneWidget);
    expect(t.getRect(strip).bottom, t.getRect(find.byType(LinuxBottomBar)).top);
    await t.tap(find.text('beta.txt').last);
    await t.pumpAndSettle();
    expect(strip, findsOneWidget, reason: 'it is in nobody\'s way');
    await t.tap(find.text('Show all'));
    await t.pumpAndSettle();
    expect(strip, findsNothing);
    expect(list, findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(list, findsNothing);
    await t.tap(find.byType(LinuxJobsButton));
    await t.pumpAndSettle();
    expect(list, findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('Linux Style: Transfers and the main menu at every width', (
    t,
  ) async {
    final s = await pumpLinux(t);
    for (final hidden in [false, true]) {
      for (final width in [1280.0, 860.0, 700.0, 500.0, 360.0]) {
        await s.resize(Size(width, 700));
        s.set(sidebarVisibleProvider, !hidden);
        await t.pumpAndSettle();
        final why = '$width, side bar hidden: $hidden';
        final transfers = find
            .byWidgetPredicate((w) => w is LinuxJobsRow || w is LinuxJobsButton)
            .hitTestable();
        expect(transfers, findsOneWidget, reason: why);
        final menu = find.byTooltip('Main menu').hitTestable();
        expect(menu, findsOneWidget, reason: why);
        await t.tap(menu);
        await t.pumpAndSettle();
        expect(
          find.text('Settings').hitTestable(),
          findsOneWidget,
          reason: why,
        );
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: why);
      }
    }
  }, variant: shellPlatform);
}
