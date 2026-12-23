import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/ui/explorer/explorer_command_bar_button.dart';
import 'package:airclone/src/ui/explorer/explorer_transfers.dart';
import 'package:airclone/src/ui/explorer/explorer_transfers_parts.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/explorer_names.dart';
import 'support/explorer_shot.dart';

const _mb = 1024 * 1024;

Job _job(
  int id, {
  JobType type = JobType.copy,
  JobStatus status = JobStatus.running,
  String from = 'work:Photos',
  String to = 'box:Backup',
  String? name,
  int bytes = 0,
  int total = 0,
  double speed = 0,
  String? error,
  bool replay = false,
}) => Job(
  id: id,
  type: type,
  source: '$from/${name ?? 'f$id.jpg'}',
  dest: '$to/${name ?? 'f$id.jpg'}',
  status: status,
  bytes: bytes,
  total: total,
  speedBps: speed,
  error: error,
  rcMethod: replay ? 'operations/copyfile' : null,
  rcParams: replay ? const {} : null,
);

/// The real controller without its once-a-second poll of the engine.
class _Jobs extends JobsController {
  _Jobs(this.start);
  final List<Job> start;

  @override
  List<Job> build() => start;

  void put(List<Job> jobs) => state = jobs;
}

class _Client implements RcloneClient {
  final calls = <String>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    calls.add(method);
    return const {'jobid': 7};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine extends EngineController {
  _Engine(this.client);
  final RcloneClient client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: client);
}

String _say(List<Job> jobs, {bool paused = false, Set<int> seen = const {}}) =>
    TransferSummary.of(
      [
        for (final j in jobs) ExplorerTransfer([j]),
      ],
      seen: (j) => seen.contains(j.id),
      paused: paused,
    ).text;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('what the button says', () {
    test('counts what is active and how far it is', () {
      expect(
        _say([
          _job(0, bytes: 40, total: 100),
          _job(1, bytes: 50, total: 100),
          _job(2, status: JobStatus.success, total: 900, bytes: 900),
        ]),
        '2 transfers, 45%',
      );
      // Never 100% before the end, and no number that was not measured.
      expect(_say([_job(0, bytes: 9999, total: 10000)]), '1 transfer, 99%');
      expect(_say([_job(0)]), '1 transfer');
    });

    test('says how it ended until that was seen', () {
      final done = _job(0, status: JobStatus.success);
      final failed = _job(1, status: JobStatus.failed);
      expect(_say([done]), 'All done');
      expect(_say([done, failed]), '1 transfer failed');
      expect(_say([done, failed], seen: {0, 1}), '');
      final stopped = _job(2, status: JobStatus.canceled);
      expect(_say([stopped]), 'Canceled');
      expect(_say([done, stopped]), 'Canceled', reason: 'the last one');
      expect(_say([stopped, _job(3, status: JobStatus.success)]), 'All done');
      expect(
        _say([failed, _job(2, bytes: 1, total: 4)]),
        '1 transfer, 25%, 1 failed',
      );
    });

    test('a paused queue is news once nothing runs any more', () {
      final waiting = _job(1, status: JobStatus.queued);
      expect(_say([waiting], paused: true), 'Paused, 1 waiting');
      expect(
        _say([_job(0, total: 10), waiting], paused: true),
        startsWith('2 transfers'),
      );
    });

    test('a console command is not a transfer', () {
      expect(_say([_job(0, type: JobType.command)]), '');
    });
  });

  test('progress counts items until every size is known', () {
    expect(
      transferProgress([
        _job(0, status: JobStatus.success),
        _job(1, status: JobStatus.queued),
      ]),
      0.5,
    );
    expect(
      transferProgress([
        _job(0, status: JobStatus.success, bytes: 10, total: 10),
        _job(1, bytes: 0, total: 90),
        _job(2, status: JobStatus.failed, bytes: 5, total: 100),
      ]),
      0.1,
    );
    expect(transferProgress([_job(0)]), isNull);
  });

  test('time left is not guessed while something is not measured', () {
    final running = _job(0, bytes: 50, total: 100, speed: 10);
    expect(ExplorerTransfer([running]).timeLeft?.inSeconds, 5);
    expect(
      ExplorerTransfer([running, _job(1, status: JobStatus.queued)]).timeLeft,
      isNull,
    );
  });

  test('titles name what happened', () {
    String title(List<Job> jobs) => ExplorerTransfer(jobs).title;
    const ok = JobStatus.success, bad = JobStatus.failed;
    expect(title([_job(0, name: 'a.txt')]), 'Copying a.txt');
    expect(title([_job(0), _job(1)]), 'Copying 2 items');
    expect(
      title([_job(0, status: ok), _job(1, status: bad)]),
      contains('1 of'),
    );
    expect(title([_job(0, name: 'a', status: bad)]), 'Could not copy a');
    const stopped = JobStatus.canceled;
    expect(title([_job(0, name: 'a', status: stopped)]), 'Canceled copying a');
    final half = ExplorerTransfer([
      _job(0, status: ok),
      _job(1, status: stopped),
    ]);
    expect(half.title, 'Canceled: copied 1 of 2 items');
    expect(half.canceled, isTrue, reason: 'no green tick');
    final moved = ExplorerTransfer([
      _job(0, type: JobType.move, name: 'a', from: 'work:', to: 'box:x/y'),
    ]);
    expect(moved.route, 'work to y');
    final twice = ExplorerTransfer([
      _job(0, name: 'a', from: 'work:x', to: 'work:x'),
    ]);
    expect(twice.route, 'In x', reason: 'a copy beside the original');
  });

  test('one action is one row, a later one is another', () {
    var now = DateTime(2026);
    final jobs = _Jobs(const []);
    final c = ProviderContainer(
      overrides: [
        jobsControllerProvider.overrideWith(() => jobs),
        explorerNowProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(c.dispose);
    List<List<int>> rows() => [
      for (final t in c.read(explorerTransfersProvider))
        [for (final j in t.jobs) j.id],
    ];
    expect(rows(), isEmpty);

    jobs.put([_job(0), _job(1), _job(2, to: 'box:Other')]);
    expect(rows(), [
      [0, 1],
      [2],
    ]);
    // The same folders an hour later, with the first row long finished.
    now = now.add(const Duration(hours: 1));
    jobs.put([
      _job(0, status: JobStatus.success),
      _job(1, status: JobStatus.success),
      _job(3),
    ]);
    expect(rows(), [
      [0, 1],
      [3],
    ]);
  });

  group('the panel', () {
    late _Jobs jobs;
    late _Client client;
    late int shownAll;

    Future<ProviderContainer> pump(
      WidgetTester t,
      List<Job> start, {
      Brightness brightness = Brightness.light,
      ValueChanged<KeyEvent>? shellKey,
    }) async {
      jobs = _Jobs(start);
      client = _Client();
      shownAll = 0;
      t.view.physicalSize = const Size(900, 600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        RepaintBoundary(
          child: ProviderScope(
            overrides: [
              jobsControllerProvider.overrideWith(() => jobs),
              engineControllerProvider.overrideWith(() => _Engine(client)),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.build(Skin.windows, brightness),
              home: Scaffold(
                body: Focus(
                  skipTraversal: true,
                  onKeyEvent: (_, e) {
                    shellKey?.call(e);
                    return KeyEventResult.ignored;
                  },
                  child: Align(
                    alignment: Alignment.topRight,
                    child: ExplorerTransfersButton(
                      width: 130,
                      height: 34,
                      text: const TextStyle(fontSize: 12),
                      onShowAll: () => shownAll++,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      return ProviderScope.containerOf(
        t.element(find.byType(ExplorerTransfersButton)),
      );
    }

    Finder button() => find.byType(ExplorerCommandButton);
    Future<void> open(WidgetTester t) async {
      await t.tap(button().first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
    }

    final mixed = [
      _job(0, bytes: 4 * _mb, total: 10 * _mb, speed: 1.2 * _mb),
      _job(1, status: JobStatus.queued),
      _job(2, status: JobStatus.queued),
      _job(3, to: 'gdrive:Trips', name: 'plan.pdf', status: JobStatus.success),
      _job(
        4,
        type: JobType.move,
        name: 'report.docx',
        status: JobStatus.failed,
        error: 'quota exceeded for this drive',
        replay: true,
      ),
    ];

    testWidgets('shows progress, speed, reasons and what can be done', (
      t,
    ) async {
      await pump(t, mixed);
      expect(find.text('13% \u00b7 1 failed'), findsOneWidget);
      expect(find.text('Transfers'), findsOneWidget);
      await open(t);
      expect(find.text('Copying 3 items'), findsOneWidget);
      expect(find.text('4.0 MB of 10 MB, 1.2 MB/s, 2 waiting'), findsOneWidget);
      expect(find.text('Copied plan.pdf'), findsOneWidget);
      expect(find.text('Could not move report.docx'), findsOneWidget);
      expect(find.text('quota exceeded for this drive'), findsOneWidget);

      await t.tap(find.byTooltip('Show each item'));
      await t.pump();
      expect(find.byType(TransferItemRow), findsNWidgets(3));
      expect(find.byTooltip('Cancel f1.jpg'), findsOneWidget);
    });

    testWidgets('resting the pointer on a button stops nothing', (t) async {
      final long = _job(0, bytes: 1 * _mb, total: 10 * _mb, speed: 1.0 * _mb);
      await pump(t, [long]);
      await open(t);
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(t.getCenter(find.byTooltip('Cancel')));
      await t.pump(const Duration(seconds: 2));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Cancel'), findsOneWidget, reason: 'the tooltip');
      expect(t.takeException(), isNull);

      jobs.put([_job(0, bytes: 6 * _mb, total: 10 * _mb, speed: 1.0 * _mb)]);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(t.takeException(), isNull);
      expect(find.text('60%'), findsNWidgets(2), reason: 'button and row');
    });

    testWidgets('says why in plain words, and the rest on hover', (t) async {
      const raw =
          'open C:\\a.txt: The process cannot access the file because '
          'it is being used by another process.';
      await pump(t, [_job(0, status: JobStatus.failed, error: raw)]);
      await open(t);
      expect(find.text('Another program is using the file.'), findsOneWidget);
      expect(
        find.byTooltip('Another program is using the file.\n\n$raw'),
        findsOneWidget,
      );
      expect(transferFailureText('something new'), isNull);
    });

    testWidgets('what it means for the files stays beside a known reason', (
      t,
    ) async {
      const raw = 'Method Not Allowed: 405 Method Not Allowed';
      await pump(t, [
        _job(
          0,
          status: JobStatus.failed,
          error: '$raw${Job.note}2 files were copied.',
        ),
      ]);
      await open(t);
      expect(
        find.text(
          'One of the two places can only be read, not changed. '
          '2 files were copied.',
        ),
        findsOneWidget,
      );
      for (final said in [
        'unchunked simple update failed: Conflict: 409 Conflict',
        'rmdir failed: Method Not Allowed: 405 Method Not Allowed',
        'not deleting directories as there were IO errors',
        'preallocate: file too big for remaining disk space',
      ]) {
        expect(transferFailureText(said), isNotNull, reason: said);
      }
    });

    testWidgets('it sits below its button and inside the window', (t) async {
      await pump(t, mixed);
      await open(t);
      final button = t.getRect(find.byType(ExplorerCommandButton));
      final panel = t.getRect(
        find
            .ancestor(
              of: find.text('Clear finished'),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(panel.top, button.bottom + 4);
      expect(panel.right, button.right - 8);
      expect(panel.width, 380);
    });

    testWidgets('cancel stops the waiting ones before the running one', (
      t,
    ) async {
      final c = await pump(t, mixed);
      await open(t);
      await t.tap(find.byTooltip('Cancel all of it'));
      await t.pump();
      expect([
        for (final j in c.read(jobsControllerProvider).take(3)) j.status,
      ], everyElement(JobStatus.canceled));
      expect(client.calls, isEmpty, reason: 'nothing waiting was started');
    });

    testWidgets('retry runs the failed job again in its row', (t) async {
      final c = await pump(t, mixed);
      await open(t);
      await t.tap(find.byTooltip('Retry'));
      await t.pump();
      expect(client.calls, ['operations/copyfile']);
      expect(c.read(jobsControllerProvider).last.attempts, 2);
    });

    testWidgets('only the queue can be paused', (t) async {
      final c = await pump(t, mixed);
      await open(t);
      await t.tap(find.text('Pause queue'));
      await t.pump();
      expect(c.read(queuePausedProvider), isTrue);
      expect(find.text('Resume queue'), findsOneWidget);
      jobs.put([mixed.first]);
      c.read(queuePausedProvider.notifier).toggle();
      await t.pump();
      expect(find.text('Pause queue'), findsNothing);
    });

    testWidgets('closing it counts as seen, and it can be opened again', (
      t,
    ) async {
      await pump(t, [mixed[4]]);
      expect(find.text('1 failed'), findsOneWidget);
      await open(t);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(find.text('1 failed'), findsNothing);
      await open(t);
      expect(find.text('Could not move report.docx'), findsOneWidget);
      await t.tap(find.text('Clear finished'));
      await t.pump();
      expect(find.text('No transfers'), findsOneWidget);
      await t.tap(find.text('Show all and recent activity'));
      await t.pump();
      await t.pump();
      expect(shownAll, 1);
      expect(find.text('No transfers'), findsNothing);
    });

    testWidgets('works from the keyboard and keeps keys from the shell', (
      t,
    ) async {
      final leaked = <LogicalKeyboardKey>[];
      await pump(t, mixed, shellKey: (e) => leaked.add(e.logicalKey));
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      await t.pump();
      expect(find.text('Clear finished'), findsOneWidget);
      leaked.clear();

      await t.sendKeyEvent(LogicalKeyboardKey.delete);
      await t.sendKeyEvent(LogicalKeyboardKey.backspace);
      await t.sendKeyEvent(LogicalKeyboardKey.tab); // Pause queue
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(find.text('Resume queue'), findsOneWidget);
      expect(leaked, isEmpty);

      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      await t.pump();
      expect(find.text('Clear finished'), findsNothing);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Transfers');
    });

    testWidgets('has names for screen readers', (t) async {
      final handle = t.ensureSemantics();
      await pump(t, mixed);
      expect(find.bySemanticsLabel('Transfers: 1 failed'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Transfers: 1 transfer, 13%, 1 failed'),
        findsOneWidget,
      );
      await open(t);
      expect(find.bySemanticsLabel('Transfers'), findsWidgets);
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('pictures', (t) async {
      await t.runAsync(loadExplorerFonts);
      for (final b in Brightness.values) {
        await t.pumpWidget(const SizedBox());
        await pump(t, mixed, brightness: b);
        await open(t);
        await t.tap(find.byTooltip('Show each item'));
        await t.pumpAndSettle();
        await explorerShot(t, 'transfers_panel_${b.name}');
      }
    });
  });
}
