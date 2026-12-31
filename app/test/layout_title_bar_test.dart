/// Any layout can put its top row in the title bar of a Windows window. Shown
/// with a made-up one in place of Linux Style, over a made-up runner.
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/title_bar.dart';
import 'package:airclone/src/ui/linux/linux_keys.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/layouts/layout_page.dart';
import 'package:airclone/src/ui/layouts/layout_spec.dart';
import 'package:airclone/src/ui/title_bar_row.dart';
import 'package:airclone/src/ui/window_buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/shell_harness.dart';

const _channel = MethodChannel('airclone/window');
const _color = Color(0xFF123456);

final _spec = LayoutSpec(
  keys: linuxKeys,
  pageColors: (_) =>
      (background: Colors.white, bar: Colors.white, text: Colors.black),
  shell: () => LayoutPage(
    child: Align(
      alignment: Alignment.topCenter,
      child: SizedBox(
        height: 52,
        child: TitleBarRow(
          builder: (context, room) => Row(
            children: [
              const SizedBox(width: 200),
              Expanded(child: room.drag(child: const Text('Photos'))),
              const SizedBox(width: 100),
              SizedBox(width: room.buttons),
            ],
          ),
        ),
      ),
    ),
  ),
  forms: const {DeviceForm.desktop},
  titleBar: TitleBarLook(height: (_) => 52, color: (_) => _color),
);

void main() {
  testWidgets('its height, its color and its own empty part', (t) async {
    final real = layoutSpecs[AppLayout.linux]!;
    layoutSpecs[AppLayout.linux] = _spec;
    addTearDown(() => layoutSpecs[AppLayout.linux] = real);
    final calls = <MethodCall>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return call.method == 'setTitleBar' ? {'enabled': call.arguments} : null;
    });
    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
    }

    await pumpApp(
      t,
      prefs: const {
        'layout_desktop': 'linux',
        'show_experimental_layouts': true,
      },
      overrides: [titleBarSupportedProvider.overrideWithValue(true)],
    );
    await settle();
    final regions =
        calls.lastWhere((c) => c.method == 'setTitleBarRegions').arguments
            as Map;
    expect(regions['drag'], [200, 0, 1280 - 138 - 100, 52]);
    expect(regions['max'], [1280 - 92, 0, 1280 - 46, 52]);
    final home = t.element(find.byType(HomeScreen));
    final app = ProviderScope.containerOf(home);
    expect(app.read(titleBarLookProvider).color(home), _color);

    // Another layout keeps the bar, drawn the way that layout says.
    await app
        .read(savedLayoutsProvider.notifier)
        .set(DeviceForm.desktop, AppLayout.explorer);
    await settle();
    expect(app.read(titleBarLookProvider).color(home), isNot(_color));
    expect(
      [
        for (final c in calls)
          if (c.method == 'setTitleBar') c.arguments,
      ],
      [true],
    );
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
    messenger.setMockMethodCallHandler(_channel, null);
  }, variant: shellPlatform);
}
