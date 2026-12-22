/// What a hand does that a mouse does not: stopping a list, a pen, a phone that
/// is opened or turned in the middle of something.
library;

import 'dart:ui' show GestureSettings;

import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_sheet.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_shell.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_rename.dart';
import 'package:airclone/src/ui/explorer/explorer_medium_shell.dart';
import 'package:airclone/src/ui/explorer/explorer_menu_panel.dart';
import 'package:airclone/src/ui/explorer/explorer_shell.dart';
import 'package:airclone/src/ui/explorer/explorer_wide_shell.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/shell_harness.dart';

final _files = find.byType(ExplorerFileArea);
final _sheet = find.byType(ExplorerCompactMenu);
final _menu = find.byType(ExplorerMenuPanel);
final _box = find.byKey(const ValueKey('explorer selection box'));
final _editor = find.byType(ExplorerRenameField);
Finder _in(Finder region, String text) =>
    find.descendant(of: region, matching: find.text(text));

const _phone = Size(360, 800);
const _tablet = Size(768, 1024);

Future<Shell> _pump(
  WidgetTester t, {
  Size size = _phone,
  DeviceForm device = DeviceForm.phone,
  Map<String, Object> prefs = const {},
}) => pumpShell(
  t,
  skin: Skin.windows,
  size: size,
  prefs: {
    'layout_${device.name}': 'explorer',
    'show_experimental_layouts': true,
    ...prefs,
  },
  client: ShellClient()
    ..folders = {
      '': [
        for (var i = 0; i < 40; i++) _entry('Folder ${100 + i}', dir: true),
        for (var i = 0; i < 60; i++) _entry('file ${100 + i}.txt'),
      ],
      'Folder 100': [_entry('Folder 100/one.txt')],
    },
  overrides: [deviceFormProvider.overrideWith(() => _Device(device))],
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
    t.element(find.byType(ExplorerShell, skipOffstage: false)),
  )!;
  if (route.isCurrent && route.popDisposition == RoutePopDisposition.bubble) {
    return false;
  }
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
  return true;
}

ScrollPosition _position(WidgetTester t) => t
    .state<ScrollableState>(
      find
          .descendant(
            of: _files,
            matching: find.byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            ),
          )
          .first,
    )
    .position;

String _typed(WidgetTester t) => t
    .widget<EditableText>(
      find.descendant(of: _editor, matching: find.byType(EditableText)),
    )
    .controller
    .text;

/// Throws the list upwards and leaves it moving.
Future<void> _fling(WidgetTester t) async {
  await t.fling(_files, const Offset(0, -300), 3000);
  await t.pump(const Duration(milliseconds: 50));
  await t.pump(const Duration(milliseconds: 50));
  expect(_position(t).isScrollingNotifier.value, isTrue);
}

void main() {
  for (final (device, size) in [
    (DeviceForm.phone, _phone),
    (DeviceForm.tablet, _tablet),
  ]) {
    _test('a finger that stops the list does nothing else, ${device.name}', (
      t,
    ) async {
      final shell = await _pump(t, device: device, size: size);
      await _fling(t);
      await t.tapAt(t.getCenter(_files));
      await t.pump();
      expect(_position(t).isScrollingNotifier.value, isFalse);
      await t.pumpAndSettle();
      expect(shell.state(0).path, '');
      expect(shell.state(0).selected, isEmpty);

      await _fling(t);
      await t.longPressAt(t.getCenter(_files));
      await t.pumpAndSettle();
      expect(shell.state(0).selected, isEmpty);
      expect(_menu, findsNothing);

      // The next one counts again.
      await t.longPressAt(t.getCenter(_files));
      await t.pumpAndSettle();
      expect(shell.state(0).selected, hasLength(1));
    });

    _test('a short scroll is no tap, ${device.name}', (t) async {
      // Less than what Flutter takes for a scroll by itself, as on Android.
      t.view.gestureSettings = const GestureSettings(physicalTouchSlop: 8);
      addTearDown(t.view.resetGestureSettings);
      final shell = await _pump(t, device: device, size: size);
      final finger = await t.startGesture(t.getCenter(_files));
      for (var i = 0; i < 4; i++) {
        await finger.moveBy(const Offset(0, -4));
        await t.pump(const Duration(milliseconds: 40));
      }
      expect(_position(t).pixels, greaterThan(0));
      await finger.up();
      await t.pumpAndSettle();
      expect(shell.state(0).path, '');
      expect(shell.state(0).selected, isEmpty);
    });
  }

  _test('a pen scrolls and taps like a finger, and is not a mouse', (t) async {
    final shell = await _pump(t, device: DeviceForm.tablet, size: _tablet);
    final pen = await t.createGesture(kind: PointerDeviceKind.stylus);
    await pen.addPointer(location: t.getCenter(_files));
    await pen.moveTo(t.getCenter(_files) + const Offset(0, 10));
    await t.pumpAndSettle();
    expect(find.byType(ExplorerMediumShell), findsOneWidget);
    await pen.down(t.getCenter(_files));
    for (var i = 0; i < 10; i++) {
      await pen.moveBy(const Offset(0, -30));
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(_box, findsNothing);
    expect(_position(t).pixels, greaterThan(100));
    await pen.up();
    await t.pumpAndSettle();
    expect(shell.state(0).selected, isEmpty);
    expect(shell.client.writes, isEmpty);
    await pen.removePointer();

    await shell.resize(_phone);
    await t.longPressAt(t.getCenter(_files), kind: PointerDeviceKind.stylus);
    await t.pumpAndSettle();
    expect(shell.state(0).selected, hasLength(1));
    shell.pane(0).clearSelection();
    await t.pumpAndSettle();
    await t.tapAt(t.getCenter(_files), kind: PointerDeviceKind.stylus);
    await t.pumpAndSettle();
    expect(shell.state(0).path, startsWith('Folder'));

    // The real thing still is one.
    await shell.resize(const Size(1280, 800));
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(5, 5));
    await t.pumpAndSettle();
    expect(find.byType(ExplorerWideShell), findsOneWidget);
    await mouse.removePointer();
    await t.pumpAndSettle();
    expect(find.byType(ExplorerMediumShell), findsOneWidget);
  });

  _test('Back ends a rename in place, and nothing more', (t) async {
    final shell = await _pump(t, device: DeviceForm.tablet, size: _tablet);
    await shell.pane(0).navigateTo('Folder 100');
    await t.pumpAndSettle();
    await _tap(t, _in(_files, 'one.txt'));
    await t.sendKeyEvent(LogicalKeyboardKey.f2);
    await t.pumpAndSettle();
    expect(_editor, findsOneWidget);
    await t.enterText(_editor, 'half');
    expect(await _back(t), isTrue);
    expect(_editor, findsNothing);
    expect(shell.state(0).path, 'Folder 100');
    expect(shell.state(0).selected, {'one.txt'});
    expect(shell.client.writes, isEmpty);
    expect(await _back(t), isTrue);
    expect(shell.state(0).selected, isEmpty);
  });

  _test('scrolling keeps a half-typed name, a tap elsewhere takes it', (
    t,
  ) async {
    final shell = await _pump(t, device: DeviceForm.tablet, size: _tablet);
    _position(t).jumpTo(48.0 * 50);
    await t.pumpAndSettle();
    await _tap(t, _in(_files, 'file 115.txt'));
    await t.sendKeyEvent(LogicalKeyboardKey.f2);
    await t.pumpAndSettle();
    await t.enterText(_editor, 'half');
    await t.drag(_in(_files, 'file 118.txt'), const Offset(0, -120));
    await t.pumpAndSettle();
    expect(_typed(t), 'half');
    expect(shell.client.writes, isEmpty);
    await _tap(t, _in(_files, 'file 121.txt'));
    await t.pump(const Duration(seconds: 1));
    expect(_editor, findsNothing);
    expect(shell.client.writes, ['operations/movefile']);
    expect(shell.state(0).selected, {'file 121.txt'});
  });

  _test('folding keeps a half-typed name in sight', (t) async {
    final shell = await _pump(
      t,
      device: DeviceForm.tablet,
      size: const Size(673, 841),
    );
    addTearDown(t.view.resetViewInsets);
    _position(t).jumpTo(48.0 * 78);
    await t.pumpAndSettle();
    await _tap(t, _in(_files, 'file 144.txt'));
    await t.sendKeyEvent(LogicalKeyboardKey.f2);
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    await t.pumpAndSettle();
    expect(_editor.hitTestable(), findsOneWidget);
    await t.enterText(_editor, 'half');
    await shell.resize(_phone);
    expect(find.byType(ExplorerCompactShell), findsOneWidget);
    expect(_editor.hitTestable(), findsOneWidget);
    expect(_typed(t), 'half');
    expect(t.getRect(_editor).bottom, lessThanOrEqualTo(500));
    await shell.resize(const Size(841, 673));
    expect(_editor.hitTestable(), findsOneWidget);
    expect(_typed(t), 'half');
    expect(t.getRect(_editor).bottom, lessThanOrEqualTo(373));
    expect(shell.client.writes, isEmpty);
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump(const Duration(seconds: 1));
    expect(shell.client.writes, hasLength(1));
  });

  _test('unfolding keeps the name typed in the dialog of a phone', (t) async {
    final shell = await _pump(t, device: DeviceForm.tablet);
    _position(t).jumpTo(60.0 * 38);
    await t.pumpAndSettle();
    await t.longPress(_in(_files, 'file 101.txt'));
    await t.pumpAndSettle();
    await _tap(t, find.byKey(const ValueKey('compact more')));
    await _tap(t, _in(_sheet, 'Rename'));
    final name = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await t.enterText(name, 'half');
    await shell.resize(const Size(673, 841));
    expect(find.byType(ExplorerMediumShell), findsOneWidget);
    expect(_in(find.byType(AlertDialog), 'half'), findsOneWidget);
    await _tap(t, find.widgetWithText(FilledButton, 'Rename'));
    await t.pump(const Duration(seconds: 1));
    expect(shell.client.writes, hasLength(1));
  });

  _test('a sheet, a menu and a search outlive turning and unfolding', (
    t,
  ) async {
    final shell = await _pump(t, device: DeviceForm.tablet);
    await _tap(t, find.byKey(const ValueKey('compact sort')));
    expect(_sheet, findsOneWidget);
    await shell.resize(const Size(841, 673));
    expect(await _back(t), isTrue);
    expect(_sheet, findsNothing);

    await t.longPress(_in(_files, 'Folder 101'));
    await t.pumpAndSettle();
    expect(_menu, findsOneWidget);
    await shell.resize(_phone);
    if (_menu.evaluate().isNotEmpty) await _back(t);
    expect(_menu, findsNothing);
    expect(shell.state(0).selected, {'Folder 101'});
    expect(await _back(t), isTrue);
    expect(shell.state(0).selected, isEmpty);

    await _tap(t, find.byTooltip('Search work'));
    await t.enterText(find.byType(TextField), '101');
    await t.pumpAndSettle();
    await shell.resize(const Size(841, 673));
    expect(shell.state(0).filter, '101');
    await shell.resize(_phone);
    expect(shell.state(0).filter, '101');
    expect(find.widgetWithText(TextField, '101'), findsOneWidget);
    expect(await _back(t), isTrue);
    expect(shell.state(0).filter, '');
  });

  _test('every sheet leaves something beside it to press', (t) async {
    // An iPhone has no Back.
    await _pump(t, size: const Size(568, 320));
    for (final id in ['new', 'sort', 'view', 'transfers', 'more']) {
      await _tap(t, find.byKey(ValueKey('compact $id')));
      expect(find.byType(BottomSheet), findsOneWidget, reason: id);
      await t.tapAt(const Offset(284, 16));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing, reason: id);
    }
  });

  _test('a finger in a narrow window used with a mouse', (t) async {
    final shell = await _pump(
      t,
      device: DeviceForm.desktop,
      size: const Size(420, 700),
    );
    await t.tap(_in(_files, 'Folder 101'), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    // Nothing on screen says that files are being picked, so none is added.
    await _tap(t, _in(_files, 'Folder 102'));
    expect(shell.state(0).selected, {'Folder 102'});
    await t.longPress(_in(_files, 'Folder 103'));
    await t.pumpAndSettle();
    expect(shell.state(0).selected, {'Folder 103'});
    expect(_menu, findsOneWidget);
  });

  _test('Back in a tab opened on a folder goes up before it leaves', (t) async {
    final shell = await _pump(t);
    shell.container
        .read(windowTabsProvider.notifier)
        .openNew(remote: kDrive, path: 'Folder 100');
    await t.pumpAndSettle();
    expect(shell.state(0).path, 'Folder 100');
    expect(await _back(t), isTrue);
    expect(shell.state(0).path, '');
    expect(shell.container.read(windowTabsProvider).tabs, hasLength(2));
    // This PC, then the tab from before and its own This PC.
    expect(await _back(t), isTrue);
    expect(shell.state(0).remote, isNull);
    expect(shell.container.read(windowTabsProvider).current, 1);
    expect(await _back(t), isTrue);
    expect(shell.container.read(windowTabsProvider).current, 0);
    expect(shell.state(0).remote, kDrive);
    expect(await _back(t), isTrue);
    expect(shell.state(0).remote, isNull);
    expect(await _back(t), isFalse);
    expect(shell.container.read(windowTabsProvider).tabs, hasLength(2));
  });
}

Map<String, dynamic> _entry(String path, {bool dir = false}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : 2048,
};

class _Device extends DeviceFormController {
  _Device(this.form);
  final DeviceForm form;
  @override
  DeviceForm build() => form;
}
