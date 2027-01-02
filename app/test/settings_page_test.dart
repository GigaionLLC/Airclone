/// Settings on a page of its own paints from the look in use now, including a
/// theme or layout chosen while it is open, and matches a page opened fresh.
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/look_preview.dart';
import 'package:airclone/src/state/settings_controller.dart';
import 'package:airclone/src/ui/explorer/explorer_style.dart';
import 'package:airclone/src/ui/layout_kit/settings_page.dart';
import 'package:airclone/src/ui/layouts/layout_spec.dart';
import 'package:airclone/src/ui/linux/linux_style.dart';
import 'package:airclone/src/ui/mac/mac_style.dart';
import 'package:airclone/src/ui/settings_screen.dart' show SettingsContent;
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/mac_touch_rig.dart' show FakeDevice;

typedef _Paint = ({
  Color background,
  Color bar,
  Color text,
  Brightness iconBrightness,
  Brightness statusBarBrightness,
});

ThemeData _themeFor(
  AppLayout layout,
  Skin skin,
  DeviceForm form,
  Brightness brightness,
) {
  var t = AppTheme.build(skin, brightness);
  t = layoutSpec(layout).theme?.call(t, form) ?? t;
  return t;
}

Widget _scoped(AppLayout layout, Widget child) => switch (layout) {
  AppLayout.mac => MacScope(input: MacInput.touch, compact: true, child: child),
  AppLayout.linux => LinuxScope(
    input: LinuxInput.touch,
    narrow: true,
    sheets: true,
    child: child,
  ),
  AppLayout.explorer => child,
};

class _Rig extends ConsumerWidget {
  const _Rig();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tryOn = ref.watch(lookPreviewProvider);
    final mode = ref.watch(
      settingsControllerProvider.select((s) => s.themeMode),
    );
    final Skin skin = tryOn?.skin ?? ref.watch(shownSkinProvider);
    final form = ref.watch(deviceFormProvider);
    final layout = arrangementOf(ref.watch(shownLayoutProvider), form);
    ThemeData themeOf(Brightness brightness) =>
        _themeFor(layout, skin, form, brightness);
    return MaterialApp(
      theme: themeOf(Brightness.light),
      darkTheme: themeOf(Brightness.dark),
      themeMode: mode,
      home: const _Host(),
    );
  }
}

class _Host extends ConsumerWidget {
  const _Host();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = arrangementOf(
      ref.watch(shownLayoutProvider),
      ref.watch(deviceFormProvider),
    );
    return Scaffold(
      body: _scoped(
        layout,
        Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => showSettingsPage(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
  }
}

Future<ProviderContainer> _pumpRig(
  WidgetTester t, {
  required AppLayout layout,
  required ThemeMode mode,
}) async {
  SharedPreferences.setMockInitialValues({
    'layout_phone': layout.name,
    'themeMode': mode.name,
  });
  final prefs = await SharedPreferences.getInstance();
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        layoutPreferencesProvider.overrideWithValue(prefs),
        deviceFormProvider.overrideWith(() => FakeDevice(DeviceForm.phone)),
      ],
      child: const _Rig(),
    ),
  );
  final c = ProviderScope.containerOf(t.element(find.byType(MaterialApp)));
  await c.read(settingsControllerProvider.notifier).setThemeMode(mode);
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  return c;
}

Future<void> _openSettings(WidgetTester t) async {
  await t.tap(find.text('open'));
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
}

Future<_Paint> _readPage(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  expect(find.byType(SettingsContent), findsOneWidget);
  final scaffold = t.widget<Scaffold>(find.byType(Scaffold).last);
  final appBar = t.widget<AppBar>(find.byType(AppBar).last);
  final region = t.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
    find
        .descendant(
          of: find.byType(AppBar).last,
          matching: find.byWidgetPredicate(
            (w) => w is AnnotatedRegion<SystemUiOverlayStyle>,
          ),
        )
        .first,
  );
  final overlay = region.value;
  return (
    background: scaffold.backgroundColor!,
    bar: appBar.backgroundColor!,
    text: appBar.foregroundColor!,
    iconBrightness: overlay.statusBarIconBrightness!,
    statusBarBrightness: overlay.statusBarBrightness!,
  );
}

Future<_Paint> _fresh(
  WidgetTester t, {
  required AppLayout layout,
  required Brightness brightness,
}) async {
  await _pumpRig(
    t,
    layout: layout,
    mode: brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
  );
  await _openSettings(t);
  final painted = await _readPage(t);
  await t.pumpWidget(const SizedBox());
  await t.pump();
  return painted;
}

Future<_Paint> _paletteOf(
  WidgetTester t,
  AppLayout layout,
  Brightness brightness,
) async {
  late Color background;
  late Color bar;
  late Color text;
  await t.pumpWidget(
    MaterialApp(
      theme: _themeFor(
        layout,
        layout.defaultSkin,
        DeviceForm.phone,
        brightness,
      ),
      home: _scoped(
        layout,
        Builder(
          builder: (context) {
            switch (layout) {
              case AppLayout.mac:
                final s = MacStyle.of(context);
                background = s.content;
                bar = s.toolbar;
                text = s.name;
              case AppLayout.linux:
                final s = LinuxStyle.of(context);
                background = s.color.content;
                bar = s.color.content;
                text = s.color.text;
              case AppLayout.explorer:
                final s = ExplorerStyle.of(context);
                background = s.content;
                bar = s.chrome;
                text = s.c.text;
            }
            return const SizedBox();
          },
        ),
      ),
    ),
  );
  await t.pumpWidget(const SizedBox());
  final darkBar = ThemeData.estimateBrightnessForColor(bar) == Brightness.dark;
  return (
    background: background,
    bar: bar,
    text: text,
    iconBrightness: darkBar ? Brightness.light : Brightness.dark,
    statusBarBrightness: darkBar ? Brightness.dark : Brightness.light,
  );
}

void _expectPaint(_Paint got, _Paint want, String where) {
  expect(got.background, want.background, reason: '$where background');
  expect(got.bar, want.bar, reason: '$where bar');
  expect(got.text, want.text, reason: '$where text');
  expect(
    got.iconBrightness,
    want.iconBrightness,
    reason: '$where status bar icons',
  );
  expect(
    got.statusBarBrightness,
    want.statusBarBrightness,
    reason: '$where status bar',
  );
}

void main() {
  testWidgets('the page follows theme and layout without being reopened', (
    t,
  ) async {
    final fresh = <(AppLayout, Brightness), _Paint>{};
    for (final layout in AppLayout.values) {
      for (final brightness in Brightness.values) {
        final palette = await _paletteOf(t, layout, brightness);
        final opened = await _fresh(t, layout: layout, brightness: brightness);
        final where = '${layout.name} fresh ${brightness.name}';
        _expectPaint(opened, palette, where);
        fresh[(layout, brightness)] = opened;
      }
    }

    final c = await _pumpRig(
      t,
      layout: AppLayout.explorer,
      mode: ThemeMode.light,
    );
    await _openSettings(t);
    _expectPaint(
      await _readPage(t),
      fresh[(AppLayout.explorer, Brightness.light)]!,
      'opened light explorer',
    );

    for (final layout in AppLayout.values) {
      await c.read(lookPreviewProvider.notifier).use((
        layout: layout,
        skin: layout.defaultSkin,
      ));
      _expectPaint(
        await _readPage(t),
        fresh[(layout, Brightness.light)]!,
        'live light ${layout.name}',
      );
      await c
          .read(settingsControllerProvider.notifier)
          .setThemeMode(ThemeMode.dark);
      _expectPaint(
        await _readPage(t),
        fresh[(layout, Brightness.dark)]!,
        'live dark ${layout.name}',
      );
      await c
          .read(settingsControllerProvider.notifier)
          .setThemeMode(ThemeMode.light);
      _expectPaint(
        await _readPage(t),
        fresh[(layout, Brightness.light)]!,
        'live light again ${layout.name}',
      );
    }
  });

  testWidgets('the page follows the system theme while it is open', (t) async {
    t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    final light = await _fresh(
      t,
      layout: AppLayout.mac,
      brightness: Brightness.light,
    );
    final dark = await _fresh(
      t,
      layout: AppLayout.mac,
      brightness: Brightness.dark,
    );
    await _pumpRig(t, layout: AppLayout.mac, mode: ThemeMode.system);
    await _openSettings(t);
    _expectPaint(await _readPage(t), light, 'system light');
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    _expectPaint(await _readPage(t), dark, 'system dark');
    t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    _expectPaint(await _readPage(t), light, 'system light again');
  });
}
