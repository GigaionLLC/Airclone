// The window's own title bar in the Explorer layout, over a made-up runner
// (windows/runner/title_bar.cpp). What Windows itself does with the answers, a
// person or a script has to check on a real window.
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/skin.dart';
import 'package:airclone/src/state/title_bar.dart';
import 'package:airclone/src/ui/explorer/explorer_menu.dart';
import 'package:airclone/src/ui/explorer/explorer_tabs.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/look_intro.dart';
import 'package:airclone/src/ui/quick_look.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/window_buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/explorer_names.dart';
import 'support/shell_harness.dart';

const _channel = MethodChannel('airclone/window');

class _Runner {
  _Runner(this.t, {this.answers = true}) {
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
      call,
    ) async {
      calls.add(call);
      if (call.method != 'setTitleBar' || !answers) return null;
      return state..['enabled'] = call.arguments;
    });
  }
  final WidgetTester t;

  /// False: one that knows nothing of title bars.
  final bool answers;
  final calls = <MethodCall>[];
  final state = <String, Object?>{
    'enabled': false,
    'fullScreen': false,
    'maximized': false,
    'active': true,
    'maxButton': 'normal',
  };

  /// What was asked of the title bar, in order.
  List<Object?> get asked => [
    for (final c in calls)
      if (c.method == 'setTitleBar') c.arguments,
  ];
  int count(String method) => calls.where((c) => c.method == method).length;
  List<int> region(String name) =>
      (calls.lastWhere((c) => c.method == 'setTitleBarRegions').arguments
              as Map)[name]
          as List<int>;

  /// What Windows reports by itself.
  Future<void> tell(Map<String, Object?> change) async {
    state.addAll(change);
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      _channel.name,
      _channel.codec.encodeMethodCall(MethodCall('titleBarState', state)),
      (_) {},
    );
    await _settle(t);
  }
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 200));
  }
}

BuildContext _home(WidgetTester t) => t.element(find.byType(HomeScreen));
ProviderContainer _app(WidgetTester t) => ProviderScope.containerOf(_home(t));
Finder _button(String label) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.label == label,
);
Rect _strip(WidgetTester t) => t.getRect(find.byType(ExplorerTabStrip));

void _test(
  String name,
  Future<void> Function(WidgetTester t, _Runner runner) body, {
  Size size = const Size(1280, 800),
  bool answers = true,
  bool supported = true,
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
}) => testWidgets(name, (t) async {
  final runner = _Runner(t, answers: answers);
  await pumpApp(
    t,
    size: size,
    prefs: {
      'layout_desktop': 'explorer',
      'show_experimental_layouts': true,
      'look_intro_seen': true,
      ...prefs,
    },
    overrides: [
      titleBarSupportedProvider.overrideWithValue(supported),
      ...overrides,
    ],
  );
  await _settle(t);
  await body(t, runner);
  expect(t.takeException(), isNull);
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 5));
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
}, variant: shellPlatform);

void main() {
  _test('the tabs stand in the title bar and take only their own width', (
    t,
    runner,
  ) async {
    expect(runner.asked, [true]);
    expect(_strip(t).topLeft, Offset.zero);
    final end = _strip(t).right.round();
    // With the buttons for a new tab and for a split.
    expect(end, lessThan(360));
    expect(runner.region('drag'), [end, 0, 1280 - 138, 42]);
    expect(runner.region('max'), [1280 - 92, 0, 1280 - 46, 42]);

    // The same window on a monitor at 150%, in its own pixels.
    t.view.devicePixelRatio = 1.25;
    await _settle(t);
    expect(runner.region('max'), [1165, 0, 1223, 53]);
    t.view.devicePixelRatio = 1;
    await _settle(t);

    // However many tabs there are, some of the bar is left.
    for (var i = 0; i < 30; i++) {
      _app(t).read(paneProvider(0).notifier).newTab();
    }
    await _settle(t);
    final drag = runner.region('drag');
    expect(drag[2], 1280 - 138);
    expect(drag[2] - drag[0], inInclusiveRange(48, 60));

    // Nothing moved, nothing sent.
    final before = runner.calls.length;
    t.binding.scheduleFrame();
    await _settle(t);
    expect(runner.count('setTitleBarRegions'), greaterThan(2));
    expect(runner.calls.length, before);
  });

  _test('a runner that does not answer leaves the ordinary title bar', (
    t,
    runner,
  ) async {
    expect(runner.asked, [true]);
    expect(_button('Close'), findsNothing);
    expect(runner.count('setTitleBarRegions'), 0);
    expect(MediaQuery.paddingOf(_home(t)).top, 0);
  }, answers: false);

  _test('other systems are never asked', (t, runner) async {
    expect(find.byType(ExplorerTabStrip), findsOneWidget);
    expect(runner.asked, isEmpty);
    showSettingsDialog(_home(t));
    await _settle(t);
    expect(find.text('Use the Windows title bar'), findsNothing);
  }, supported: false);

  _test('the Airclone layout never asks', (t, runner) async {
    expect(runner.asked, isEmpty);
    expect(_button('Close'), findsNothing);
    showSettingsDialog(_home(t));
    await _settle(t);
    expect(find.text('Use the Windows title bar'), findsNothing);
  }, prefs: {'layout_desktop': 'airclone'});

  _test('switching the layout gives the title bar back and takes it again', (
    t,
    runner,
  ) async {
    final layouts = _app(t).read(savedLayoutsProvider.notifier);
    await layouts.set(DeviceForm.desktop, AppLayout.airclone);
    await _settle(t);
    expect(runner.asked, [true, false]);
    expect(_button('Close'), findsNothing);
    expect(MediaQuery.paddingOf(_home(t)).top, 0);
    await layouts.set(DeviceForm.desktop, AppLayout.explorer);
    await _settle(t);
    expect(runner.asked, [true, false, true]);
    // The runner forgot them, so they are sent again.
    expect(runner.calls.last.method, 'setTitleBarRegions');
  });

  _test(
    'falling back to the Airclone layout gives the title bar back',
    (t, runner) async {
      expect(runner.asked, [true]);
      // The layout is being tested here, and those are hidden.
      await _app(t).read(showExperimentalLayoutsProvider.notifier).set(false);
      await _settle(t);
      expect(runner.asked, [true, false]);
    },
    overrides: [
      layoutStatusProvider.overrideWithValue(
        (layout, _) => layout == AppLayout.airclone
            ? LayoutStatus.confirmed
            : LayoutStatus.experimental,
      ),
    ],
  );

  _test('forms without the row of tabs have the ordinary title bar', (
    t,
    runner,
  ) async {
    Future<void> resize(double w, double h) async {
      t.view.physicalSize = Size(w, h);
      await _settle(t);
    }

    await resize(700, 700); // another arrangement with the same row
    expect(runner.asked, [true]);
    await resize(500, 700);
    expect(runner.asked, [true, false]);
    await resize(1280, 800);
    expect(runner.asked, [true, false, true]);
    await resize(1280, 420);
    expect(runner.asked.last, false);
  });

  _test('the setting works while running and is kept', (t, runner) async {
    showSettingsDialog(_home(t));
    await _settle(t);
    final row = find.byType(TitleBarSettingsRow);
    await t.ensureVisible(row);
    await _settle(t);
    final toggle = find.descendant(of: row, matching: find.byType(Switch));
    await t.tap(toggle);
    await _settle(t);
    expect(runner.asked, [true, false]);
    expect(_button('Maximize'), findsNothing);
    await t.tap(toggle);
    await _settle(t);
    expect(runner.asked, [true, false, true]);
    expect(_button('Maximize'), findsOneWidget);
  });

  _test('the setting is known before the first frame', (t, runner) async {
    expect(runner.asked, isEmpty);
  }, prefs: {'windows_title_bar': true});

  _test('an open dialog blocks neither the buttons nor moving the window', (
    t,
    runner,
  ) async {
    final drag = runner.region('drag');
    showSettingsDialog(_home(t));
    await _settle(t);
    // It keeps out of the bar.
    final dialog = find.byWidgetPredicate((w) => w is Dialog);
    final card = t.getRect(
      find.descendant(of: dialog, matching: find.byType(Material)).first,
    );
    expect(card.top, greaterThanOrEqualTo(42));
    expect(runner.region('drag'), drag);
    for (final (label, method) in [
      ('Minimize', 'minimize'),
      ('Maximize', 'toggleMaximize'),
      ('Close', 'close'),
    ]) {
      await t.tap(_button(label));
      await _settle(t);
      expect(runner.count(method), 1, reason: label);
      expect(dialog, findsOneWidget, reason: label);
      expect(
        find.semantics.byLabel(label),
        findsOne,
        reason: 'a screen reader finds $label behind a dialog too',
      );
    }
  });

  _test('a page over the whole window does not hold the window in place', (
    t,
    runner,
  ) async {
    // Opened in a narrow window, which is then made wide: the row of tabs is
    // below the page and may never have been laid out.
    t.view.physicalSize = const Size(500, 700);
    await _settle(t);
    expect(_button('Close'), findsNothing);
    final navigator = Navigator.of(_home(t));
    navigator.push<void>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('A page')),
          body: const SizedBox.expand(),
        ),
      ),
    );
    await _settle(t);
    for (final width in [1280, 900]) {
      t.view.physicalSize = Size(width.toDouble(), 800);
      await _settle(t);
      expect(runner.asked.last, true);
      expect(_button('Close'), findsOneWidget);
      expect(t.getRect(find.byType(BackButton)).top, greaterThanOrEqualTo(42));
      expect(runner.region('drag'), [0, 0, width - 138, 42]);
      expect(runner.region('max'), [width - 92, 0, width - 46, 42]);
    }
    // A menu of the page still gets its own clicks.
    showMenu<void>(
      context: t.element(find.text('A page')),
      position: const RelativeRect.fromLTRB(300, 0, 300, 0),
      items: [const PopupMenuItem(child: Text('Anything'))],
    );
    await _settle(t);
    expect(runner.region('drag'), [0, 0, 0, 0]);
    navigator.pop();
    await _settle(t);
    navigator.pop();
    await _settle(t);
    expect(runner.region('drag')[0], _strip(t).right.round());
  });

  _test('the page that asks for a look does not hold the window in place', (
    t,
    runner,
  ) async {
    showLookIntro(_home(t), LookIntroReason.settings);
    await _settle(t);
    expect(find.byType(LookIntroPage), findsOneWidget);
    expect(runner.region('drag')[3], 42);
  }, size: const Size(690, 800));

  _test('clicks for a menu over the bar do not go to Windows', (
    t,
    runner,
  ) async {
    expect(runner.region('drag')[3], 42);
    showExplorerMenu(
      t.element(find.byType(ExplorerTabStrip)),
      const Offset(500, 10),
      [ExplorerMenuItem(label: 'Anything', onSelected: () {})],
    );
    await _settle(t);
    expect(find.text('Anything'), findsOneWidget);
    expect(runner.region('drag'), [0, 0, 0, 0]);
    await t.tapAt(const Offset(700, 20));
    await _settle(t);
    expect(find.text('Anything'), findsNothing);
    expect(runner.region('drag')[3], 42);
  });

  _test('Quick Look stays below the bar', (t, runner) async {
    final pane = _app(t).read(paneProvider(0).notifier);
    await pane.open(kDrive);
    await _settle(t);
    final files = _app(t).read(paneProvider(0)).entries;
    showQuickLook(_home(t), kDrive, '', files, 1);
    await _settle(t);
    final name = find.text('alpha.txt').last;
    expect(t.getRect(name).top, greaterThan(42));
    // The dark behind it is not something to click.
    expect(runner.region('drag')[3], 42);
  });

  _test('shows what the window says about itself', (t, runner) async {
    await runner.tell({'maximized': true});
    expect(_button('Restore'), findsOneWidget);
    expect(_button('Maximize'), findsNothing);
    Color? fill() => t
        .widget<Container>(
          find.descendant(
            of: _button('Restore'),
            matching: find.byType(Container),
          ),
        )
        .color;
    expect(fill()!.a, 0);
    await runner.tell({'maxButton': 'hover'});
    expect(fill()!.a, greaterThan(0));

    await runner.tell({'fullScreen': true});
    expect(_button('Close'), findsNothing);
    expect(MediaQuery.paddingOf(_home(t)).top, 0);
    await runner.tell({'fullScreen': false});
    expect(_button('Close'), findsOneWidget);
  });

  _test('a contrast theme has the title bar Windows draws', (t, runner) async {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(highContrast: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _settle(t);
    expect(runner.asked, [true, false]);
    expect(_button('Close'), findsNothing);
  });

  test('the buttons can be read, however dark a dialog makes the bar', () {
    for (final strip in const [Color(0xFFF3F3F3), Color(0xFF202020)]) {
      for (final shade in [0.0, .38, .54, .94]) {
        final behind = Color.alphaBlend(
          Colors.black.withValues(alpha: shade),
          strip,
        );
        final (a, b) = (
          behind.computeLuminance() + .05,
          WindowButtons.inkOn(behind).computeLuminance() + .05,
        );
        expect(a > b ? a / b : b / a, greaterThan(4.5), reason: '$behind');
      }
    }
  });

  testWidgets('right to left the buttons are on the left', (t) async {
    final runner = _Runner(t);
    final routes = OpenRoutes();
    await t.pumpWidget(
      ProviderScope(
        overrides: [titleBarSupportedProvider.overrideWithValue(true)],
        child: MaterialApp(
          theme: AppTheme.build(Skin.windows, Brightness.light),
          navigatorObservers: [routes],
          builder: (_, child) => Directionality(
            textDirection: TextDirection.rtl,
            child: WindowButtons(routes: routes, child: child!),
          ),
          home: const SizedBox(),
        ),
      ),
    );
    final app = ProviderScope.containerOf(t.element(find.byType(SizedBox)));
    app.read(titleBarProvider.notifier).hold(routes);
    await _settle(t);
    expect(t.getRect(_button('Close')), const Rect.fromLTWH(0, 0, 46, 42));
    expect(t.getRect(_button('Minimize')).left, 92);
    expect(runner.region('max'), [
      for (final v in [46, 0, 92, 42]) v * t.view.devicePixelRatio.round(),
    ]);
    await t.pumpWidget(const SizedBox());
    routes.dispose();
  });
}
