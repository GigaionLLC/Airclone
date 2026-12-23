/// The jobs in the Linux Style layout: what the one line says and in which
/// order, that it is always in sight, and what its bubble can do.
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/bandwidth_controller.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/engine_gate.dart';
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/layout_kit/transfers.dart';
import 'package:airclone/src/ui/linux/linux_bottom_bar.dart';
import 'package:airclone/src/ui/linux/linux_bubble.dart';
import 'package:airclone/src/ui/linux/linux_header.dart';
import 'package:airclone/src/ui/linux/linux_jobs_bubble.dart';
import 'package:airclone/src/ui/linux/linux_jobs_row.dart';
import 'package:airclone/src/ui/linux/linux_sidebar.dart';
import 'package:airclone/src/ui/linux/linux_sidebar_row.dart';
import 'package:airclone_rc/airclone_rc.dart' show RcloneClient;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

const _mb = 1024 * 1024;

Job _job(
  int id, {
  JobType type = JobType.copy,
  JobStatus status = JobStatus.running,
  String from = 'work:Photos',
  String to = 'box:Backup',
  int bytes = 0,
  int total = 0,
  double speed = 0,
  String? error,
}) => Job(
  id: id,
  type: type,
  source: '$from/f$id.jpg',
  dest: to.isEmpty ? '' : '$to/f$id.jpg',
  status: status,
  bytes: bytes,
  total: total,
  speedBps: speed,
  error: error,
  jobid: 100 + id,
  rcMethod: 'operations/copyfile',
  rcParams: const {},
);

/// The real controller, started with some jobs and without its poll.
class _Jobs extends JobsController {
  _Jobs(this.start);
  final List<Job> start;

  @override
  List<Job> build() => start;
  void put(List<Job> jobs) => state = jobs;
}

class _Limit extends BandwidthController {
  _Limit([this.rate = 'off']);
  final String rate;
  final asked = <String>[];

  @override
  BandwidthState build() => BandwidthState(rate: rate);
  @override
  Future<bool> setLimit(String rate) async {
    asked.add(rate);
    state = BandwidthState(rate: rate);
    return true;
  }
}

class _Engine extends EngineController {
  _Engine(this.client);
  final RcloneClient client;
  int starts = 0;

  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: client);
  void go(EnginePhase phase) => state = EngineUi(
    phase: phase,
    client: phase == EnginePhase.ready ? client : null,
  );
  @override
  Future<void> bootstrap() async => starts++;
}

void main() {
  late _Jobs jobs;
  late _Limit limit;
  late _Engine engine;

  Future<Shell> pump(
    WidgetTester t,
    List<Job> start, {
    String rate = 'off',
    Size size = const Size(1280, 800),
    Brightness brightness = Brightness.light,
  }) async {
    final client = ShellClient();
    jobs = _Jobs(start);
    limit = _Limit(rate);
    engine = _Engine(client);
    return pumpLinux(
      t,
      size: size,
      client: client,
      brightness: brightness,
      overrides: [
        jobsControllerProvider.overrideWith(() => jobs),
        bandwidthControllerProvider.overrideWith(() => limit),
        engineControllerProvider.overrideWith(() => engine),
      ],
    );
  }

  Finder row() => find.descendant(
    of: find.byType(LinuxJobsRow),
    matching: find.byType(LinuxSidebarRow),
  );
  String? says(WidgetTester t) =>
      row().evaluate().isEmpty ? null : t.widget<LinuxSidebarRow>(row()).label;
  Finder bubble(Object text) => find.descendant(
    of: find.byType(LinuxJobsBubble),
    matching: text is IconData ? find.byIcon(text) : find.text('$text'),
  );
  Future<void> settle(WidgetTester t) async {
    // A bar without a known end never comes to rest.
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester t) async {
    await t.tap(row());
    await settle(t);
    expect(find.byType(LinuxJobsBubble), findsOneWidget);
  }

  testWidgets('one line: the most urgent, and gone when there is nothing', (
    t,
  ) async {
    final shell = await pump(t, const []);
    expect(says(t), isNull);
    expect(t.getSize(find.byType(LinuxJobsRow)).height, 0);

    jobs.put([_job(1, bytes: 25, total: 100)]);
    await settle(t);
    expect(says(t), 'Copying f1.jpg');
    expect(find.byTooltip('1 transfer, 25%'), findsOneWidget);
    expect(t.getRect(row()).bottom, 795);
    expect(t.getSize(row()).height, 38);

    // A limit does not hide a job, and the other way round it is still said.
    await limit.setLimit('1M');
    await settle(t);
    expect(says(t), 'Copying f1.jpg');
    expect(find.byTooltip('1 transfer, 25%. Limit 1 MB/s'), findsOneWidget);

    jobs.put([
      _job(1, bytes: 25, total: 100),
      _job(2, status: JobStatus.failed, error: 'no'),
    ]);
    await settle(t);
    expect(says(t), '1 failed');

    engine.go(EnginePhase.needsPassword);
    await settle(t);
    expect(says(t), 'Password needed');
    engine.go(EnginePhase.ready);

    jobs.put([_job(3, status: JobStatus.success)]);
    await settle(t);
    expect(says(t), 'Limit 1 MB/s');
    await limit.setLimit('off');
    await settle(t);
    expect(says(t), 'All done');
    shell.container.read(seenTransfersProvider.notifier).markAll();
    await settle(t);
    expect(says(t), isNull);
  }, variant: shellPlatform);

  testWidgets('a failure stays until it was seen', (t) async {
    final shell = await pump(t, [
      _job(1, status: JobStatus.failed, error: 'dial tcp: i/o timeout'),
    ]);
    expect(says(t), '1 transfer failed');
    await shell.pane(0).goTo(kBox, '');
    await shell.press(_K.f9);
    await shell.press(_K.f9);
    expect(says(t), '1 transfer failed');
    await open(t);
    expect(find.textContaining('The connection failed'), findsOneWidget);
    // Still there while it is being looked at.
    expect(says(t), '1 transfer failed');
    await shell.press(_K.escape);
    await settle(t);
    expect(find.byType(LinuxJobsBubble), findsNothing);
    expect(says(t), isNull);
  }, variant: shellPlatform);

  group('in sight:', () {
    testWidgets(
      'a running job with the side bar, without it, and at 400 wide',
      (t) async {
        final shell = await pump(t, [_job(1, bytes: 25, total: 100)]);
        for (final width in const [1280.0, 960.0, 700.0]) {
          await shell.resize(Size(width, 600));
          expect(says(t), 'Copying f1.jpg', reason: '$width');
          final at = t.getRect(row());
          expect(at.top >= 0 && at.bottom <= 600, isTrue, reason: '$width');
          expect(find.byType(LinuxJobsButton), findsNothing);

          await shell.press(_K.f9);
          expect(find.byType(LinuxSidebar), findsNothing);
          final button = find.descendant(
            of: find.byType(LinuxHeader),
            matching: find.byTooltip('1 transfer, 25%'),
          );
          expect(button, findsOneWidget, reason: '$width');
          expect(
            const Rect.fromLTWH(0, 0, 2000, 46).contains(t.getCenter(button)),
            isTrue,
          );
          expect(t.getCenter(button).dx, lessThan(width));
          await shell.press(_K.f9);
        }
        // In a narrow window it is in the strip at the bottom.
        await shell.resize(const Size(400, 700));
        expect(find.byType(LinuxSidebar), findsNothing);
        final button = find.descendant(
          of: find.byType(LinuxBottomBar),
          matching: find.byTooltip('1 transfer, 25%'),
        );
        expect(button.hitTestable(), findsOneWidget);
      },
      variant: shellPlatform,
    );

    testWidgets('the button in a strip 400 wide opens the bubble', (t) async {
      final shell = await pump(t, [_job(1, bytes: 25, total: 100)]);
      await shell.press(_K.f9);
      await t.tap(find.byType(LinuxJobsButton));
      await settle(t);
      final at = t.getRect(find.byType(LinuxBubble));
      expect(at.width, 400);
      expect(at.top, greaterThan(30));
      expect(at.right, lessThanOrEqualTo(1272));
      expect(bubble('Copying f1.jpg'), findsOneWidget);
      await shell.press(_K.escape);

      final entry = OverlayEntry(
        builder: (_) => const Align(
          alignment: Alignment.bottomLeft,
          child: SizedBox(
            width: 400,
            height: 46,
            child: Material(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [LinuxJobsButton()],
              ),
            ),
          ),
        ),
      );
      addTearDown(entry.dispose);
      Overlay.of(shell.scope().context, rootOverlay: true).insert(entry);
      await settle(t);
      await t.tap(find.byType(LinuxJobsButton).last);
      await settle(t);
      // Above a strip at the bottom, inside the window.
      final low = t.getRect(find.byType(LinuxBubble));
      expect(low.left, 8);
      expect(low.bottom, lessThanOrEqualTo(766));
      await shell.press(_K.escape);
      entry.remove();
      await t.pumpAndSettle();
    }, variant: shellPlatform);

    testWidgets('a limit and a locked engine, without the side bar too', (
      t,
    ) async {
      final shell = await pump(t, const [], rate: '5M');
      expect(says(t), 'Limit 5 MB/s');
      engine.go(EnginePhase.needsPassword);
      await settle(t);
      expect(says(t), 'Password needed');
      expect(find.byType(EngineGate), findsOneWidget);
      shell.set(sidebarVisibleProvider, false);
      await settle(t);
      expect(
        find.descendant(
          of: find.byType(LinuxHeader),
          matching: find.byTooltip('The engine needs your password'),
        ),
        findsOneWidget,
      );
      engine.go(EnginePhase.ready);
      await settle(t);
      expect(find.byTooltip('Limit 5 MB/s'), findsOneWidget);
    }, variant: shellPlatform);
  });

  group('the bubble', () {
    testWidgets('stands beside its row, with an entry per job', (t) async {
      await pump(t, [
        _job(1, bytes: 4 * _mb, total: 10 * _mb, speed: 1024 * 1024),
        _job(2, status: JobStatus.queued),
        _job(9, type: JobType.delete, to: '', bytes: 3, total: 8),
      ]);
      await open(t);
      final at = t.getRect(find.byType(LinuxBubble));
      final from = t.getRect(row());
      expect(at.left, from.right - 6);
      expect(at.width, 412);
      expect(at.bottom, 792);
      expect(bubble('Copying 2 items'), findsOneWidget);
      expect(bubble('Photos to Backup'), findsOneWidget);
      expect(bubble('4.0 MB of 10 MB, 1.0 MB/s, 1 waiting'), findsOneWidget);
      expect(bubble('Deleting f9.jpg'), findsOneWidget);
      expect(bubble('3 of 8 items'), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('a failure is in it, however much is going on', (t) async {
      await pump(t, [
        for (var i = 1; i <= 14; i++)
          _job(i, to: 'box$i:Backup', from: 'w$i:P', bytes: 25, total: 100),
        _job(20, to: 'far:Backup', status: JobStatus.failed, error: 'no space'),
      ]);
      expect(says(t), '1 failed');
      await open(t);
      // Closing it counts everything as seen.
      expect(bubble('P to Backup'), findsNWidgets(11));
      expect(bubble('Photos to Backup'), findsOneWidget);
      expect(bubble('3 more in the whole list'), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('cancel stops that job only, and says what stays', (t) async {
      final shell = await pump(t, [
        _job(1, bytes: 1, total: 4),
        _job(2, status: JobStatus.queued),
        _job(9, type: JobType.move, from: 'box:Old', bytes: 1, total: 4),
      ]);
      await open(t);
      const stays = 'What was already copied stays in Backup.';
      await t.tap(find.byTooltip('Cancel. $stays'));
      await settle(t);
      expect(
        [for (final p in shell.client.sent('job/stop')) p['jobid']],
        [102, 101],
        reason: 'what waits goes first, or it would start',
      );
      expect(bubble(stays), findsOneWidget);
      final now = shell.container.read(jobsControllerProvider);
      expect(
        [for (final j in now) j.status],
        [JobStatus.canceled, JobStatus.canceled, JobStatus.running],
      );
      expect(
        find.byTooltip(
          'Cancel. What was already moved stays in Backup, the rest is still '
          'in Old.',
        ),
        findsOneWidget,
      );
      expect(shell.client.writes, isEmpty);
    }, variant: shellPlatform);

    testWidgets('pause, limit, try again, show all', (t) async {
      final shell = await pump(t, [
        _job(1, status: JobStatus.queued),
        _job(20, status: JobStatus.failed, from: 'box:A', error: 'disk full'),
        _job(21, status: JobStatus.success, from: 'box:A'),
      ]);
      await open(t);
      await t.tap(find.text('Pause'));
      await settle(t);
      expect(shell.container.read(queuePausedProvider), isTrue);
      expect(bubble('Paused'), findsOneWidget);
      await t.tap(find.text('Go on'));
      await settle(t);
      expect(shell.container.read(queuePausedProvider), isFalse);

      await t.tap(find.text('Limit: none'));
      await settle(t);
      final menu = find.byType(KitMenuPanel);
      await t.tap(find.descendant(of: menu, matching: find.text('10 MB/s')));
      await settle(t);
      expect(limit.asked, ['10M']);
      expect(bubble('Limit: 10 MB/s'), findsOneWidget);

      expect(
        bubble('f20.jpg: There is not enough space where it was going.'),
        findsOneWidget,
      );
      await t.tap(find.byTooltip('Try again'));
      await settle(t);
      final again = shell.container.read(jobsControllerProvider);
      expect([for (final j in again) j.attempts], [1, 2, 1]);

      expect(shell.container.read(jobsDockExpandedProvider), isFalse);
      await t.tap(find.text('Show all'));
      await settle(t);
      expect(find.byType(LinuxJobsBubble), findsNothing);
      expect(shell.container.read(jobsDockExpandedProvider), isTrue);
    }, variant: shellPlatform);

    testWidgets('its keys are not for the files; an engine that failed starts '
        'again from it', (t) async {
      final shell = await pump(t, [_job(1, bytes: 1, total: 4)]);
      shell.pane(0).selectOnly('alpha.txt');
      await settle(t);
      await open(t);
      await shell.press(_K.delete);
      expect(find.widgetWithText(FilledButton, 'Delete'), findsNothing);
      expect(shell.state(0).selected, {'alpha.txt'});
      jobs.put(const []);
      engine.go(EnginePhase.error);
      await settle(t);
      final before = engine.starts;
      await t.tap(bubble('Try again'));
      expect(engine.starts, before + 1);
      await shell.press(_K.escape);
      expect(shell.client.writes, isEmpty);
      expect(AppCommands.transfersPanel.isOn!(shell.scope()), isFalse);
    }, variant: shellPlatform);
  });

  test('what stays is said for every kind of job', () {
    for (final type in JobType.values) {
      final said = linuxWhatStays(KitTransfer([_job(1, type: type)]));
      expect(said, endsWith('.'), reason: '$type');
      final alone = linuxWhatStays(KitTransfer([_job(1, type: type, to: '')]));
      expect(alone, isNot(contains('in .')), reason: '$type');
    }
  });

  test('the ring is not full before the end', () {
    final c = ProviderContainer(
      overrides: [
        jobsControllerProvider.overrideWith(
          () => _Jobs([_job(1, bytes: 9999, total: 10000)]),
        ),
        bandwidthControllerProvider.overrideWith(_Limit.new),
        engineControllerProvider.overrideWith(() => _Engine(ShellClient())),
      ],
    );
    addTearDown(c.dispose);
    final news = c.read(linuxJobsNewsProvider)!;
    expect((news.mood, news.progress), (LinuxJobsMood.running, .9999));
    expect(news.more, '1 transfer, 99%');
  });
}
