/// What rows of different heights must not break, in Windows Style and macOS
/// Style: scrolling to a row, the keyboard, dragging, and the one-line places
/// where the name of a remote is the last thing to give way.
library;

import 'dart:io';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/ui/command_palette.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane_label.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane_row.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_row_crumbs.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_row_search.dart';
import 'package:airclone/src/ui/explorer/explorer_tabs_tab.dart';
import 'package:airclone/src/state/transfers_list.dart';
import 'package:airclone/src/ui/mac/mac_item.dart';
import 'package:airclone/src/ui/mac/mac_path_bar.dart';
import 'package:airclone/src/ui/mac/mac_sidebar.dart';
import 'package:airclone/src/ui/mac/mac_sidebar_row.dart';
import 'package:airclone/src/ui/mobile_home.dart';
import 'package:airclone/src/ui/layout_kit/places.dart';
import 'package:airclone/src/ui/overflow_name.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/explorer_shot.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';
import 'support/whole_names.dart';

/// With `--dart-define=shots=true` pictures are left in build/explorer_shots.
const _shots = bool.fromEnvironment('shots');

/// Too long for two lines in a narrow side bar.
const _longest =
    'Accounting-and-invoices_offsite-archive_Frankfurt-region_2026';

/// Short and long ones, so that the rows are not all as high.
final _many = [
  ...kLongRemotes,
  const Remote(name: _longest, type: 's3', fs: 'longest:'),
  for (var i = 10; i < 107; i++)
    Remote(
      name: i.isEven ? 'cloud$i' : 'S3-EXAMPLENAS${i}_archive-disk-c$i',
      type: 's3',
      fs: 'r$i:',
    ),
];

/// As many, and all of them fit.
final _short = [
  for (var i = 0; i < 100; i++) Remote(name: 'c$i', type: 's3', fs: 'r$i:'),
];

/// The jobs without the poll of the engine.
class _Jobs extends JobsController {
  @override
  List<Job> build() => const [];
}

Future<Shell> _pump(
  WidgetTester t,
  AppLayout layout, {
  Size size = const Size(1280, 700),
  double text = 1,
  Brightness brightness = Brightness.light,
  Remote? open,
  List<Remote>? remotes,
  Map<String, Object> prefs = const {},
}) async {
  final all = <String, Object>{
    'layout_desktop': layout.name,
    'show_experimental_layouts': true,
    'mac_enter_hint_seen': true,
    ...prefs,
  };
  SharedPreferences.setMockInitialValues(all);
  final loaded = await loadLayoutPreferences();
  return pumpShell(
    t,
    skin: layout.defaultSkin,
    brightness: brightness,
    size: size,
    open: open,
    textScale: text,
    prefs: all,
    overrides: [
      layoutPreferencesProvider.overrideWithValue(loaded),
      deviceFormProvider.overrideWith(_Desktop.new),
      remotesProvider.overrideWith((_) => remotes ?? _many),
      jobsControllerProvider.overrideWith(_Jobs.new),
    ],
  );
}

class _Desktop extends DeviceFormController {
  @override
  DeviceForm build() => DeviceForm.desktop;
}

String _pins(List<String> names) =>
    '[${[for (final n in names) '{"name":"$n","type":"s3","fs":"$n:","path":"","isLocal":false}'].join(',')}]';

void main() {
  setUpAll(() async {
    if (!_shots) return loadNameFonts();
    await loadMacFonts();
    // Under the names of fonts that the looks fall back on.
    final chinese = File(r'C:\Windows\Fonts\msyh.ttc');
    if (!chinese.existsSync()) return;
    final bytes = ByteData.sublistView(chinese.readAsBytesSync());
    for (final family in ['Inter', '.AppleSystemUIFont']) {
      await (FontLoader(family)..addFont(Future.value(bytes))).load();
    }
  });

  Finder row(String name) => find.ancestor(
    of: find.descendant(
      of: find.byType(ExplorerNavPane),
      matching: find.text(name),
    ),
    matching: find.byType(ExplorerNavPaneRow),
  );

  testWidgets('Windows Style: the keyboard brings all of a high row in sight', (
    t,
  ) async {
    final shell = await _pump(t, AppLayout.explorer);
    shell.set(explorerNavWidthProvider, 170.0);
    await t.pumpAndSettle();
    final pane = t.getRect(find.byType(ExplorerNavPane));
    // Icons are in the middle of a row, a high one or a low one.
    double iconUnder(String name) =>
        t
            .getCenter(
              find
                      .descendant(of: row(name), matching: find.byType(Icon))
                      .evaluate()
                      .isEmpty
                  ? row(name)
                  : find
                        .descendant(of: row(name), matching: find.byType(Icon))
                        .last,
            )
            .dy -
        t.getCenter(row(name)).dy;
    final low = t.getSize(row('cloud10')).height;
    expect(t.getSize(row(kLongNames[0])).height, low, reason: 'two lines');
    expect(t.getSize(row(_longest)).height, greaterThan(low + 10));
    for (final name in ['cloud10', kLongNames[0], _longest]) {
      expect(iconUnder(name), closeTo(0, .6), reason: name);
    }

    // Not with a press, which gives the keyboard to the files.
    FocusManager.instance.rootScope.descendants
        .firstWhere((n) => n.debugLabel == 'Navigation pane')
        .requestFocus();
    await t.pumpAndSettle();
    for (final key in [
      for (var i = 0; i < 25; i++) LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.pageDown,
      LogicalKeyboardKey.pageDown,
      for (var i = 0; i < 25; i++) LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.pageUp,
      LogicalKeyboardKey.end,
    ]) {
      await t.sendKeyEvent(key);
      await t.pumpAndSettle();
      final ring = find.byWidgetPredicate(
        (w) => w is ExplorerNavPaneRow && w.ring,
      );
      expect(ring, findsOneWidget, reason: key.debugName);
      final at = t.getRect(ring);
      expect(at.top, greaterThanOrEqualTo(pane.top - .01));
      expect(at.bottom, lessThanOrEqualTo(pane.bottom + .01));
    }
  }, variant: shellPlatform);

  testWidgets('dragging the edge over 100 remotes stays quick', (t) async {
    for (final (layout, remotes) in [
      (AppLayout.explorer, _many),
      (AppLayout.mac, _many),
      (AppLayout.explorer, _short),
      (AppLayout.mac, _short),
    ]) {
      final shell = await _pump(t, layout, remotes: remotes);
      // Once before, so that the first layout does not pay for the compiler.
      for (var w = 372.0; w > 170; w -= 10) {
        shell
          ..set(explorerNavWidthProvider, w)
          ..set(sidebarWidthProvider, w);
        await t.pump(const Duration(milliseconds: 16));
      }
      // Build, layout and paint of the frames, without what is checked here.
      final watch = Stopwatch();
      for (var w = 170.0; w < 370; w += 5) {
        shell
          ..set(explorerNavWidthProvider, w)
          ..set(sidebarWidthProvider, w);
        watch.start();
        await t.pump(const Duration(milliseconds: 16));
        watch.stop();
        expect(t.takeException(), isNull);
        // No frame shows a name that does not fit yet.
        for (final e in find.byType(OverflowName).evaluate()) {
          final box = e.renderObject! as RenderOverflowName;
          expect(box.inked.right, lessThanOrEqualTo(box.size.width + 1));
          expect(box.inked.bottom, lessThanOrEqualTo(box.size.height + 1));
        }
      }
      debugPrint(
        '${layout.name}, ${remotes == _many ? 'long' : 'short'} names: '
        '${watch.elapsedMilliseconds / 40} ms a frame',
      );
      // Far more than it takes, as this runs unoptimized and beside others.
      expect(watch.elapsedMilliseconds / 40, lessThan(400));
    }
  }, variant: shellPlatform);

  testWidgets('Windows Style: the address gives up folders before the remote', (
    t,
  ) async {
    final remote = kLongRemotes.first;
    final shell = await _pump(t, AppLayout.explorer, open: remote);
    await shell
        .pane(0)
        .goTo(remote, 'One folder/Second one/And a third/Photos');
    Finder crumb(String text) => find.descendant(
      of: find.byType(ExplorerCrumbs),
      matching: find.text(text),
    );
    for (final width in [1280.0, 1000.0, 800.0, 700.0]) {
      await shell.resize(Size(width, 700));
      expect(crumb(remote.name), findsOneWidget, reason: '$width');
      expect(crumb('Photos'), findsOneWidget, reason: '$width');
    }
    expect(crumb('This PC'), findsNothing);
    expect(crumb('Second one'), findsNothing);
    // Not even then: it keeps its end, and the tooltip has all of it.
    await shell.resize(const Size(620, 700));
    expect(crumb(remote.name), findsNothing);
    final cut = find.descendant(
      of: find.byType(ExplorerCrumbs),
      matching: find.byTooltip(remote.name),
    );
    expect(cut, findsOneWidget);
    expect(
      t
          .widget<Text>(find.descendant(of: cut, matching: find.byType(Text)))
          .data,
      endsWith('c1'),
    );
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  test('crumbs: This PC, the middle, the open folder, and then the remote', () {
    List<int> fit(List<double> w, double room) =>
        explorerFitCrumbs(w, room, more: 28, least: 60);
    List<double> widths() => [80, 200, 90, 90, 120];
    expect(fit(widths(), 580), isEmpty);
    expect(fit(widths(), 560), [0]);
    expect(fit(widths(), 480), [0, 2]);
    expect(fit(widths(), 360), [0, 2, 3]);
    var w = widths();
    expect(fit(w, 300), [0, 2, 3]);
    expect(w[1], 200);
    expect(w[4], 72);
    w = widths();
    fit(w, 250);
    expect((w[1], w[4]), (162, 60));
  });

  testWidgets('a tab grows to the name of a remote, and keeps its end', (
    t,
  ) async {
    final long = kLongNames.first;
    final shell = await _pump(
      t,
      AppLayout.explorer,
      open: kLongRemotes.first,
      text: 1.3,
    );
    Finder inTab(Finder what) =>
        find.descendant(of: find.byType(ExplorerTabChip), matching: what);
    expect(inTab(find.text(long)), findsOneWidget);
    expect(t.getSize(find.byType(ExplorerTabChip)).width, greaterThan(215));
    // No room at all: then the middle goes.
    await shell.resize(const Size(640, 700));
    expect(t.takeException(), isNull);
    final label = t.widget<Text>(
      find
          .descendant(
            of: inTab(find.byType(ExplorerPlaceLabel)),
            matching: find.byType(Text),
          )
          .first,
    );
    expect(label.data, endsWith('c1'));
  }, variant: shellPlatform);

  testWidgets('macOS Style: the path bar keeps the name of the remote', (
    t,
  ) async {
    final remote = kLongRemotes.first;
    final shell = await _pump(t, AppLayout.mac, open: remote);
    await shell
        .pane(0)
        .goTo(remote, 'One folder/Second one/And a third/Photos');
    await shell.resize(const Size(620, 700));
    final inBar = find.descendant(
      of: find.byType(MacPathBar),
      matching: find.text(remote.name),
    );
    expect(inBar, findsOneWidget);
    expect(find.byType(MacName), findsWidgets);
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  testWidgets('macOS Style: a favorite is dropped between rows of any height', (
    t,
  ) async {
    final names = [
      for (final n in kLongNames) '$n-of-the-office-in-Frankfurt_2026',
      'short',
    ];
    final shell = await _pump(
      t,
      AppLayout.mac,
      remotes: const [kBox],
      prefs: {'bookmarks': _pins(names)},
    );
    shell.set(sidebarWidthProvider, 160.0);
    await t.pumpAndSettle();
    Finder pin(String n) => find.descendant(
      of: find.byType(MacSidebar),
      matching: find.widgetWithText(MacSidebarRow, n),
    );
    expect(
      t.getSize(pin(names[0])).height,
      greaterThan(t.getSize(pin('short')).height + 10),
    );
    // Onto the lower half of the second row: behind it.
    final from = t.getCenter(pin('short'));
    final to = t.getRect(pin(names[1]));
    final drag = await t.startGesture(from, kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(0, -20));
    await drag.moveTo(Offset(from.dx, to.bottom - 4));
    await t.pump();
    await drag.up();
    await t.pumpAndSettle();
    expect(
      [
        for (final p in shell.container.read(pinnedPlacesProvider)) p.label,
      ].take(4),
      [names[0], names[1], 'short', names[2]],
    );
  }, variant: shellPlatform);

  testWidgets('the command palette: whole names, and the keyboard follows', (
    t,
  ) async {
    t.view.physicalSize = const Size(330, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(Skin.windows, Brightness.light),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showCommandPalette(context, [
              for (final r in _many.take(30))
                PaletteAction(label: r.name, icon: Icons.cloud, run: () {}),
            ]),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expectWholeNames(t);
    final list = t.getRect(find.byType(SingleChildScrollView).last);
    for (var i = 1; i < 30; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      final at = t.getRect(find.text(_many[i].name));
      expect(at.top, greaterThanOrEqualTo(list.top));
      expect(at.bottom, lessThanOrEqualTo(list.bottom));
    }
  }, variant: shellPlatform);

  for (final layout in [AppLayout.explorer, AppLayout.mac]) {
    for (final width in [1280.0, 420.0]) {
      testWidgets('${layout.name}, ${width.round()} wide: transfers', (
        t,
      ) async {
        final [from, to, _] = kLongNames;
        final shell = await _pump(
          t,
          layout,
          size: Size(width, 760),
          remotes: kLongRemotes,
        );
        final jobs = shell.container.read(jobsControllerProvider.notifier);
        // Of two kinds, so that they are two rows.
        for (final (type, source, dest) in [
          (JobType.copy, '$from:', '$to:Copy'),
          (JobType.move, '$from:a.txt', '$to:a.txt'),
        ]) {
          final id = jobs.add(type: type, source: source, dest: dest).id;
          jobs.markDone(id, JobStatus.success);
        }
        shell.container.read(transfersListProvider.notifier).open();
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expectWholeNames(
          t,
          names: find.byType(MobileHomeScreen).evaluate().isEmpty
              ? ['Copied $from', '$from to $to']
              // macOS Style has no form for so narrow a window yet.
              : ['$from:  \u2192  $to:Copy'],
        );
      }, variant: shellPlatform);
    }
  }

  testWidgets('Windows Style: the search box cuts no name', (t) async {
    await _pump(t, AppLayout.explorer, open: kLongRemotes.first, text: 1.3);
    final hint = find.descendant(
      of: find.byType(ExplorerSearchBox),
      matching: find.byWidgetPredicate(
        (w) => w is Text && (w.data ?? '').startsWith('Search'),
      ),
    );
    expect(t.widget<Text>(hint).data, 'Search');
  }, variant: shellPlatform);

  if (!_shots) return;
  const names = [
    'BOXNAS1',
    'AB1234-EXAMPLENET',
    'AB1234-EXAMPLENET_media',
    'gdrive',
    'onedrive',
    ...kLongNames,
    'S3-HOME_photos-example-cloud',
    _longest,
    '\u516c\u53f8\u6587\u4ef6\u5907\u4efd\u7b2c\u4e8c\u4efd\u5b58'
        '\u6863\u4e0a\u6d77\u529e\u516c\u5ba4\u670d\u52a1\u5668',
  ];
  for (final layout in [AppLayout.explorer, AppLayout.mac]) {
    for (final brightness in Brightness.values) {
      for (final text in [1.0, 2.0]) {
        testWidgets('pictures: ${layout.name}, ${brightness.name}, $text', (
          t,
        ) async {
          final shell = await _pump(
            t,
            layout,
            brightness: brightness,
            text: text,
            size: const Size(1000, 720),
            open: kLongRemotes[1],
            remotes: [
              for (final n in names) Remote(name: n, type: 's3', fs: '$n:'),
            ],
            prefs: {
              'bookmarks': _pins([kLongNames[2]]),
            },
          );
          for (final (name, w) in [
            ('least', 160.0),
            ('default', layout == AppLayout.mac ? 200.0 : 240.0),
          ]) {
            shell
              ..set(explorerNavWidthProvider, w)
              ..set(sidebarWidthProvider, w);
            await t.pumpAndSettle();
            final percent = (text * 100).round();
            await explorerShot(
              t,
              'names/${layout.name}_${name}_${brightness.name}_$percent',
              whole: true,
            );
          }
        }, variant: shellPlatform);
      }
    }
  }
}
