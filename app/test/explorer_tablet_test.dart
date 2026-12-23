/// Found on a tablet: picking files with fingers, menus and the system's Back,
/// a mouse that drags files and one that is taken away.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_row.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_drag.dart';
import 'package:airclone/src/ui/explorer/explorer_medium_shell.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_shell.dart';
import 'package:airclone/src/ui/explorer/explorer_this_pc.dart';
import 'package:airclone/src/ui/explorer/explorer_wide_shell.dart';
import 'package:airclone/src/ui/layout_kit/rename_field.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone/src/ui/touch.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/explorer_names.dart';
import 'support/shell_harness.dart';

final _files = find.byType(ExplorerFileArea);
final _menu = find.byType(ExplorerMenuPanel);
final _ticks = find.byType(ExplorerCompactTick);
Finder _in(Finder region, String text) =>
    find.descendant(of: region, matching: find.text(text));
Finder _menuOf(String name) => find.bySemanticsLabel('Menu of $name');

Future<Shell> _pump(
  WidgetTester t, {
  Size size = const Size(1280, 800),
  bool dual = false,
}) => pumpShell(
  t,
  skin: Skin.windows,
  size: size,
  dual: dual,
  prefs: {'layout_tablet': 'explorer', 'show_experimental_layouts': true},
  overrides: [deviceFormProvider.overrideWith(_Tablet.new)],
);

void _test(String name, Future<void> Function(WidgetTester) body) =>
    testWidgets(name, (t) async {
      await body(t);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    }, variant: shellPlatform);

/// Whether the app would stay when Back came now.
bool _stays(WidgetTester t) =>
    ModalRoute.of(t.element(find.byType(ExplorerShell)))!.popDisposition !=
    RoutePopDisposition.bubble;

/// A swipe in from the edge: the system takes the finger away and says Back.
Future<void> _swipeBack(WidgetTester t) async {
  final finger = await t.startGesture(const Offset(2, 500));
  await t.pump(const Duration(milliseconds: 30));
  await finger.cancel();
  await t.pump();
  expect(_stays(t), isTrue);
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
}

void main() {
  for (final view in [ViewMode.list, ViewMode.grid, ViewMode.tree]) {
    _test('fingers pick several files, ${view.name}', (t) async {
      final shell = await _pump(t);
      shell.pane(0).setViewMode(view);
      await t.pumpAndSettle();
      Set<String> picked() => view == ViewMode.tree
          ? shell.state(0).tree.selected
          : shell.state(0).selected;
      Future<void> tap(String name) async {
        await t.tap(_in(_files, name));
        await t.pumpAndSettle();
      }

      // Without picking, a tap selects just the one.
      await tap('alpha.txt');
      await tap('beta.txt');
      expect(picked(), {'beta.txt'});
      expect(_ticks, findsNothing);

      await t.longPress(_in(_files, 'beta.txt'));
      await t.pumpAndSettle();
      expect(_menu, findsNothing);
      expect(_ticks, findsNWidgets(4));
      await tap('gamma.txt');
      await tap('Photos');
      expect(picked(), {'beta.txt', 'gamma.txt', 'Photos'});
      await tap('gamma.txt');
      expect(picked(), {'beta.txt', 'Photos'});
      expect(shell.state(0).path, '');

      expect(_stays(t), isTrue);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(picked(), isEmpty);
      expect(_ticks, findsNothing);
      await tap('alpha.txt');
      await tap('beta.txt');
      expect(picked(), {'beta.txt'});
    });

    _test('holding a file picks nothing else, ${view.name}', (t) async {
      final shell = await _pump(t);
      shell.pane(0).setViewMode(view);
      await t.pumpAndSettle();
      Set<String> picked() => view == ViewMode.tree
          ? shell.state(0).tree.selected
          : shell.state(0).selected;
      if (view != ViewMode.tree) {
        // Back selects the folder one comes from.
        await shell.pane(0).navigateTo('Photos');
        await t.pumpAndSettle();
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      } else {
        await t.tap(_in(_files, 'Photos'));
        await t.pumpAndSettle();
      }
      expect(picked(), {'Photos'});
      await t.longPress(_in(_files, 'beta.txt'));
      await t.pumpAndSettle();
      expect(picked(), {'beta.txt'});
      await t.longPress(_in(_files, 'gamma.txt'));
      await t.pumpAndSettle();
      expect(picked(), {'beta.txt', 'gamma.txt'});
    });

    _test('every item has a button for its menu, ${view.name}', (t) async {
      final shell = await _pump(t);
      shell.pane(0).setViewMode(view);
      await t.pumpAndSettle();
      final button = t.getSize(_menuOf('beta.txt'));
      expect(button.width, 48);
      expect(button.height, greaterThanOrEqualTo(46)); // and 2 between rows
      await t.tap(_menuOf('beta.txt'));
      await t.pumpAndSettle();
      expect(_in(_menu, 'Download'), findsOneWidget);
      expect(
        view == ViewMode.tree
            ? shell.state(0).tree.selected
            : shell.state(0).selected,
        {'beta.txt'},
      );
    });
  }

  _test('the menu button can be seen on a dark picture', (t) async {
    final shell = await _pump(t);
    Finder plate() => find.descendant(
      of: _menuOf('beta.txt'),
      matching: find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).shape == BoxShape.circle &&
            (w.decoration as BoxDecoration).color!.a == 1,
      ),
    );
    shell.pane(0).setViewMode(ViewMode.grid);
    await t.pumpAndSettle();
    expect(plate(), findsOneWidget);
    shell.pane(0).setViewMode(ViewMode.list);
    await t.pumpAndSettle();
    expect(plate(), findsNothing);
  });

  _test('a place on This PC has a button for its menu', (t) async {
    final shell = await _pump(t);
    shell.pane(0).goHome();
    await t.pumpAndSettle();
    await t.tap(
      find.descendant(
        of: find.byType(ExplorerThisPc),
        matching: _menuOf('box'),
      ),
    );
    await t.pumpAndSettle();
    expect(_in(_menu, 'Test connection'), findsOneWidget);
  });

  /// The menu of a place on This PC, which a long press has always opened.
  Future<void> placeMenu(WidgetTester t, Shell shell) async {
    shell.pane(0).goHome();
    await t.pumpAndSettle();
    await t.longPress(_in(find.byType(ExplorerThisPc), 'box'));
    await t.pumpAndSettle();
    expect(_menu, findsOneWidget);
  }

  _test('a swipe back closes the menu and does nothing else', (t) async {
    final shell = await _pump(t);
    await placeMenu(t, shell);
    await _swipeBack(t);
    expect(_menu, findsNothing);
    expect(find.byType(ExplorerThisPc), findsOneWidget);

    await shell.pane(0).open(kDrive);
    await t.pumpAndSettle();
    await t.tap(_menuOf('beta.txt'));
    await t.pumpAndSettle();
    await _swipeBack(t);
    expect(_menu, findsNothing);
    expect(shell.state(0).selected, {'beta.txt'});
  });

  _test('a menu leaves the Back key to the system', (t) async {
    final shell = await _pump(t);
    await placeMenu(t, shell);
    final node = FocusManager.instance.primaryFocus!;
    KeyEventResult press(LogicalKeyboardKey key) => node.onKeyEvent!(
      node,
      KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.browserBack,
        logicalKey: key,
        timeStamp: Duration.zero,
      ),
    );
    expect(press(LogicalKeyboardKey.keyQ), KeyEventResult.handled);
    // Android does nothing with a key that was used.
    expect(press(LogicalKeyboardKey.goBack), KeyEventResult.ignored);
  });

  _test('a tap beside a menu only closes it', (t) async {
    final shell = await _pump(t);
    await placeMenu(t, shell);
    // It has a menu too, which stays closed.
    await t.tapAt(t.getCenter(find.byKey(const ValueKey('more'))));
    await t.pumpAndSettle();
    expect(_menu, findsNothing);

    await shell.pane(0).open(kDrive);
    await t.pumpAndSettle();
    await t.tap(_menuOf('beta.txt'));
    await t.pumpAndSettle();
    await t.tapAt(t.getCenter(_in(_files, 'alpha.txt')));
    await t.pumpAndSettle();
    expect(_menu, findsNothing);
    expect(shell.state(0).selected, {'beta.txt'});
  });

  _test('a long menu ends above the bar of the system', (t) async {
    t.view.viewPadding = const FakeViewPadding(top: 24, bottom: 32);
    t.view.padding = const FakeViewPadding(top: 24, bottom: 32);
    addTearDown(t.view.resetViewPadding);
    addTearDown(t.view.resetPadding);
    await _pump(t, size: const Size(1280, 500));
    await t.tap(find.byKey(const ValueKey('more')));
    await t.pumpAndSettle();
    final panel = find.descendant(
      of: _menu,
      matching: find.byType(IntrinsicWidth),
    );
    expect(t.getRect(panel).bottom, lessThanOrEqualTo(500 - 32));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
  });

  for (final view in [ViewMode.list, ViewMode.grid]) {
    _test('no tick covers the size while renaming, ${view.name}', (t) async {
      final shell = await _pump(t);
      shell.pane(0).setViewMode(view);
      await t.pumpAndSettle();
      await t.longPress(_in(_files, 'beta.txt'));
      await t.pumpAndSettle();
      final before = t.widgetList(_ticks).length;
      await t.tap(find.bySemanticsLabel('Rename'));
      await t.pumpAndSettle();
      expect(find.byType(KitRenameField), findsOneWidget);
      expect(_ticks, findsNWidgets(before - 1));
    });
  }

  _test('the name box is high enough for a finger', (t) async {
    await _pump(t);
    await t.tap(_in(_files, 'beta.txt'));
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.f2);
    await t.pumpAndSettle();
    final box = find.byType(ExplorerRenameField);
    // With the text of these tests, which is half as big.
    expect(t.getSize(box).height, inInclusiveRange(22, 46));
  });

  _test('a mouse that went without a word gives way to fingers', (t) async {
    final shell = await _pump(t);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(5, 5));
    await t.pumpAndSettle();
    expect(find.byType(ExplorerWideShell), findsOneWidget);
    // Nothing tells that it was unplugged.
    await t.tap(_in(_files, 'beta.txt'));
    await t.pumpAndSettle();
    expect(find.byType(ExplorerMediumShell), findsOneWidget);
    expect(shell.state(0).selected, {'beta.txt'});
    // It was only lying still.
    await mouse.moveTo(const Offset(9, 9));
    await t.pumpAndSettle();
    expect(find.byType(ExplorerWideShell), findsOneWidget);
    await mouse.removePointer();
    await t.pumpAndSettle();
  });

  group('dragged with a mouse by the app itself', () {
    setUp(() => debugDragsInApp = true);
    tearDown(() => debugDragsInApp = null);

    Future<TestGesture> grab(WidgetTester t, String name) async {
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(5, 5));
      await t.pumpAndSettle();
      // The room beside a name draws a box instead.
      final text = t.getRect(_in(_files.first, name));
      await mouse.down(text.centerLeft + const Offset(6, 0));
      await mouse.moveBy(const Offset(3, 0));
      await t.pump();
      expect(find.byType(ExplorerDragPicture), findsNothing);
      await mouse.moveBy(const Offset(20, 0));
      await t.pump();
      expect(find.byType(ExplorerDragPicture), findsOneWidget);
      return mouse;
    }

    Future<void> drop(WidgetTester t, TestGesture mouse) async {
      await mouse.up();
      await t.pump();
      expect(find.byType(ExplorerDragPicture), findsNothing);
      expect(find.byType(ExplorerDropLabel), findsNothing);
      await t.pump(const Duration(seconds: 1));
      await mouse.removePointer();
      await t.pump(const Duration(seconds: 1));
    }

    _test('to the other side', (t) async {
      final shell = await _pump(t, dual: true);
      await shell.pane(1).navigateTo('Photos');
      await t.pumpAndSettle();
      final mouse = await grab(t, 'alpha.txt');
      await mouse.moveTo(t.getCenter(_files.last));
      await t.pump();
      expect(_in(find.byType(ExplorerDropLabel), 'Copy to Photos'), findsOne);
      await drop(t, mouse);
      final sent = shell.client.sent('operations/copyfile').single;
      expect(sent['srcFs'], 'work:');
      expect(sent['srcRemote'], 'alpha.txt');
      expect(sent['dstFs'], 'box:');
      expect(sent['dstRemote'], 'Photos/alpha.txt');
    });

    _test('into a folder, and to the navigation pane', (t) async {
      final shell = await _pump(t);
      var mouse = await grab(t, 'alpha.txt');
      await mouse.moveTo(t.getCenter(_in(_files, 'Photos')));
      await t.pump();
      expect(_in(find.byType(ExplorerDropLabel), 'Copy to Photos'), findsOne);
      // The folder says it is the target. No veil lies over all the files.
      final veil = Colors.black.withValues(alpha: 0.12);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).color == veil,
        ),
        findsNothing,
      );
      await drop(t, mouse);
      expect(
        shell.client.sent('operations/copyfile').single['dstRemote'],
        'Photos/alpha.txt',
      );
      shell.client.calls.clear();

      await shell.pane(0).navigateTo('Photos');
      await t.pumpAndSettle();
      mouse = await grab(t, 'one.txt');
      final box = _in(find.byType(ExplorerNavPane), 'box');
      await t.ensureVisible(box.first);
      await t.pump();
      await mouse.moveTo(t.getCenter(box.first));
      await t.pump();
      expect(_in(find.byType(ExplorerDropLabel), 'Copy to box'), findsOne);
      await drop(t, mouse);
      final sent = shell.client.sent('operations/copyfile').single;
      expect(sent['dstFs'], 'box:');
      expect(sent['dstRemote'], 'one.txt');
    });

    _test('where it came from does nothing, and a finger only scrolls', (
      t,
    ) async {
      final shell = await _pump(t);
      final mouse = await grab(t, 'alpha.txt');
      await mouse.moveBy(const Offset(0, 300));
      await t.pump();
      await drop(t, mouse);
      expect(shell.client.writes, isEmpty);

      final finger = await t.startGesture(
        t.getCenter(_in(_files, 'alpha.txt')),
      );
      await finger.moveBy(const Offset(60, 0));
      await t.pump();
      expect(find.byType(ExplorerDragPicture), findsNothing);
      await finger.up();
      await t.pumpAndSettle();
      expect(shell.client.writes, isEmpty);
    });
  });
}

class _Tablet extends DeviceFormController {
  @override
  DeviceForm build() => DeviceForm.tablet;
}
