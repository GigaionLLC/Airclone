/// The medium form of the Explorer layout, and what changing the form, the
/// input or the size keeps.
library;

import 'dart:ui' show PointerDeviceKind;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/side_panes.dart';
import 'package:airclone/src/ui/explorer/explorer_content.dart';
import 'package:airclone/src/ui/explorer/explorer_details_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_medium_shell.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_pane_caption.dart';
import 'package:airclone/src/ui/explorer/explorer_tabs.dart';
import 'package:airclone/src/ui/explorer/explorer_this_pc.dart';
import 'package:airclone/src/ui/explorer/explorer_wide_shell.dart';
import 'package:airclone/src/ui/layout_kit/sides_fit.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/explorer_names.dart';
import 'support/shell_harness.dart';
import 'support/split_rig.dart' show splitButton;

final _nav = find.byType(ExplorerNavPane);
final _files = find.byType(ExplorerFileArea);
final _menu = find.byType(ExplorerMenuPanel);
final _button = find.byKey(const ValueKey('nav-button'));
Finder _in(Finder region, String text) =>
    find.descendant(of: region, matching: find.text(text));

Future<Shell> _pump(
  WidgetTester t, {
  Size size = const Size(768, 1024),
  DeviceForm device = DeviceForm.tablet,
}) async {
  final shell = await pumpShell(
    t,
    skin: Skin.windows,
    size: size,
    prefs: {
      'layout_${device.name}': 'explorer',
      'show_experimental_layouts': true,
    },
    client: ShellClient()
      ..folders = {
        '': [
          for (var i = 0; i < 80; i++) _entry('file ${100 + i}.txt'),
          _entry('Photos', dir: true),
        ],
        'Photos': [_entry('Photos/one.txt'), _entry('Photos/two.txt')],
      },
    overrides: [deviceFormProvider.overrideWith(() => _Device(device))],
  );
  return shell;
}

void _test(String name, Future<void> Function(WidgetTester) body) =>
    testWidgets(name, (t) async {
      await body(t);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    }, variant: shellPlatform);

/// The Back of the system. False when it would have left the app.
Future<bool> _back(WidgetTester t) async {
  final stays = !Navigator.of(t.element(find.byType(ExplorerContent))).canPop();
  final pop = ModalRoute.of(
    t.element(find.byType(ExplorerContent)),
  )!.popDisposition;
  if (pop == RoutePopDisposition.bubble) return false;
  expect(stays, isTrue);
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
  return true;
}

void main() {
  _test('the drawer opens from its button and closes by itself', (t) async {
    final shell = await _pump(t);
    expect(_nav, findsNothing);

    await t.tap(_button);
    await t.pumpAndSettle();
    expect(_nav, findsOneWidget);
    await t.tap(_in(_nav, 'box'));
    await t.pumpAndSettle();
    expect(shell.state(0).remote, kBox);
    expect(_nav, findsNothing);

    // Beside it, without pressing what is behind.
    shell.pane(0).selectOnly('file 101.txt');
    await t.tap(_button);
    await t.pumpAndSettle();
    await t.tapAt(const Offset(700, 500));
    await t.pumpAndSettle();
    expect(_nav, findsNothing);
    expect(shell.state(0).selected, {'file 101.txt'});

    await t.tap(_button);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(_nav, findsNothing);
    expect(shell.state(0).selected, {'file 101.txt'});
    // And none of this is what a wide window goes by.
    expect(shell.container.read(sidebarVisibleProvider), isTrue);
  });

  _test('Back closes, clears, goes back, and then leaves the app', (t) async {
    final shell = await _pump(t);
    // Home is where the tab began.
    await shell.pane(0).navigateTo('Photos');
    shell.pane(0).setFilter('o');
    shell.pane(0).selectOnly('one.txt');
    await t.pumpAndSettle();
    await t.tap(_button);
    await t.pumpAndSettle();
    await t.longPress(_in(_nav, 'box'));
    await t.pumpAndSettle();
    expect(_menu, findsOneWidget);

    expect(await _back(t), isTrue);
    expect(_menu, findsNothing);
    expect(_nav, findsOneWidget);
    expect(await _back(t), isTrue);
    expect(_nav, findsNothing);
    expect(shell.state(0).selected, {'one.txt'});
    expect(await _back(t), isTrue);
    expect(shell.state(0).selected, isEmpty);
    expect(shell.state(0).filter, 'o');
    expect(await _back(t), isTrue);
    expect(shell.state(0).filter, '');
    expect(shell.state(0).path, 'Photos');
    var steps = 0;
    while (await _back(t)) {
      steps++;
      expect(steps, lessThan(5));
    }
    expect(steps, greaterThan(0));
    expect(shell.pane(0).canBack, isFalse);
  });

  _test('a long press opens the menu of a tab and a place', (t) async {
    final shell = await _pump(t);
    Future<void> menuOf(Finder what, String has) async {
      await t.longPress(what);
      await t.pumpAndSettle();
      expect(_menu, findsOneWidget, reason: has);
      expect(_in(_menu, has), findsOneWidget);
      await _back(t);
      expect(_menu, findsNothing);
    }

    // Files are picked that way, as on a phone.
    await t.longPress(_in(_files, 'file 101.txt'));
    await t.pumpAndSettle();
    expect(_menu, findsNothing);
    expect(shell.state(0).selected, {'file 101.txt'});
    await menuOf(_in(find.byType(ExplorerTabStrip), 'work'), 'Duplicate tab');
    shell.pane(0).goHome();
    await t.pumpAndSettle();
    await menuOf(_in(find.byType(ExplorerThisPc), 'box'), 'Test connection');
  });

  _test('a finger scrolls the tabs without moving or picking one', (t) async {
    final shell = await _pump(t);
    final win = shell.container.read(windowTabsProvider.notifier);
    for (var i = 0; i < 8; i++) {
      win.openNew();
    }
    await t.pumpAndSettle();
    final before = shell.container.read(windowTabsProvider);
    final strip = find.descendant(
      of: find.byType(ExplorerTabStrip),
      matching: find.byType(Scrollable),
    );
    final at = t.state<ScrollableState>(strip).position;
    final was = at.pixels;
    expect(was, greaterThan(0));
    await t.drag(strip, const Offset(300, 0));
    await t.pumpAndSettle();
    expect(at.pixels, lessThan(was));
    expect(shell.container.read(windowTabsProvider), before);
  });

  for (final size in const [
    Size(640, 900),
    Size(768, 1024),
    Size(1024, 768),
    Size(1387, 781),
  ]) {
    _test('the details stand beside the files at ${size.width}', (t) async {
      final shell = await _pump(t, size: size);
      final width = t.getSize(_files).width;
      shell.container.read(sidePanesProvider.notifier).toggle(SidePane.details);
      await t.pumpAndSettle();
      final pane = t.getRect(find.byType(ExplorerDetailsPane));
      expect(pane.right, size.width);
      expect(pane.width, greaterThanOrEqualTo(ExplorerDetailsPane.minWidth));
      for (final view in ViewMode.values) {
        if (view == ViewMode.columns) continue;
        shell.pane(0).setViewMode(view);
        await t.pumpAndSettle();
        expect(
          t.getRect(_files).right,
          lessThanOrEqualTo(pane.left),
          reason: view.name,
        );
      }
      shell.pane(0).setViewMode(ViewMode.list);
      await t.pumpAndSettle();
      await t.tap(_in(_files, 'file 102.txt'));
      await t.pumpAndSettle();
      expect(shell.state(0).selected, {'file 102.txt'});
      await t.tap(find.byTooltip('Close details'));
      await t.pumpAndSettle();
      expect(find.byType(ExplorerDetailsPane), findsNothing);
      expect(t.getSize(_files).width, width);
    });
  }

  for (final (device, size) in const [
    (DeviceForm.desktop, Size(1280, 800)),
    (DeviceForm.tablet, Size(1024, 768)),
    (DeviceForm.phone, Size(360, 740)),
  ]) {
    _test('the X is not on the picture, ${device.name}', (t) async {
      final shell = await _pump(t, size: size, device: device);
      shell.pane(0).selectOnly('file 102.txt');
      shell.container.read(sidePanesProvider.notifier).toggle(SidePane.details);
      await t.pumpAndSettle();
      final pane = find.byType(ExplorerDetailsPane);
      final x = t.getRect(find.byTooltip('Close details'));
      expect(t.getRect(pane).contains(x.center), isTrue);
      expect(
        x.overlaps(
          t.getRect(
            find.descendant(of: pane, matching: find.byType(Scrollable)).first,
          ),
        ),
        isFalse,
      );
    });
  }

  _test('turning the tablet and attaching a mouse keep everything', (t) async {
    final shell = await _pump(t, size: const Size(1280, 800));
    expect(find.byType(ExplorerMediumShell), findsOneWidget);
    shell.pane(0).selectOnly('file 105.txt');
    final scroll = find.descendant(
      of: _files,
      matching: find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      ),
    );
    ScrollPosition at() => t.state<ScrollableState>(scroll.first).position;
    // A whole number of rows down, in either size of row.
    at().jumpTo(48.0 * 20);
    await t.pumpAndSettle();
    final listed = shell.client.sent('operations/list').length;
    String first() =>
        [
              for (final e
                  in find.textContaining('file ').hitTestable().evaluate())
                (e.widget as Text).data ?? '',
            ]
            .where((n) => n.startsWith('file '))
            .reduce((a, b) => a.compareTo(b) < 0 ? a : b);
    final top = first();

    shell.set(singlePaneProvider, false);
    await shell.pane(1).open(shell.state(0).remote!);
    await t.pumpAndSettle();
    await shell.resize(const Size(800, 1280));
    expect(find.byType(ExplorerPaneCaption), findsNWidgets(2));
    // One above the other.
    expect(_files, findsNWidgets(2));
    await t.tap(find.byType(ExplorerPaneCaption).last);
    await t.pumpAndSettle();
    expect(shell.container.read(activePaneProvider), 1);
    await t.tap(find.byType(ExplorerPaneCaption).first);
    await t.pumpAndSettle();
    await shell.resize(const Size(1280, 800));
    expect(_files, findsNWidgets(2));
    shell.set(singlePaneProvider, true);
    await t.pumpAndSettle();
    expect(first(), top);

    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(5, 5));
    await t.pumpAndSettle();
    expect(find.byType(ExplorerWideShell), findsOneWidget);
    expect(first(), top);
    expect(shell.state(0).selected, {'file 105.txt'});
    await mouse.removePointer();
    await t.pumpAndSettle();
    expect(find.byType(ExplorerMediumShell), findsOneWidget);
    expect(first(), top);
    // The split listed its own copy of the folder once, and this side was looked
    // at again when it came back.
    expect(
      shell.client.sent('operations/list').length,
      lessThanOrEqualTo(listed + 2),
    );
  });

  _test('two panes are not offered where they do not fit', (t) async {
    final shell = await _pump(
      t,
      size: const Size(500, 360),
      device: DeviceForm.desktop,
    );
    expect(shell.container.read(sidePanesProvider).sides, SidesFit.no);
    await t.tap(splitButton.first);
    await t.pumpAndSettle();
    expect(shell.container.read(singlePaneProvider), isTrue);
  });

  _test('leaving the layout puts the side panes back beside', (t) async {
    final shell = await _pump(t);
    expect(shell.container.read(sidePanesProvider).floating, isNotEmpty);
    await shell.container
        .read(savedLayoutsProvider.notifier)
        .set(DeviceForm.tablet, AppLayout.airclone);
    await t.pumpAndSettle();
    expect(shell.container.read(sidePanesProvider).floating, isEmpty);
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
