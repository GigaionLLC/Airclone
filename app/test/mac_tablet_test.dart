/// The macOS Style on a tablet: the wide arrangement for fingers.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/inspector_panel.dart';
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/mac/mac_content.dart';
import 'package:airclone/src/ui/mac/mac_column.dart';
import 'package:airclone/src/ui/mac/mac_place_drop.dart';
import 'package:airclone/src/ui/mac/mac_quick_look.dart';
import 'package:airclone/src/ui/mac/mac_sidebar.dart';
import 'package:airclone/src/ui/mac/mac_sidebar_row.dart';
import 'package:airclone/src/ui/mac/mac_touch_select.dart';
import 'package:airclone/src/ui/mac/mac_touch_toolbar.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_files.dart';
import 'support/mac_rig.dart';
import 'support/mac_touch_rig.dart';
import 'support/shell_harness.dart';

Finder _button(String name) => find.bySemanticsLabel(name).hitTestable();

Future<void> _tap(WidgetTester t, Finder what) async {
  await t.tap(what);
  await t.pumpAndSettle();
}

Finder _place(String label) =>
    find.byWidgetPredicate((w) => w is MacSidebarRow && w.label == label);

Finder _column(String name) =>
    find.byWidgetPredicate((w) => w is MacColumnRow && w.file.name == name);

/// The preview that fills the window.
final _look = find.byWidgetPredicate((w) => '${w.runtimeType}' == '_QuickLook');

const _hold = Duration(milliseconds: 550);

/// What was copied or moved, from and to.
List<String> _sent(Shell shell) => [
  for (final (m, p) in shell.client.calls)
    if (p['srcRemote'] != null)
      '${m.split('/').last} ${p['srcFs']}${p['srcRemote']} > '
          '${p['dstFs']}${p['dstRemote']}',
];

void main() {
  testWidgets(
    'the side bar is docked on its side, and over the files upright',
    (t) async {
      final shell = await pumpMacTouch(t, size: kTabletLow);
      expect(find.byType(MacSidebar), findsOneWidget);
      await shell.resize(kTablet);
      expect(find.byType(MacSidebar), findsNothing);
      await _tap(t, find.byTooltip(RegExp('^Show Sidebar')));
      expect(find.byType(MacSidebar), findsOneWidget);
      await _tap(t, _place('box'));
      expect(shell.state(0).remote, kBox);
      expect(find.byType(MacSidebar), findsNothing);
      // A large one held upright has it over them as well.
      await shell.resize(const Size(1024, 1366));
      expect(find.byType(MacSidebar), findsNothing);
      await shell.resize(kTabletLow);
      expect(find.byType(MacSidebar), findsOneWidget);
      expect(shell.container.read(sidebarVisibleProvider), isTrue);
      expect(shell.state(0).remote, kBox);
      expect(t.takeException(), isNull);
    },
    variant: shellPlatform,
  );

  testWidgets('a tap opens, and Select picks', (t) async {
    final shell = await pumpMacTouch(t, size: kTablet);
    await shell.tapFile('Photos');
    expect(shell.state(0).path, 'Photos');
    await shell.pane(0).back();
    await t.pumpAndSettle();
    await _tap(t, _button('Select'));
    await shell.tapFile('Archive');
    await shell.tapFile('beta.txt');
    expect(find.text('2 selected'), findsOneWidget);
    expect(shell.state(0).path, isEmpty);
    await _tap(t, _button('Delete'));
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('permanently'),
      ),
      findsWidgets,
    );
    await _tap(t, find.text('Cancel'));
    expect(shell.gone, isEmpty);
    await _tap(t, find.text('Done'));
    expect(shell.picks, isFalse);
    // A file fills the window. The panel is for a keyboard.
    await shell.tapFile('beta.txt');
    expect(find.byType(MacQuickLookPanel), findsNothing);
    expect(_look, findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('columns from 700 wide, with taps', (t) async {
    final shell = await pumpMacTouch(t, size: kTablet);
    shell.pane(0).setViewMode(ViewMode.columns);
    await t.pumpAndSettle();
    await _tap(t, _column('Photos'));
    expect(shell.state(0).columnPaths, ['', 'Photos']);
    await _tap(t, _column('one.jpg'));
    expect(_look, findsOneWidget);
    Navigator.of(t.element(_look)).pop();
    await t.pumpAndSettle();
    // Held, it is the menu of that file.
    await t.longPress(_column('two.jpg'));
    await t.pumpAndSettle();
    await _tap(t, find.text('Delete\u2026'));
    await _tap(t, find.widgetWithText(FilledButton, 'Delete'));
    expect(shell.gone, ['work:Photos/two.jpg']);
    // In Select mode taps pick, in one folder.
    await _tap(t, _button('Select'));
    await _tap(t, _column('2025'));
    expect(shell.state(0).columnPaths, ['', 'Photos']);
    await _tap(t, find.text('Done'));
    await shell.resize(const Size(640, 1024));
    expect(shell.state(0).viewMode, ViewMode.list);
    await shell.resize(kTablet);
    expect(shell.state(0).viewMode, ViewMode.columns);
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  group('dragging by holding', () {
    Future<TestGesture> hold(WidgetTester t, Finder what) async {
      final finger = await t.startGesture(t.getCenter(what));
      await t.pump(_hold);
      return finger;
    }

    testWidgets('resting opens the menu, and letting go drops nothing', (
      t,
    ) async {
      final shell = await pumpMacTouch(t, size: kTabletLow);
      final finger = await hold(t, rowOf('beta.txt'));
      expect(find.byType(KitMenuPanel), findsOneWidget);
      expect(find.byType(MacDropLabel), findsNothing);
      // A little is not a drag yet.
      await finger.moveBy(const Offset(5, 5));
      await t.pump();
      await finger.up();
      await t.pumpAndSettle();
      expect(find.byType(KitMenuPanel), findsOneWidget);
      expect(_sent(shell), isEmpty);
    }, variant: shellPlatform);

    testWidgets('moving on closes the menu, and it goes where the label says', (
      t,
    ) async {
      final shell = await pumpMacTouch(t, size: kTabletLow);
      final finger = await hold(t, rowOf('beta.txt'));
      final to = t.getCenter(rowOf('Archive'));
      await finger.moveTo(to + const Offset(0, 40));
      await t.pump();
      await finger.moveTo(to);
      await t.pump();
      expect(find.byType(KitMenuPanel), findsNothing);
      expect(find.text('Copy to Archive'), findsOneWidget);
      await finger.up();
      await t.pumpAndSettle();
      expect(_sent(shell), ['copyfile work:beta.txt > work:Archive/beta.txt']);
      expect(shell.state(0).path, isEmpty);
    }, variant: shellPlatform);

    testWidgets('all that is picked goes along, to a place in the side bar', (
      t,
    ) async {
      final shell = await pumpMacTouch(t, size: kTabletLow);
      shell.pinFolder();
      await t.pumpAndSettle();
      await _tap(t, _button('Select'));
      await shell.tapFile('beta.txt');
      await shell.tapFile('alpha.pdf');
      final finger = await hold(t, rowOf('alpha.pdf'));
      await finger.moveTo(t.getCenter(_place('Pinned')) + const Offset(9, 0));
      await t.pump();
      await finger.moveTo(t.getCenter(_place('Pinned')));
      await t.pump();
      expect(find.text('Copy to Pinned'), findsOneWidget);
      await finger.up();
      await t.pumpAndSettle();
      expect(_sent(shell).toSet(), {
        'copyfile work:beta.txt > box:Pinned/beta.txt',
        'copyfile work:alpha.pdf > box:Pinned/alpha.pdf',
      });
    }, variant: shellPlatform);

    testWidgets('from one column into another', (t) async {
      final shell = await pumpMacTouch(t, size: kTabletLow);
      shell.pane(0).setViewMode(ViewMode.columns);
      await t.pumpAndSettle();
      await _tap(t, _column('Photos'));
      final finger = await hold(t, _column('one.jpg'));
      expect(find.byType(KitMenuPanel), findsOneWidget);
      await finger.moveTo(t.getCenter(_column('Archive')) + const Offset(9, 0));
      await t.pump();
      await finger.moveTo(t.getCenter(_column('Archive')));
      await t.pump();
      expect(find.byType(KitMenuPanel), findsNothing);
      await finger.up();
      await t.pumpAndSettle();
      expect(_sent(shell), [
        'copyfile work:Photos/one.jpg > work:Archive/one.jpg',
      ]);
    }, variant: shellPlatform);
  });

  testWidgets('details stand beside the files where there is room', (t) async {
    for (final size in const [Size(744, 1133), kTablet, kTabletLow]) {
      final shell = await pumpMacTouch(t, size: size);
      AppCommands.details.call(shell.scope());
      await t.pumpAndSettle();
      final panel = t.getRect(find.byType(InspectorPanel));
      expect(panel.right, size.width, reason: '$size');
      expect(
        t.getRect(find.byType(MacContent)).right,
        lessThanOrEqualTo(panel.left),
        reason: '$size',
      );
      await _tap(t, find.byTooltip('Close'));
      expect(find.byType(InspectorPanel), findsNothing, reason: '$size');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    }
  }, variant: shellPlatform);

  testWidgets('without room they come over them, and Back, a press beside them '
      'or their X closes them', (t) async {
    final shell = await pumpMacTouch(t, size: const Size(640, 1000));
    for (final close in [
      () => t.binding.handlePopRoute(),
      () => t.tapAt(const Offset(80, 500)),
      () => t.tap(
        find.descendant(
          of: find.byType(InspectorPanel),
          matching: find.byTooltip('Close'),
        ),
      ),
    ]) {
      AppCommands.details.call(shell.scope());
      await t.pumpAndSettle();
      expect(find.byType(InspectorPanel), findsOneWidget);
      await close();
      await t.pumpAndSettle();
      expect(find.byType(InspectorPanel), findsNothing);
      expect(shell.state(0).remote, kDrive);
    }
  }, variant: shellPlatform);

  testWidgets('what leaves the toolbar is in the "..." menu', (t) async {
    for (final (width, scale) in [
      (600.0, 1.0),
      (600.0, 2.0),
      (768.0, 2.0),
      (1366.0, 1.0),
    ]) {
      final shell = await pumpMacTouch(
        t,
        size: Size(width, 900),
        textScale: scale,
      );
      expect(t.takeException(), isNull, reason: '$width $scale');
      final bar = find.byType(MacTouchToolbar);
      final views = find
          .descendant(of: bar, matching: find.bySemanticsLabel('Icons'))
          .evaluate()
          .isNotEmpty;
      await _tap(t, _button('More').first);
      expect(find.text('Select'), findsWidgets);
      expect(
        find.text('as Icons'),
        views ? findsNothing : findsOneWidget,
        reason: '$width $scale',
      );
      expect(find.text('Settings\u2026'), findsOneWidget);
      expect(find.text('as Columns'), width < 700 ? findsNothing : anything);
      expect(shell.state(0).remote, kDrive);
      await t.pumpWidget(const SizedBox());
    }
  }, variant: shellPlatform);

  testWidgets('a mouse that is attached brings the desktop sizes, and ends '
      'Select mode', (t) async {
    final shell = await pumpMacTouch(t, size: kTabletLow);
    await _tap(t, _button('Select'));
    await shell.tapFile('beta.txt');
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(500, 500));
    await mouse.moveBy(const Offset(4, 4));
    await t.pumpAndSettle();
    expect(find.byType(MacTouchToolbar), findsNothing);
    expect(shell.container.read(macSelectingProvider(0)), isNull);
    await mouse.removePointer();
    await t.pumpAndSettle();
    expect(find.byType(MacTouchToolbar), findsOneWidget);
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  testWidgets('a foldable keeps everything', (t) async {
    final shell = await pumpMacTouch(t, size: kPhone);
    await shell.pane(0).goTo(kDrive, 'Photos');
    await t.pumpAndSettle();
    final device =
        shell.container.read(deviceFormProvider.notifier) as FakeDevice;
    for (final (form, size) in [
      (DeviceForm.tablet, const Size(841, 700)),
      (DeviceForm.phone, kPhoneLow),
      (DeviceForm.tablet, kTablet),
      (DeviceForm.phone, kPhone),
    ]) {
      device.turnInto(form);
      await shell.resize(size);
      expect(t.takeException(), isNull, reason: '$form $size');
      expect(shell.state(0).path, 'Photos');
      expect(namesOf(t), contains('one.jpg'));
    }
  }, variant: shellPlatform);

  testWidgets('everything to press is 48 high on Android and has a name', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    final shell = await pumpMacTouch(t, size: kTabletLow, textScale: 1);
    Future<void> check(String what) async {
      for (final rule in [
        androidTapTargetGuideline,
        labeledTapTargetGuideline,
      ]) {
        await expectLater(t, meetsGuideline(rule), reason: what);
      }
    }

    for (final view in [ViewMode.list, ViewMode.grid, ViewMode.columns]) {
      shell.pane(0).setViewMode(view);
      await t.pumpAndSettle();
      await check(view.name);
    }
    shell.pane(0).setViewMode(ViewMode.grid);
    await t.pumpAndSettle();
    await _tap(t, _button('Select'));
    await shell.tapFile('beta.txt');
    await check('Select mode');
    handle.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
