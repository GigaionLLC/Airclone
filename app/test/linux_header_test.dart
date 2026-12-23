/// The header of the Linux Style layout: that it fits, where its parts are, and
/// what its buttons do.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/title_bar.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/linux/linux_header.dart';
import 'package:airclone/src/ui/linux/linux_path_field.dart';
import 'package:airclone/src/ui/linux/linux_search_field.dart';
import 'package:airclone/src/ui/linux/linux_style.dart';
import 'package:airclone/src/ui/linux/linux_tabs.dart';
import 'package:airclone/src/ui/linux/linux_view_button.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone/src/ui/window_buttons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

final _header = find.byType(LinuxHeader);
Finder _button(String tip) =>
    find.descendant(of: _header, matching: find.byTooltip(tip));

List<String> _menu(WidgetTester t) => [
  for (final r
      in t
          .widget<KitMenuPanel>(find.byType(KitMenuPanel))
          .level
          .rows
          .whereType<KitMenuItem>())
    r.label,
];

class _Engine extends EngineController {
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: ShellClient());
}

/// The title bar of Windows is ours to draw.
class _Bar extends TitleBar {
  @override
  TitleBarState build() => const TitleBarState(enabled: true);

  @override
  void hold(Object holder) {}

  @override
  void release(Object holder) {}
}

void main() {
  testWidgets('every part is where it was measured', (t) async {
    final shell = await pumpLinux(t);
    await shell.pane(0).navigateTo('Photos');
    await t.pumpAndSettle();
    final header = t.getRect(_header);
    final path = t.getRect(find.byType(LinuxPathField));
    expect(header.height, 46);
    expect(
      t.getCenter(_button('Back (Alt+Left)')) - header.topLeft,
      const Offset(23, 23),
    );
    expect(
      t.getCenter(_button('There is nothing to go forward to')).dx -
          header.left,
      63,
    );
    expect((path.left - header.left, path.top, path.height), (86, 6, 34));
    final view = t.getRect(find.byType(LinuxViewButton));
    expect(view.width, 58);
    expect(view.right, header.right - 6);
  }, variant: shellPlatform);

  for (final scale in [1.0, 2.0]) {
    testWidgets('it fits from 683 to 1600 wide, text $scale', (t) async {
      final long = List.filled(12, 'A folder with quite a long name').join('/');
      final name = 'one name without any end ' * 12;
      final shell = await pumpLinux(t, textScale: scale);
      // The first frame is in the layout the app starts with, which is not what
      // is measured here.
      t.takeException();
      // The strip over the results is of the files, not of the header.
      final report = FlutterError.onError!;
      FlutterError.onError = (d) {
        if (!d.toString().contains('pane_search_box.dart')) report(d);
      };
      addTearDown(() => FlutterError.onError = report);
      for (final path in ['', long, name.trim()]) {
        await shell.pane(0).navigateTo(path);
        for (final width in [683.0, 760.0, 960.0, 1280.0, 1600.0]) {
          await shell.resize(Size(width, 600));
          for (final open in [null, _K.keyL, _K.keyF]) {
            if (open != null) await shell.press(open, ctrl: true);
            expect(t.takeException(), isNull, reason: '$width $open');
            final field = find.byType(
              open == _K.keyF ? LinuxSearchField : LinuxPathField,
            );
            final r = t.getRect(field);
            expect(r.width, greaterThan(120), reason: '$width');
            expect(r.height, lessThanOrEqualTo(t.getSize(_header).height));
            await shell.press(_K.escape);
          }
        }
      }
      FlutterError.onError = report;
    }, variant: shellPlatform);
  }

  testWidgets(
    'the view button shows the other view, and is grey without files',
    (t) async {
      final shell = await pumpLinux(t);
      expect(shell.state(0).viewMode, ViewMode.list);
      await t.tap(_button('Show as icons (Ctrl+2)'));
      await t.pumpAndSettle();
      expect(shell.state(0).viewMode, ViewMode.grid);
      await t.tap(_button('Show as a list (Ctrl+1)'));
      await t.pumpAndSettle();
      expect(shell.state(0).viewMode, ViewMode.list);
      await t.tap(_button('View menu'));
      await t.pumpAndSettle();
      expect(_menu(t), containsAll(['A-Z', 'Last modified']));
      await shell.press(_K.escape);
      shell.pane(0).goHome();
      await t.pumpAndSettle();
      await t.tap(_button('View menu'));
      await t.pumpAndSettle();
      expect(find.byType(KitMenuPanel), findsNothing);
      expect(_button('Open a folder to change its view'), findsOneWidget);
      expect(_button('Open a folder to search it'), findsOneWidget);
    },
    variant: shellPlatform,
  );

  testWidgets('Back lists where one was, and the middle button opens a tab', (
    t,
  ) async {
    final shell = await pumpLinux(t);
    await shell.pane(0).navigateTo('Photos');
    await shell.pane(0).goTo(kBox, 'Photos');
    await t.pumpAndSettle();
    await t.tap(_button('Back (Alt+Left)'), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    expect(_menu(t).take(2), ['Photos', 'work']);
    await t.tap(find.text('work').last);
    await t.pumpAndSettle();
    expect((shell.state(0).remote, shell.state(0).path), (kDrive, ''));
    await t.tap(_button('Forward (Alt+Right)'), buttons: kMiddleMouseButton);
    await t.pumpAndSettle();
    final tabs = shell.container.read(windowTabsProvider);
    expect((tabs.tabs.length, tabs.current), (2, 0));
    expect(tabs.tabs[1].location, 'work:Photos');
  }, variant: shellPlatform);

  testWidgets('a window behind another: the strip is pale', (t) async {
    final shell = await pumpLinux(t);
    double opacity() => t
        .widget<Opacity>(
          find.descendant(of: _header, matching: find.byType(Opacity)).first,
        )
        .opacity;
    expect(opacity(), 1);
    // What was typed survives a look at another window.
    await shell.press(_K.keyL, ctrl: true);
    final text = find.descendant(
      of: find.byType(LinuxPathField),
      matching: find.byType(TextField),
    );
    await t.enterText(text, 'work:Ph');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pumpAndSettle();
    expect(opacity(), LinuxSizes.stripOff);
    expect(t.widget<TextField>(text).controller!.text, 'work:Ph');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(opacity(), 1);
    expect(t.widget<TextField>(text).focusNode!.hasFocus, isTrue);
  }, variant: shellPlatform);

  testWidgets('from right to left, with the buttons of a Windows window', (
    t,
  ) async {
    final c = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(_Engine.new),
        remotesProvider.overrideWith((_) => const [kDrive]),
        titleBarProvider.overrideWith(_Bar.new),
      ],
    );
    addTearDown(c.dispose);
    final tabs = c.read(windowTabsProvider.notifier)..enter();
    await c.read(browserAProvider.notifier).goTo(kDrive, 'one/two');
    tabs
      ..openNew(remote: kDrive, path: 'b', background: true)
      ..openNew(remote: kDrive, path: 'c', background: true);
    // The files of the narrowest wide window: 683 less a side bar of 180.
    t.view
      ..physicalSize = const Size(503, 200)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.build(Skin.gnome, Brightness.light),
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: Material(
              child: Column(children: [LinuxHeader(), LinuxTabs()]),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    // Everything starts on the right, and the window's buttons are on the left.
    final path = t.getRect(find.byType(LinuxPathField));
    expect(path.right, 503 - 86);
    expect(path.width, greaterThan(100));
    expect(
      t.getRect(find.byType(LinuxViewButton)).left,
      WindowButtons.width + 24 + 6,
    );
    expect(
      t.getCenter(find.descendant(of: _header, matching: find.text('two'))).dx,
      lessThan(
        t
            .getCenter(find.descendant(of: _header, matching: find.text('one')))
            .dx,
      ),
    );
    List<String> labels() => [
      for (final x in c.read(windowTabsProvider).tabs) x.label,
    ];
    double x(String tab) => t
        .getCenter(
          find.descendant(of: find.byType(LinuxTabs), matching: find.text(tab)),
        )
        .dx;
    expect(x('two') > x('b') && x('b') > x('c'), isTrue);
    // Dragged to the left is on.
    final drag = await t.startGesture(
      Offset(x('two'), 66),
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 6; i++) {
      await drag.moveBy(const Offset(-20, 0));
      await t.pump();
    }
    await drag.up();
    await t.pumpAndSettle();
    expect(labels(), ['b', 'two', 'c']);
  }, variant: shellPlatform);

  testWidgets('pictures', (t) async {
    await loadLinuxFonts();
    for (final b in Brightness.values) {
      final shell = await pumpLinux(t, brightness: b, textScale: 1);
      await shell.pane(0).navigateTo('Photos');
      shell.container.read(windowTabsProvider.notifier)
        ..openNew(remote: kBox, background: true)
        ..openNew(remote: kDrive, path: 'Photos', background: true);
      await t.pumpAndSettle();
      await linuxShot(t, 'a_tabs_${b.name}');
      await shell.press(_K.keyF, ctrl: true);
      await t.enterText(
        find.descendant(
          of: find.byType(LinuxSearchField),
          matching: find.byType(TextField),
        ),
        'one',
      );
      await t.pumpAndSettle();
      await linuxShot(t, 'a_search_${b.name}');
      await shell.press(_K.escape);
      await shell.press(_K.keyL, ctrl: true);
      await t.enterText(
        find.descendant(
          of: find.byType(LinuxPathField),
          matching: find.byType(TextField),
        ),
        'work:P',
      );
      await t.pumpAndSettle();
      await linuxShot(t, 'a_typing_${b.name}');
      await shell.press(_K.escape);
      await shell.resize(const Size(700, 500));
      await linuxShot(t, 'a_700_${b.name}');
      await t.pumpWidget(const SizedBox());
    }
  }, variant: shellPlatform);
}
