import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/bandwidth_controller.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/ui/explorer/explorer_form.dart';
import 'package:airclone/src/ui/explorer/explorer_status_bar.dart';
import 'package:airclone/src/ui/explorer/explorer_transfers.dart';
import 'package:airclone/src/ui/explorer/explorer_transfers_parts.dart';
import 'package:airclone/src/ui/format.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/explorer_shot.dart';

const _drive = Remote(name: 'work', type: 'drive', fs: 'work:');

RcloneFile _file(String name, {int size = 2048, bool dir = false}) =>
    RcloneFile.fromJson({
      'Name': name,
      'Path': name,
      'IsDir': dir,
      'Size': dir ? -1 : size,
    });

final _entries = [
  _file('Photos', dir: true),
  for (var i = 0; i < 11; i++) _file('note $i.txt'),
];

class _Pane extends BrowserController {
  _Pane(this.start);
  final BrowserState start;

  @override
  BrowserState build() => start;

  @override
  void setViewMode(ViewMode mode) => state = state.copyWith(viewMode: mode);
}

class _Jobs extends JobsController {
  _Jobs(this.start);
  final List<Job> start;
  @override
  List<Job> build() => start;
}

class _Engine extends EngineController {
  _Engine(this.phase);
  final EnginePhase phase;
  @override
  EngineUi build() => EngineUi(
    phase: phase,
    message: phase == EnginePhase.error ? 'port in use' : null,
  );
}

class _Limit extends BandwidthController {
  @override
  BandwidthState build() => const BandwidthState(rate: '10M');
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('texts', () {
    ExplorerStatusTexts of(BrowserState s) => ExplorerStatusTexts.of(s);
    final base = BrowserState(remote: _drive, entries: _entries);

    test('sizes are honest about what they leave out', () {
      final both = of(base.copyWith(selected: {'Photos', 'note 1.txt'}));
      expect(both.items, '12 items');
      expect(both.selected, '2 items selected');
      expect(both.size, 'at least 2.0 KB');
      expect(both.sizeHint, 'Not counting 1 folder');
      final folder = of(base.copyWith(selected: {'Photos'}));
      expect(folder.size, isNull, reason: 'never "0 B" for a folder');
      expect(folder.sizeHint, isNotNull);
    });

    test('an empty list is not "0 items" until it was read', () {
      const empty = BrowserState(remote: _drive);
      expect(of(empty).items, '0 items');
      expect(of(empty.copyWith(loading: true)).items, 'Loading...');
      expect(of(empty.copyWith(error: 'x')).items, 'Not loaded');
      expect(of(const BrowserState()).items, isNull);
    });

    test('filter and search count results', () {
      expect(of(base.copyWith(filter: 'note 1')).items, '2 of 12 items');
      final hits = [
        for (final e in _entries.take(3))
          SearchHit(entry: e, parentPath: 'a', relParent: 'a'),
      ];
      BrowserState search(SearchScanStatus status, {bool cut = false}) =>
          base.copyWith(
            filter: 'n',
            search: PaneSearch(
              scope: SearchScope.subfolders,
              status: status,
              hits: hits,
              scanned: 90,
              truncated: cut,
              selectedPath: 'a/note 0.txt',
            ),
          );
      final done = of(search(SearchScanStatus.done));
      expect(done.items, '3 matches');
      expect((done.selected, done.size), ('1 item selected', '2.0 KB'));
      expect(
        of(search(SearchScanStatus.done, cut: true)).items,
        '3 matches so far',
      );
      expect(of(search(SearchScanStatus.scanning)).items, 'Searching...');
      expect(of(search(SearchScanStatus.error)).items, 'Search failed');
    });
  });

  Future<ProviderContainer> pump(
    WidgetTester t, {
    double width = 1100,
    Brightness brightness = Brightness.light,
    EnginePhase phase = EnginePhase.ready,
    BrowserState? state,
    ExplorerStatusTexts? landing,
    List<Job>? jobs,
    double scale = .5, // the test font is about twice as wide as a real one
  }) async {
    t.view.physicalSize = Size(width, 200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      RepaintBoundary(
        child: ProviderScope(
          key: UniqueKey(),
          overrides: [
            browserAProvider.overrideWith(
              () => _Pane(
                state ??
                    BrowserState(
                      remote: _drive,
                      entries: _entries,
                      selected: const {'Photos', 'note 1.txt'},
                    ),
              ),
            ),
            engineControllerProvider.overrideWith(() => _Engine(phase)),
            bandwidthControllerProvider.overrideWith(_Limit.new),
            jobsControllerProvider.overrideWith(
              () => _Jobs(
                jobs ??
                    const [
                      Job(
                        id: 0,
                        type: JobType.copy,
                        source: 'work:a.txt',
                        dest: 'box:a.txt',
                        bytes: 40,
                        total: 100,
                      ),
                      Job(
                        id: 1,
                        type: JobType.move,
                        source: 'work:b.txt',
                        dest: 'box:b.txt',
                        bytes: 50,
                        total: 100,
                      ),
                    ],
              ),
            ),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.build(Skin.windows, brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: ExplorerStatusBar(landing: landing),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    return ProviderScope.containerOf(t.element(find.byType(ExplorerStatusBar)));
  }

  testWidgets('shows everything when there is room', (t) async {
    final c = await pump(t);
    for (final text in [
      '12 items',
      '2 items selected',
      'at least 2.0 KB',
      '2 transfers, 45%',
      '10 MB/s',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await t.tap(find.byTooltip('Large icons'));
    await t.pump();
    expect(c.read(browserAProvider).viewMode, ViewMode.grid);
  });

  testWidgets('the view switches know the views the pane calls one', (t) async {
    final c = await pump(t);
    bool on(String name) => t
        .widget<StatusIconButton>(
          find.ancestor(
            of: find.byTooltip(name),
            matching: find.byType(StatusIconButton),
          ),
        )
        .on!;
    final views = c.read(explorerViewProvider.notifier);
    expect(on('Details view'), isTrue);
    for (final v in [ExplorerView.tiles, ExplorerView.list]) {
      views.choose(0, v);
      await t.pump();
      expect(on('Details view'), isFalse, reason: v.name);
      await t.tap(find.byTooltip('Details view'));
      await t.pump();
      expect(on('Details view'), isTrue, reason: v.name);
      expect(views.viewOf(c.read(browserAProvider)), ExplorerView.details);
    }
  });

  testWidgets('large text makes the bar taller, not cut off', (t) async {
    await pump(t, scale: 2);
    final bar = t.getRect(find.byType(ExplorerStatusBar));
    final text = t.getRect(find.text('12 items'));
    expect(bar.height, greaterThan(ExplorerSizing.mouse.statusBar));
    expect(bar.expandToInclude(text), bar);
  });

  testWidgets('gives up parts in order and never overflows', (t) async {
    await pump(t, width: 420, phase: EnginePhase.error);
    expect(find.text('at least 2.0 KB'), findsNothing);
    expect(find.byTooltip('Details view'), findsNothing);
    for (final w in [900.0, 700.0, 560.0, 420.0, 360.0, 300.0]) {
      for (final scale in [.5, 1.0]) {
        await pump(t, width: w, scale: scale, phase: EnginePhase.error);
        expect(t.takeException(), isNull, reason: '$w at $scale');
        // What stays: the transfers, the limit and the engine's trouble.
        expect(find.byType(ExplorerTransferChip), findsOneWidget);
        expect(find.byTooltip('Bandwidth limit'), findsOneWidget);
        expect(find.byTooltip('Engine error\nport in use'), findsOneWidget);
      }
    }
  });

  testWidgets('names the engine only while it is not ready', (t) async {
    await pump(t, phase: EnginePhase.starting);
    expect(find.text('Engine starting...'), findsOneWidget);
    await pump(t);
    expect(find.textContaining('Engine'), findsNothing);
  });

  testWidgets('a landing page has its own counts and no views', (t) async {
    await pump(t, landing: ExplorerStatusTexts.landing(items: 5, selected: 1));
    expect(find.text('5 items'), findsOneWidget);
    expect(find.text('1 item selected'), findsOneWidget);
    expect(find.byTooltip('Large icons'), findsNothing);
  });

  test('numbers and rates are written for people', () {
    expect(groupedNumber(999), '999');
    expect(groupedNumber(1234567), '1,234,567');
    expect(rateLabel('1M'), '1 MB/s');
    expect(rateLabel('512k'), '512 KB/s');
    expect(rateLabel('1.5Mi'), '1.5 MB/s');
    expect(rateLabel('10M:1M'), '10M:1M/s');
    expect(
      ExplorerStatusTexts.landing(items: 5000, selected: 1200).items,
      '5,000 items',
    );
  });

  testWidgets('the menu of the bandwidth limit leaves the bar in sight', (
    t,
  ) async {
    await pump(t);
    t.view.physicalSize = const Size(1100, 600);
    await t.pumpAndSettle();
    await t.tap(find.text('10 MB/s'));
    await t.pumpAndSettle();
    final bar = t.getRect(find.byType(ExplorerStatusBar));
    final last = t.getRect(find.text('Schedule...'));
    final first = t.getRect(find.text('Unlimited'));
    expect(last.bottom, lessThan(bar.top));
    // Six limits and the schedule, in rows as high as in every other menu.
    expect(last.top - first.top, lessThan(6 * 36));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Schedule...'), findsNothing);
  });

  testWidgets('has names for screen readers', (t) async {
    final handle = t.ensureSemantics();
    await pump(t, phase: EnginePhase.error);
    expect(find.bySemanticsLabel('Engine error. port in use'), findsOneWidget);
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('pictures', (t) async {
    await t.runAsync(loadExplorerFonts);
    for (final b in Brightness.values) {
      await pump(t, brightness: b, scale: 1);
      await explorerShot(t, 'status_bar_${b.name}');
      await pump(
        t,
        brightness: b,
        scale: 1,
        width: 700,
        phase: EnginePhase.error,
        jobs: const [
          Job(
            id: 0,
            type: JobType.copy,
            source: 'work:a.txt',
            dest: 'box:a.txt',
            status: JobStatus.failed,
          ),
        ],
      );
      await explorerShot(t, 'status_bar_700_${b.name}');
    }
  });
}
