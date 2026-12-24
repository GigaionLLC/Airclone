/// The compact form of the Explorer layout, on a phone, with fingers.
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/add_remote_dialog.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_bars.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_home.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_row.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_search.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_sheet.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_shell.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_tabs.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_transfers.dart';
import 'package:airclone/src/ui/explorer/explorer_details_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_tile.dart';
import 'package:airclone/src/ui/explorer/explorer_medium_shell.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane.dart';
import 'package:airclone/src/ui/jobs_dock.dart';
import 'package:airclone/src/ui/recent_activity_panel.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/explorer_names.dart';
import 'support/shell_harness.dart';

final _files = find.byType(ExplorerFileArea);
final _sheet = find.byType(ExplorerCompactMenu);
final _quickLook = find.byWidgetPredicate(
  (w) => '${w.runtimeType}' == '_QuickLook',
);
final _bar = find.byType(ExplorerCompactBottomBar);
final _top = find.byType(ExplorerCompactTopBar);
Finder _in(Finder region, String text) =>
    find.descendant(of: region, matching: find.text(text));
Finder _button(String id) => find.byKey(ValueKey('compact $id'));

Future<Shell> _pump(
  WidgetTester t, {
  Size size = const Size(360, 800),
  DeviceForm device = DeviceForm.phone,
  List<Job> jobs = const [],
}) => pumpShell(
  t,
  skin: Skin.windows,
  size: size,
  prefs: {
    'layout_${device.name}': 'explorer',
    'show_experimental_layouts': true,
  },
  client: _Client()
    ..features = {'PublicLink': true, 'CleanUp': true}
    ..folders = {
      '': [
        for (var i = 0; i < 60; i++) _entry('file ${100 + i}.txt'),
        _entry('Photos', dir: true),
        _entry('clip.mp4'),
      ],
      'Photos': [
        _entry('Photos/2026', dir: true),
        _entry('Photos/one.jpg'),
        _entry('Photos/two.jpg'),
      ],
      'Photos/2026': const [],
    },
  overrides: [
    deviceFormProvider.overrideWith(() => _Device(device)),
    if (jobs.isNotEmpty) jobsControllerProvider.overrideWith(() => _Jobs(jobs)),
  ],
);

void _test(String name, Future<void> Function(WidgetTester) body) =>
    testWidgets(name, (t) async {
      await body(t);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    }, variant: shellPlatform);

Future<void> _tap(WidgetTester t, Finder what) async {
  await t.tap(what);
  await t.pumpAndSettle();
}

/// The Back of the system. False when it would have left the app.
Future<bool> _back(WidgetTester t) async {
  final route = ModalRoute.of(
    t.element(find.byType(ExplorerCompactShell, skipOffstage: false)),
  )!;
  if (route.isCurrent && route.popDisposition == RoutePopDisposition.bubble) {
    return false;
  }
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
  return true;
}

/// Presses a row of the open sheet, wherever it has to be scrolled to.
Future<void> _choose(WidgetTester t, String label) async {
  await _show(t, label);
  await _tap(t, _in(_sheet, label));
}

/// Scrolls the sheet to the row.
Future<void> _show(WidgetTester t, String label) async {
  final row = _in(_sheet, label);
  await t.scrollUntilVisible(
    row,
    120,
    scrollable: find
        .descendant(of: _sheet, matching: find.byType(Scrollable))
        .first,
  );
  await t.pumpAndSettle();
}

void main() {
  _test('a tap opens and a long press starts to pick', (t) async {
    final shell = await _pump(t);
    expect(find.byType(ExplorerCompactRow), findsWidgets);
    await _tap(t, _in(_files, 'Photos'));
    expect(shell.state(0).path, 'Photos');
    expect(shell.state(0).selected, isEmpty);
    await _tap(t, _in(_files, 'one.jpg'));
    expect(_quickLook, findsOneWidget);
    await _back(t);
    expect(_quickLook, findsNothing);

    await t.longPress(_in(_files, 'one.jpg'));
    await t.pumpAndSettle();
    expect(shell.state(0).selected, {'one.jpg'});
    expect(find.byType(ExplorerMenuPanel), findsNothing);
    expect(_sheet, findsNothing);
    expect(_in(_top, '1 selected'), findsOneWidget);
    // From here on a tap picks, folders as well.
    await _tap(t, _in(_files, '2026'));
    expect(shell.state(0).path, 'Photos');
    expect(shell.state(0).selected, {'one.jpg', '2026'});
    // Beside the files is where one misses.
    await t.tapAt(t.getRect(_files).bottomCenter - const Offset(0, 40));
    await t.pumpAndSettle();
    expect(shell.state(0).selected, hasLength(2));
    await _tap(t, _in(_files, 'one.jpg'));
    await _tap(t, _in(_files, '2026'));
    expect(shell.state(0).selected, isEmpty);
    expect(_button('new'), findsOneWidget);
  });

  _test('a finger scrolls without picking, opening or dragging', (t) async {
    final shell = await _pump(t);
    await t.longPress(_in(_files, 'file 101.txt'));
    await t.pumpAndSettle();
    final at = t.getCenter(_in(_files, 'file 101.txt'));
    await t.dragFrom(at, const Offset(0, -300));
    await t.pumpAndSettle();
    expect(shell.state(0).selected, {'file 101.txt'});
    expect(_in(_files, 'file 101.txt').hitTestable(), findsNothing);
    expect(shell.client.writes, isEmpty);

    // Held still first, as before a drag on a desktop.
    final hold = await t.startGesture(t.getCenter(_files));
    await t.pump(const Duration(milliseconds: 700));
    await hold.moveBy(const Offset(0, 120));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('explorer selection box')), findsNothing);
    await hold.up();
    await t.pumpAndSettle();
    expect(shell.state(0).selected, hasLength(2));
    expect(shell.client.writes, isEmpty);
  });

  _test('the bar changes with the selection, and runs the shared commands', (
    t,
  ) async {
    final shell = await _pump(t);
    for (final word in ['New', 'Sort', 'View', 'Transfers', 'Settings']) {
      expect(_in(_bar, word), findsOneWidget, reason: word);
    }
    await t.longPress(_in(_files, 'file 101.txt'));
    await t.pumpAndSettle();
    for (final word in ['Copy', 'Move', 'Delete', 'Share', 'Transfers']) {
      expect(_in(_bar, word), findsOneWidget, reason: word);
    }
    await _tap(t, _in(_bar, 'Move'));
    expect(_in(_sheet, 'Move file 101.txt to'), findsOneWidget);
    expect(_in(_sheet, 'Choose a folder…'), findsOneWidget);
    expect(_in(_sheet, 'box'), findsOneWidget);
    await _back(t);
    expect(_sheet, findsNothing);
    expect(shell.state(0).selected, {'file 101.txt'});

    await _tap(t, _in(_bar, 'Delete'));
    expect(find.byType(AlertDialog), findsOneWidget);
    await _tap(t, find.text('Cancel'));

    await _tap(t, find.byTooltip('Select all'));
    expect(shell.state(0).selected, hasLength(62));
    // It says why, for there is no pointer to rest on it.
    await _tap(t, _in(_bar, 'Share'));
    expect(find.text('Select one item to share'), findsOneWidget);
    await _tap(t, find.byTooltip('Select none'));
    expect(shell.state(0).selected, isEmpty);
  });

  _test('no keyboard ring after a delete with fingers', (t) async {
    final shell = await _pump(t);
    await t.longPress(_in(_files, 'file 101.txt'));
    await t.pumpAndSettle();
    await _tap(t, _in(_bar, 'Delete'));
    final folders = shell.client.folders!;
    shell.client.folders = {
      ...folders,
      '': [
        for (final e in folders['']!)
          if (e['Name'] != 'file 101.txt') e,
      ],
    };
    await _tap(
      t,
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Delete'),
      ),
    );
    expect(_in(_files, 'file 101.txt'), findsNothing);
    expect(_in(_files, 'file 102.txt'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is ExplorerFileItem && w.focused),
      findsNothing,
    );
  });

  _test('cut here, paste there', (t) async {
    final shell = await _pump(t);
    await t.longPress(_in(_files, 'file 101.txt'));
    await t.pumpAndSettle();
    await _tap(t, _button('more'));
    await _tap(t, _in(_sheet, 'Cut'));
    expect(shell.container.read(clipboardControllerProvider).isCut, isTrue);
    expect(shell.state(0).selected, isEmpty);
    expect(find.textContaining('Cut 1 item'), findsOneWidget);
    await _tap(t, _in(_files, 'Photos'));
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    await _tap(t, _in(_bar, 'New'));
    expect(_in(_sheet, 'Paste'), findsOneWidget);
    await _tap(t, _in(_sheet, 'Paste'));
    await t.pump(const Duration(seconds: 1));
    expect(shell.client.writes, isNotEmpty);
  });

  _test('a choice of order or view leaves the sheet open', (t) async {
    final shell = await _pump(t);
    await _tap(t, _in(_bar, 'Sort'));
    await _tap(t, _in(_sheet, 'Descending'));
    expect(_sheet, findsOneWidget);
    expect(shell.state(0).ascending, isFalse);
    await _tap(t, _in(_sheet, 'Size'));
    expect(shell.state(0).sortKey.name, 'size');
    await _back(t);
    await _tap(t, _in(_bar, 'View'));
    await _tap(t, _in(_sheet, 'Large icons'));
    await _back(t);
    expect(find.byType(ExplorerCompactRow), findsNothing);
    expect(shell.state(0).viewMode, ViewMode.grid);
    // Icons share the whole width.
    final icons = find.descendant(
      of: _files,
      matching: find.textContaining('file '),
    );
    final right = icons
        .evaluate()
        .map((e) => t.getRect(find.byWidget(e.widget)).right)
        .reduce((a, b) => a > b ? a : b);
    expect(right, greaterThan(310));
    await t.longPress(_in(_files, 'Photos'));
    await t.pumpAndSettle();
    expect(shell.state(0).selected, {'Photos'});
    expect(find.byType(ExplorerCompactTick), findsWidgets);
  });

  _test('the title leads to every folder above', (t) async {
    final shell = await _pump(t);
    await shell.pane(0).navigateTo('Photos/2026');
    await t.pumpAndSettle();
    await _tap(t, find.byKey(const ValueKey('title')));
    for (final place in [
      '2026',
      'Photos',
      'work',
      'This phone',
      'Up',
      'Back',
    ]) {
      expect(_in(_sheet, place), findsOneWidget, reason: place);
    }
    await _tap(t, _in(_sheet, 'Photos'));
    expect(shell.state(0).path, 'Photos');
    await _tap(t, find.byKey(const ValueKey('title')));
    await _tap(t, _in(_sheet, 'This phone'));
    expect(shell.state(0).remote, isNull);
    expect(find.byType(ExplorerCompactHome), findsOneWidget);
  });

  _test('Back closes, ends, leaves, goes back, and then leaves the app', (
    t,
  ) async {
    final shell = await _pump(t);
    await _tap(t, _in(_files, 'Photos'));
    await _tap(t, find.byTooltip('Search Photos'));
    await t.enterText(find.byType(TextField), 'o');
    await t.pumpAndSettle();
    await t.longPress(_in(_files, 'one.jpg'));
    await t.pumpAndSettle();
    await _tap(t, _button('more'));

    expect(await _back(t), isTrue);
    expect(_sheet, findsNothing);
    expect(shell.state(0).selected, {'one.jpg'});
    expect(await _back(t), isTrue);
    expect(shell.state(0).selected, isEmpty);
    expect(shell.state(0).filter, 'o');
    expect(await _back(t), isTrue);
    expect(shell.state(0).filter, '');
    expect(find.byTooltip('Close search'), findsOneWidget);
    expect(await _back(t), isTrue);
    expect(find.byTooltip('Close search'), findsNothing);
    expect(shell.state(0).path, 'Photos');
    expect(await _back(t), isTrue);
    expect(shell.state(0).path, '');
    var steps = 0;
    while (await _back(t)) {
      steps++;
      expect(steps, lessThan(5));
    }
    expect(shell.pane(0).canBack, isFalse);
  });

  _test('Back does not leave with other tabs or a folder open', (t) async {
    final shell = await _pump(t);
    WindowTabsState tabs() => shell.container.read(windowTabsProvider);
    shell.container
        .read(windowTabsProvider.notifier)
        .openNew(remote: kBox, path: '');
    await t.pumpAndSettle();
    // The arrow on the screen does the same.
    await _tap(t, find.byTooltip('Back'));
    expect(find.byType(ExplorerCompactHome), findsOneWidget);
    expect(await _back(t), isTrue);
    expect((tabs().current, shell.state(0).remote), (0, kDrive));
    expect(await _back(t), isTrue);
    expect(shell.state(0).remote, isNull);
    // Not back to the tab that Back came from.
    expect(await _back(t), isFalse);
    expect(tabs().tabs, hasLength(2));
  });

  _test('the Back gesture that closed a menu does nothing else', (t) async {
    final shell = await _pump(t);
    await t.longPress(_in(_files, 'file 101.txt'));
    await t.pumpAndSettle();
    // As a menu does: a press beside it closes it, with the finger still down.
    late final OverlayEntry menu;
    void close() {
      ExplorerFloats.instance.remove(close);
      menu.remove();
    }

    menu = OverlayEntry(
      builder: (_) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => close(),
      ),
    );
    Overlay.of(t.element(_files)).insert(menu);
    ExplorerFloats.instance.add(close);
    await t.pumpAndSettle();
    final edge = await t.startGesture(const Offset(1, 400));
    // The system takes the finger over, and then asks for Back.
    await edge.cancel();
    await t.pump();
    expect(ExplorerFloats.instance.isEmpty, isTrue);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(shell.state(0).selected, {'file 101.txt'});
    expect(await _back(t), isTrue);
    expect(shell.state(0).selected, isEmpty);
    menu.dispose();
  });

  _test('the command bar returns with the last of the keyboard', (t) async {
    await _pump(t);
    t.view
      ..padding = const FakeViewPadding(bottom: 24)
      ..viewPadding = const FakeViewPadding(bottom: 24);
    await t.pumpAndSettle();
    expect(_bar, findsOneWidget);
    // While it goes away the system reports ever lower keyboards.
    for (final (height, padding) in [(300.0, 0.0), (10.0, 14.0)]) {
      t.view
        ..viewInsets = FakeViewPadding(bottom: height)
        ..padding = FakeViewPadding(bottom: padding);
      await t.pumpAndSettle();
      expect(_bar, findsNothing, reason: '$height');
    }
    t.view
      ..viewInsets = FakeViewPadding.zero
      ..padding = const FakeViewPadding(bottom: 24);
    await t.pumpAndSettle();
    expect(_bar, findsOneWidget);
  });

  _test('a message leaves the command bar free', (t) async {
    await _pump(t);
    await t.longPress(_in(_files, 'file 101.txt'));
    await t.pumpAndSettle();
    await _tap(t, _button('more'));
    await _tap(t, _in(_sheet, 'Cut'));
    final text = find.textContaining('Cut 1 item');
    final message = find.ancestor(of: text, matching: find.byType(Material));
    expect(
      t.getRect(message.first).bottom,
      lessThanOrEqualTo(t.getRect(_bar).top),
    );
    expect(_in(_bar, 'New').hitTestable(), findsOneWidget);
  });

  _test('a copy that starts says so and ends the selection', (t) async {
    final shell = await _pump(t);
    await t.longPress(_in(_files, 'file 101.txt'));
    await t.pumpAndSettle();
    await _tap(t, _in(_bar, 'Copy'));
    await _choose(t, 'box');
    // Not before there is a transfer: it asks about the name first.
    expect(shell.state(0).selected, {'file 101.txt'});
    await _tap(t, find.text('Keep both'));
    expect(find.text('Copying 1 item to box.'), findsOneWidget);
    expect(shell.state(0).selected, isEmpty);
    expect(_button('transfers'), findsOneWidget);
    expect(shell.client.writes, ['operations/copyfile']);
  });

  _test('what is left out of a copy is not counted', (t) async {
    final shell = await _pump(t);
    // In "box" there is a clip.mp4, but no one.jpg.
    (shell.client as _Client).folders!['Photos']!.add(
      _entry('Photos/clip.mp4'),
    );
    await _tap(t, _in(_files, 'Photos'));
    await t.longPress(_in(_files, 'one.jpg'));
    await t.pumpAndSettle();
    await _tap(t, _in(_files, 'clip.mp4'));
    await _tap(t, _in(_bar, 'Copy'));
    await _choose(t, 'box');
    await _tap(t, find.text('Skip these'));
    expect(shell.client.writes.where((w) => w.endsWith('file')), [
      'operations/copyfile',
    ]);
    expect(find.text('Copying 1 item to box.'), findsOneWidget);
  });

  _test('a phone on its side has room for what a search found', (t) async {
    final shell = await _pump(t, size: const Size(800, 360));
    await _tap(t, find.byTooltip('Search work'));
    t.view.viewInsets = const FakeViewPadding(bottom: 200);
    await t.enterText(find.byType(TextField), 'file');
    await t.pumpAndSettle();
    expect(_in(_files, 'file 100.txt').hitTestable(), findsOneWidget);
    await _tap(t, find.text('Subfolders'));
    expect(shell.state(0).search.inSubfolders, isTrue);
    await _tap(t, find.text('This folder'));
    t.view.viewInsets = FakeViewPadding.zero;
    await t.pumpAndSettle();
    expect(_in(_files, 'file 100.txt').hitTestable(), findsOneWidget);
  });

  _test('the start page opens with one tap and has a menu for every place', (
    t,
  ) async {
    final shell = await _pump(t);
    shell.pane(0).goHome();
    await t.pumpAndSettle();
    final home = find.byType(ExplorerCompactHome);
    await _tap(t, find.byTooltip('Menu of box'));
    for (final row in ['Test connection', 'Edit connection…']) {
      expect(_in(_sheet, row), findsOneWidget, reason: row);
    }
    await _show(t, 'Delete remote');
    await _back(t);
    await t.longPress(_in(home, 'box'));
    await t.pumpAndSettle();
    expect(_in(_sheet, 'Test connection'), findsOneWidget);
    await _back(t);
    await _tap(t, _in(home, 'Add a remote'));
    expect(_in(_sheet, 'Import with a QR code…'), findsOneWidget);
    expect(_in(_sheet, 'Encrypt a remote…'), findsOneWidget);
    await _back(t);
    await _tap(t, _in(home, 'box'));
    expect(shell.state(0).remote, kBox);
    expect(_files, findsOneWidget);

    shell.pane(0).goHome();
    await t.pumpAndSettle();
    double left(String name) => t.getTopLeft(_in(home, name)).dx;
    expect(left('box'), left('work'));
    await shell.resize(const Size(800, 360));
    expect(left('box'), lessThan(left('work')));
  });

  _test('pulling down lists again, also in an empty folder', (t) async {
    final shell = await _pump(t);
    int asked() => shell.client.sent('operations/list').length;
    var before = asked();
    await t.fling(_files, const Offset(0, 400), 1200);
    await t.pumpAndSettle();
    expect(asked(), before + 1);
    await shell.pane(0).navigateTo('Photos/2026');
    await t.pumpAndSettle();
    expect(find.text('This folder is empty.'), findsOneWidget);
    before = asked();
    await t.fling(_files, const Offset(0, 400), 1200);
    await t.pumpAndSettle();
    expect(asked(), before + 1);
  });

  _test('the tabs button opens an overview', (t) async {
    final shell = await _pump(t);
    shell.container
        .read(windowTabsProvider.notifier)
        .openNew(remote: kBox, path: 'Photos', background: true);
    await t.pumpAndSettle();
    WindowTabsState tabs() => shell.container.read(windowTabsProvider);
    final overview = find.byType(ExplorerCompactTabs);
    final button = find.byKey(const ValueKey('tabs-button'));
    await _tap(t, button);
    expect(_in(overview, '2 tabs'), findsOneWidget);
    await _tap(t, _in(overview, 'Photos'));
    expect(overview, findsNothing);
    expect(shell.state(0).path, 'Photos');
    await _tap(t, button);
    await _tap(t, find.byTooltip('Close Photos'));
    expect(overview, findsOneWidget);
    expect(tabs().tabs, hasLength(1));
    await _tap(t, _in(overview, 'Reopen closed tab'));
    expect(tabs().tabs, hasLength(2));
    await _tap(t, button);
    await t.longPress(_in(overview, 'work'));
    await t.pumpAndSettle();
    await _choose(t, 'Duplicate tab');
    expect(tabs().tabs, hasLength(3));
    await _back(t);
    await _tap(t, button);
    await _tap(t, _in(overview, 'New tab'));
    expect(tabs().tabs, hasLength(4));
    expect(find.byType(ExplorerCompactHome), findsOneWidget);
  });

  _test('transfers are a sheet, never a dock', (t) async {
    final shell = await _pump(t, jobs: _running);
    shell.set(jobsDockExpandedProvider, true);
    await t.pump();
    await t.pump();
    expect(_files, findsOneWidget);
    expect(find.byType(JobsDock), findsNothing);
    expect(_in(_bar, '45%'), findsOneWidget);
    // Not pumpAndSettle: the transfer never ends.
    Future<void> wait() async {
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await t.tap(_button('transfers'));
    await wait();
    final sheet = find.byType(ExplorerCompactTransfers);
    expect(_in(sheet, 'Copying Photos'), findsOneWidget);
    await t.tap(_in(sheet, 'Recent'));
    await wait();
    expect(find.byType(RecentActivityPanel), findsOneWidget);
    await t.binding.handlePopRoute();
    await wait();
    expect(sheet, findsNothing);
  });

  _test('details come up as a sheet and are pulled down', (t) async {
    await _pump(t);
    await t.longPress(_in(_files, 'file 101.txt'));
    await t.pumpAndSettle();
    await _tap(t, _button('more'));
    await _tap(t, _in(_sheet, 'Properties'));
    final details = find.byType(ExplorerDetailsPane);
    expect(details, findsOneWidget);
    expect(t.getSize(details).width, 360);
    final top = t.getTopLeft(details);
    await t.flingFrom(top + const Offset(180, -10), const Offset(0, 200), 900);
    await t.pumpAndSettle();
    expect(details, findsNothing);
  });

  _test('the drawer opens a place, and its menus are sheets', (t) async {
    final shell = await _pump(t);
    final nav = find.byType(ExplorerNavPane);
    await _tap(t, find.byKey(const ValueKey('nav-button')));
    expect(nav, findsOneWidget);
    await t.longPress(_in(nav, 'box'));
    await t.pumpAndSettle();
    expect(_in(_sheet, 'Test connection'), findsOneWidget);
    await _back(t);
    expect(nav, findsOneWidget);
    await _tap(t, _in(nav, 'box'));
    expect(shell.state(0).remote, kBox);
    expect(nav, findsNothing);
  });

  _test('the on-screen keyboard leaves room for search and rename', (t) async {
    final shell = await _pump(t, size: const Size(320, 568));
    addTearDown(t.view.resetViewInsets);
    void keyboard(double height) =>
        t.view.viewInsets = FakeViewPadding(bottom: height);

    await _tap(t, find.byTooltip('Search work'));
    keyboard(260);
    await t.pumpAndSettle();
    expect(t.testTextInput.isVisible, isTrue);
    expect(_bar, findsNothing);
    await t.enterText(find.byType(TextField), '101');
    await t.pumpAndSettle();
    expect(t.getRect(_in(_files, 'file 101.txt')).bottom, lessThan(308));
    expect(t.getRect(find.byType(ExplorerCompactSearch)).right, lessThan(321));
    // The keyboard goes, the search stays.
    await _tap(t, _in(_files, 'This folder'));
    keyboard(0);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(shell.state(0).filter, '101');
    expect(shell.state(0).selected, isEmpty);
    expect(_bar, findsOneWidget);

    await t.longPress(_in(_files, 'file 101.txt'));
    await t.pumpAndSettle();
    await _tap(t, _button('more'));
    await _tap(t, _in(_sheet, 'Rename'));
    keyboard(260);
    await t.pumpAndSettle();
    final name = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    expect(t.getRect(name).bottom, lessThan(308));
    await t.enterText(name, 'new name.txt');
    await _tap(t, find.widgetWithText(FilledButton, 'Rename'));
    keyboard(0);
    await t.pumpAndSettle();
    expect(shell.client.writes, contains('operations/movefile'));
  });

  _test('results from the subfolders open, and have a menu', (t) async {
    final shell = await _pump(t);
    await _tap(t, find.byTooltip('Search work'));
    await t.enterText(find.byType(TextField), '101');
    await t.pumpAndSettle();
    await _tap(t, find.text('Search subfolders for "101"'));
    expect(_in(_files, '1 match'), findsOneWidget);
    expect(t.getSize(find.byType(ExplorerCompactResults)).width, 360);
    await t.longPress(_in(_files, 'file 101.txt'));
    await t.pumpAndSettle();
    expect(find.byType(ExplorerMenuPanel), findsNothing);
    expect(_in(_sheet, 'Show in folder'), findsOneWidget);
    await _back(t);
    await _tap(t, find.byTooltip('Menu of file 101.txt'));
    // Into the list of places, and out again.
    await _tap(t, _in(_sheet, 'Copy to…'));
    expect(_in(_sheet, 'Choose a folder…'), findsOneWidget);
    await _back(t);
    expect(_sheet, findsNothing);
    await _tap(t, _in(_files, 'file 101.txt'));
    expect(_quickLook, findsOneWidget);
    await _back(t);
    expect(shell.state(0).search.inSubfolders, isTrue);
  });

  _test('lying on its side a phone has one row for everything', (t) async {
    await _pump(t, size: const Size(800, 360));
    expect(_bar, findsNothing);
    for (final id in ['new', 'sort', 'view', 'transfers', 'more']) {
      expect(
        find.descendant(of: _top, matching: _button(id)),
        findsOneWidget,
        reason: id,
      );
    }
    await t.longPress(_in(_files, 'file 101.txt'));
    await t.pumpAndSettle();
    expect(find.descendant(of: _top, matching: _button('delete')), findsOne);
    await _tap(t, _button('more'));
    await _choose(t, 'Checksums…');
  });

  _test('the safe areas stay free', (t) async {
    t.view.padding = const FakeViewPadding(top: 40, bottom: 34);
    addTearDown(t.view.resetPadding);
    await _pump(t);
    expect(t.getTopLeft(_top).dy, 40);
    expect(t.getBottomLeft(_bar).dy, 800 - 34);
    await _tap(t, _button('more'));
    await _choose(t, 'Settings');
  });

  _test('unfolding, turning and folding keep everything', (t) async {
    final shell = await _pump(
      t,
      size: const Size(360, 800),
      device: DeviceForm.tablet,
    );
    expect(find.byType(ExplorerCompactShell), findsOneWidget);
    final scroll = find.descendant(
      of: _files,
      matching: find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      ),
    );
    ScrollPosition at() => t.state<ScrollableState>(scroll.first).position;
    at().jumpTo(60.0 * 30);
    await t.pumpAndSettle();
    await t.longPress(_in(_files, 'file 130.txt'));
    await t.pumpAndSettle();
    final listed = shell.client.sent('operations/list').length;
    for (final (size, form) in [
      (const Size(673, 841), ExplorerMediumShell),
      (const Size(841, 673), ExplorerMediumShell),
      (const Size(360, 800), ExplorerCompactShell),
      (const Size(420, 400), ExplorerCompactShell),
      (const Size(360, 800), ExplorerCompactShell),
    ]) {
      await shell.resize(size);
      expect(find.byType(form), findsOneWidget);
      expect(shell.state(0).selected, {'file 130.txt'});
      expect(_in(_files, 'file 130.txt').hitTestable(), findsOneWidget);
    }
    expect(shell.client.sent('operations/list').length, listed);
  });

  _test('a mouse in a narrow window works as in a wide one', (t) async {
    final shell = await _pump(
      t,
      size: const Size(420, 700),
      device: DeviceForm.desktop,
    );
    Future<void> click(Finder what, {int buttons = kPrimaryButton}) async {
      await t.tap(what, kind: PointerDeviceKind.mouse, buttons: buttons);
      await t.pumpAndSettle();
    }

    await click(_in(_files, 'file 101.txt'));
    expect(shell.state(0).selected, {'file 101.txt'});
    expect(find.byType(ExplorerCompactTick), findsNothing);
    await click(_in(_files, 'file 102.txt'));
    expect(shell.state(0).selected, {'file 102.txt'});
    await click(_in(_files, 'file 102.txt'), buttons: kSecondaryButton);
    expect(find.byType(ExplorerMenuPanel), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.f2);
    await t.pumpAndSettle();
    // In its place, for no keyboard comes up over it.
    expect(
      find.descendant(of: _files, matching: find.byType(EditableText)),
      findsOneWidget,
    );
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    await t.sendKeyDownEvent(LogicalKeyboardKey.control);
    await t.sendKeyEvent(LogicalKeyboardKey.keyF);
    await t.sendKeyUpEvent(LogicalKeyboardKey.control);
    await t.pumpAndSettle();
    expect(shell.state(0).search.open, isTrue);
  });

  _test('everything the phone shell of the Airclone layout can do', (t) async {
    final shell = await _pump(t);
    // Each of its controls, and where that is now.
    Future<void> inSheet(String bar, List<String> rows) async {
      await _tap(t, bar == 'More' ? _button('more') : _in(_bar, bar));
      for (final row in rows) {
        final found = _in(_sheet, row);
        final list = find
            .descendant(of: _sheet, matching: find.byType(Scrollable))
            .first;
        // From the top each time: only the rows near what is seen are there.
        t.state<ScrollableState>(list).position.jumpTo(0);
        await t.pumpAndSettle();
        await t.scrollUntilVisible(found, 120, scrollable: list);
        expect(found, findsOneWidget, reason: '$bar > $row');
      }
      await _back(t);
      expect(_sheet, findsNothing);
    }

    // The + button.
    await inSheet('New', [
      'Folder',
      'Upload from URL…',
      'Open network stream…',
      // The + of Cloud.
      'Add a remote…',
      'Encrypt a remote…',
      'Import with a QR code…',
    ]);
    // The sheet of the header.
    await inSheet('Sort', ['Name', 'Size', 'Date modified']);
    await inSheet('View', [
      'Details',
      'Large icons',
      'Media gallery',
      'Pictures and videos',
      'Pictures only',
      'Off, show icons',
      'Load all in this folder…',
      'Load missing thumbnails',
      'Make thumbnails again',
    ]);
    await inSheet('More', [
      'Refresh',
      'Select all',
      'Copy / Move / Sync this folder…',
      'Folder size',
      'Storage breakdown…',
      'Empty trash…',
      'New console tab',
    ]);
    // The menu of a file and the bar of a selection. Downloading to a phone is
    // copying to a place on it, as there.
    await t.longPress(_in(_files, 'clip.mp4'));
    await t.pumpAndSettle();
    await inSheet('Copy', ['Choose a folder…', 'Projects', 'Disk (X:)']);
    await inSheet('Move', ['Choose a folder…']);
    await inSheet('More', [
      'Cut',
      'Copy',
      'Rename',
      'Properties',
      'Select all',
      'Open',
      'Compress…',
      'Copy as path',
      'Get public link',
      'Checksums…',
    ]);
    expect(_in(_bar, 'Share'), findsOneWidget);
    expect(_in(_bar, 'Delete'), findsOneWidget);
    await _back(t);

    // Media plays from a tap.
    await _tap(t, _in(_files, 'clip.mp4'));
    expect(_quickLook, findsOneWidget);
    await _back(t);

    // Settings, with the photo backup in it, is a page as it was there.
    await _tap(t, _button('more'));
    await _choose(t, 'Settings');
    expect(find.text('Settings').hitTestable(), findsOneWidget);
    expect(
      t.widget<SettingsContent>(find.byType(SettingsContent)).embedded,
      isTrue,
    );
    await _back(t);

    // The console, which was on the first page there.
    await _tap(t, _button('more'));
    await _choose(t, 'New console tab');
    expect(_in(_top, 'Console'), findsOneWidget);
    await _tap(t, find.byTooltip('Close console'));
    expect(_in(_top, 'Console'), findsNothing);
    await _tap(t, _in(_bar, 'New'));
    await _choose(t, 'Add a remote…');
    expect(find.byType(AddRemoteDialog), findsOneWidget);
    expect(shell.client.writes, isEmpty);
  });
}

Map<String, dynamic> _entry(String path, {bool dir = false}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : 2048,
};

class _Client extends ShellClient {
  @override
  ObjectRef objectRef(String fs, String remote) =>
      ObjectRef('http://127.0.0.1:9/$remote', const {});
}

const _running = [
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

class _Jobs extends JobsController {
  _Jobs(this.jobs);
  final List<Job> jobs;
  @override
  List<Job> build() => jobs;
}

class _Device extends DeviceFormController {
  _Device(this.form);
  final DeviceForm form;
  @override
  DeviceForm build() => form;
}
