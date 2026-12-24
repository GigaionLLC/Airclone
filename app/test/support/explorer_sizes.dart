/// Walks the whole Explorer layout at one size of window, for the
/// `explorer_sizes_*_test.dart` files: nothing may overflow or throw, and
/// everything it can do has to be within reach.
library;

import 'dart:io';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/command_menus.dart';
import 'package:airclone/src/ui/commands/side_panes.dart';
import 'package:airclone/src/ui/explorer/explorer_command_bar.dart';
import 'package:airclone/src/ui/explorer/explorer_command_bar_button.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_home.dart';
import 'package:airclone/src/ui/explorer/explorer_details_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_form.dart';
import 'package:airclone/src/ui/explorer/explorer_menu_commands.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane_row.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_row_button.dart';
import 'package:airclone/src/ui/explorer/explorer_shell.dart';
import 'package:airclone/src/ui/explorer/explorer_this_pc.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/jobs_dock.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'explorer_compact_walk.dart';
import 'explorer_names.dart';
import 'explorer_shot.dart';
import 'shell_harness.dart';

typedef ExplorerSize = (DeviceForm device, double width, double height);

/// With `--dart-define=shots=true` every size leaves pictures behind.
const _shots = bool.fromEnvironment('shots');

/// The two tests of each size and brightness: normal text, and twice as large.
void testExplorerSizes(List<ExplorerSize> sizes) {
  for (final (device, w, h) in sizes) {
    for (final brightness in Brightness.values) {
      for (final text in const [1.0, 2.0]) {
        testWidgets(
          '${device.name} ${w.round()} x ${h.round()}, ${brightness.name}, '
          '${(text * 100).round()}% text',
          (t) async {
            await loadExplorerTestFont();
            await _walk(t, device, Size(w, h), brightness, text);
            expect(t.takeException(), isNull);
            // Gives the tooltips and the notices time to go.
            await t.pumpWidget(const SizedBox());
            await t.pump(const Duration(seconds: 5));
          },
          variant: shellPlatform,
        );
      }
    }
  }
}

/// A real font, because the one of flutter_test is about twice as wide as any
/// other, and comes with every copy of Flutter.
Future<void> loadExplorerTestFont() async {
  if (_shots) return loadExplorerFonts();
  final fonts = File(
    Platform.resolvedExecutable,
  ).parent.parent.parent.uri.resolve('material_fonts/');
  final file = Directory.fromUri(fonts).listSync().whereType<File>().firstWhere(
    (f) => f.path.toLowerCase().endsWith('roboto-regular.ttf'),
  );
  final bytes = ByteData.sublistView(file.readAsBytesSync());
  for (final family in ['Segoe UI', 'Segoe UI Variable Text']) {
    await (FontLoader(family)..addFont(Future.value(bytes))).load();
  }
}

Future<void> _walk(
  WidgetTester t,
  DeviceForm device,
  Size size,
  Brightness brightness,
  double text,
) async {
  final prefs = <String, Object>{
    'layout_${device.name}': 'explorer',
    'show_experimental_layouts': true,
  };
  SharedPreferences.setMockInitialValues(prefs);
  final loaded = await loadLayoutPreferences();
  final shell = await pumpShell(
    t,
    skin: Skin.windows,
    size: size,
    brightness: brightness,
    textScale: text,
    client: ShellClient()
      ..folders = _folders
      ..features = {'PublicLink': true, 'CleanUp': true},
    prefs: prefs,
    overrides: [
      // As the app starts: no other layout is there for a frame.
      layoutPreferencesProvider.overrideWithValue(loaded),
      deviceFormProvider.overrideWith(() => _Device(device)),
      jobsControllerProvider.overrideWith(_Busy.new),
    ],
  );
  final panes = shell.container.read(sidePanesProvider.notifier);
  final fit = ExplorerFormScope.read(
    t.element(find.byType(ExplorerFileArea).first),
  );

  Future<void> settle(String what) async {
    // Not pumpAndSettle: the transfer never ends.
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(t.takeException(), isNull, reason: what);
    if (_shots && brightness == Brightness.light || _shots && text == 1) {
      await explorerShot(
        t,
        'sizes/${device.name}_${size.width.round()}x${size.height.round()}_'
        '${brightness.name}_${text.round()}00_$what',
        whole: true,
      );
    }
  }

  // Only the forms that are done promise it.
  final done = fit.form == ExplorerForm.wide || fit.form == ExplorerForm.medium;

  await settle('folder');
  expect(find.byType(ExplorerShell), findsOneWidget);
  if (fit.touch && done) _expectTargets(t);

  // The dock is made for a desktop's width; the other forms get their own.
  if (done) {
    shell.set(jobsDockExpandedProvider, true);
    await settle('transfers');
    expect(find.byType(JobsDock), findsOneWidget);
    shell.set(jobsDockExpandedProvider, false);
  }

  shell.pane(0).selectOnly('Budget 2026.xlsx');
  await settle('selected');
  if (fit.form == ExplorerForm.compact) {
    await walkExplorerCompact(t, shell, settle);
    shell.pane(0).selectOnly('Budget 2026.xlsx');
    await settle('selected again');
  } else {
    await _expectCommands(t, size);
  }

  panes.show(SidePane.details, true);
  await settle('details');
  expect(find.byType(ExplorerDetailsPane), findsOneWidget);
  _expectInside(t, find.byType(ExplorerDetailsPane), size);
  panes.show(SidePane.details, false);
  await settle('details closed');
  expect(find.byType(ExplorerDetailsPane), findsNothing);

  final shown = panes.isShown(SidePane.navigation);
  expect(shown, fit.docksNav);
  panes.show(SidePane.navigation, true);
  await settle('navigation');
  expect(find.byType(ExplorerNavPane), findsOneWidget);
  _expectInside(t, find.byType(ExplorerNavPane), size);
  if (fit.touch) {
    for (final row in find.byType(ExplorerNavPaneRow).evaluate()) {
      expect(row.size!.height, greaterThanOrEqualTo(44));
    }
  }
  panes.show(SidePane.navigation, shown);

  // Several tabs, and a split where there is room for one.
  final win = shell.container.read(windowTabsProvider.notifier);
  for (var i = 0; i < 5; i++) {
    win.openNew(remote: kBox, path: 'Project plans');
  }
  shell.set(singlePaneProvider, false);
  await settle('split, with nothing on the new side');
  await shell.pane(1).open(kBox);
  await settle('split');
  if (shell.container.read(sidePanesProvider).sides.both) {
    expect(find.byType(ExplorerFileArea), findsNWidgets(2));
    shell.pane(shell.container.read(activePaneProvider)).selectAll();
    await settle('split selected');
    // The most there can be in it at once.
    if (done) {
      panes.show(SidePane.details, true);
      if (fit.docksNav) panes.show(SidePane.navigation, true);
      shell.set(jobsDockExpandedProvider, true);
      await settle('everything');
      // With large text that can leave room for one side only.
      final both = shell.container.read(sidePanesProvider).sides.both;
      expect(find.byType(ExplorerFileArea), findsNWidgets(both ? 2 : 1));
      shell.set(jobsDockExpandedProvider, false);
      panes.show(SidePane.details, false);
    }
  } else {
    // One side at a time.
    expect(find.byType(ExplorerFileArea), findsOneWidget);
  }
  shell.set(singlePaneProvider, true);

  shell.pane(0).goHome();
  await settle('this pc');
  expect(
    fit.form == ExplorerForm.compact && fit.touch
        ? find.byType(ExplorerCompactHome)
        : find.byType(ExplorerThisPc),
    findsOneWidget,
  );
  if (fit.touch && done) _expectTargets(t);
  // Whole, not with its middle left out.
  if (done) expect(find.text('3.0 KB free of 4.0 KB'), findsWidgets);
}

/// Every button of the bars can be hit with a finger.
void _expectTargets(WidgetTester t) {
  for (final type in [ExplorerChromeButton, ExplorerCommandButton]) {
    for (final e in find.byType(type).evaluate()) {
      final name = switch (e.widget) {
        ExplorerChromeButton(:final tooltip) => tooltip,
        ExplorerCommandButton(:final name) => name,
        _ => '',
      };
      expect(e.size!.width, greaterThanOrEqualTo(48), reason: name);
      expect(e.size!.height, greaterThanOrEqualTo(48), reason: name);
    }
  }
}

void _expectInside(WidgetTester t, Finder what, Size window) {
  final at = t.getRect(what);
  expect(at.left, greaterThanOrEqualTo(-.01));
  expect(at.right, lessThanOrEqualTo(window.width + .01));
}

/// Whatever the app can do here is a button on screen or a row of a menu that
/// opens from one, and the last row of the longest menu can be scrolled to.
Future<void> _expectCommands(WidgetTester t, Size window) async {
  final home = t.state<ConsumerState<HomeScreen>>(find.byType(HomeScreen));
  final s = CommandScope(home.context, home.ref);
  final reached = <String>{};
  void take(List<ExplorerMenuEntry> rows) {
    for (final row in rows.whereType<ExplorerMenuItem>()) {
      reached.add(row.label);
      if (row.children case final children?) take(children());
    }
  }

  for (final e in find.byType(ExplorerCommandButton).evaluate()) {
    reached.add((e.widget as ExplorerCommandButton).name);
  }
  for (final e in find.byType(ExplorerChromeButton).evaluate()) {
    reached.add((e.widget as ExplorerChromeButton).tooltip);
  }

  Future<void> open(Finder button) async {
    await t.tap(button);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(t.takeException(), isNull);
    final panel = find.byType(ExplorerMenuPanel);
    final level = t.widget<ExplorerMenuPanel>(panel).level;
    take(level.rows);
    final at = t.getRect(find.byKey(level.panelKey));
    expect(
      (Offset.zero & window).inflate(.01).contains(at.topLeft) &&
          (Offset.zero & window).inflate(.01).contains(at.bottomRight),
      isTrue,
      reason: 'the menu is at $at',
    );
    final last = find.byKey(level.rowKeys.last);
    await t.ensureVisible(last);
    await t.pump(const Duration(milliseconds: 300));
    expect(last.hitTestable(), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump(const Duration(milliseconds: 300));
    expect(panel, findsNothing);
  }

  await open(find.byKey(const ValueKey('more')));
  for (final id in ['new', 'transfer', 'sort', 'view']) {
    final button = find.descendant(
      of: find.byType(ExplorerCommandBar),
      matching: find.byKey(ValueKey(id)),
    );
    if (button.evaluate().isNotEmpty) await open(button);
  }
  final tabs = find.byKey(const ValueKey('tabs-button'));
  if (tabs.evaluate().isNotEmpty) await open(tabs);

  final wanted = menuGroups(s, [
    ...CommandMenus.bar,
    ...CommandMenus.overflow,
    ...explorerOpening(s, CommandMenus.item),
    ...AppCommands.newMenu.children!(s),
    ...AppCommands.view.children!(s),
    ...AppCommands.show.children!(s),
  ]).expand((g) => g);
  for (final c in wanted) {
    expect(
      reached,
      contains(explorerCommandLabel(c, s)),
      reason: '${c.id} cannot be reached',
    );
  }
  for (final word in [
    'Up',
    'Back',
    'Forward',
    'Refresh',
    'Search',
    'New tab',
  ]) {
    expect(
      reached.any((r) => r.startsWith(word)),
      isTrue,
      reason: '$word cannot be reached',
    );
  }
}

class _Device extends DeviceFormController {
  _Device(this.form);
  final DeviceForm form;
  @override
  DeviceForm build() => form;
}

class _Busy extends JobsController {
  @override
  List<Job> build() => const [
    Job(
      id: 1,
      type: JobType.copy,
      source: 'work:Photos',
      dest: 'box:Photos',
      status: JobStatus.running,
      bytes: 45,
      total: 100,
    ),
  ];
}

Map<String, dynamic> _entry(String path, {bool dir = false}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : 25940992,
  'ModTime': '2026-11-15T10:20:00Z',
};

final _folders = {
  '': [
    _entry('Invoices', dir: true),
    _entry('Project plans', dir: true),
    for (final n in [
      'A very long file name that goes on and on until it is cut.docx',
      'backup.zip',
      'Budget 2026.xlsx',
      for (var i = 1; i < 30; i++) 'Meeting notes $i.md',
    ])
      _entry(n),
  ],
  'Project plans': [
    for (var i = 1; i < 30; i++) _entry('Project plans/plan $i.md'),
  ],
};
