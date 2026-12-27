/// Which shell the app shows for a saved layout, and what it wears.
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/ui/app.dart';
import 'package:airclone/src/ui/explorer/explorer_shell.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/inspector_panel.dart';
import 'package:airclone/src/ui/jobs_dock.dart';
import 'package:airclone/src/ui/mobile_home.dart';
import 'package:airclone/src/ui/shell/classic_shell.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';
import 'support/side_open.dart';

const _explorerSaved = {'layout_desktop': 'explorer'};
const _explorerOn = {..._explorerSaved, 'show_experimental_layouts': true};

/// As if Windows Style were not finished on this device.
final _unfinished = layoutStatusProvider.overrideWithValue(
  (layout, _) => layout == AppLayout.airclone
      ? LayoutStatus.confirmed
      : LayoutStatus.experimental,
);

enum _Shown { phone, airclone, explorer }

_Shown _shown() {
  if (find.byType(MobileHomeScreen).evaluate().isNotEmpty) {
    expect(find.byType(ClassicShell), findsNothing);
    return _Shown.phone;
  }
  if (find.byType(ExplorerShell).evaluate().isNotEmpty) {
    expect(find.byType(ClassicShell), findsNothing);
    return _Shown.explorer;
  }
  expect(find.byType(ClassicShell), findsOneWidget);
  return _Shown.airclone;
}

SkinChrome _chrome(WidgetTester tester) =>
    AircloneTheme.chromeOf(tester.element(find.byType(HomeScreen)));

Future<Map<String, Object?>> _stored() async {
  final p = await SharedPreferences.getInstance();
  return storedIn(p);
}

void main() {
  group('the shell on a desktop', () {
    for (final (what, prefs, finished, expected) in [
      ('nothing saved', <String, Object>{}, true, _Shown.airclone),
      ('explorer saved', _explorerSaved, true, _Shown.explorer),
      (
        'nothing saved, experimental shown',
        {'show_experimental_layouts': true},
        false,
        _Shown.airclone,
      ),
      (
        'explorer saved, experimental hidden',
        _explorerSaved,
        false,
        _Shown.airclone,
      ),
      (
        'explorer saved, experimental shown',
        _explorerOn,
        false,
        _Shown.explorer,
      ),
    ]) {
      testWidgets('$what: ${expected.name}, and nothing is written', (
        tester,
      ) async {
        await pumpShell(
          tester,
          open: null,
          prefs: prefs,
          overrides: [if (!finished) _unfinished],
        );
        expect(_shown(), expected);
        expect(await _stored(), prefs);
        expect(tester.takeException(), isNull);
      }, variant: shellPlatform);
    }

    testWidgets('Explorer stays in a window of any size', (tester) async {
      final shell = await pumpShell(tester, open: null, prefs: _explorerOn);
      for (final size in const [
        Size(1280, 460),
        Size(700, 800),
        Size(320, 568),
        Size(420, 400),
        Size(1280, 800),
      ]) {
        await shell.resize(size);
        expect(_shown(), _Shown.explorer, reason: '$size');
      }
      expect(await _stored(), _explorerOn);
      expect(tester.takeException(), isNull);
    }, variant: shellPlatform);

    testWidgets('the phone shell is for the Airclone layout only', (
      tester,
    ) async {
      final shell = await pumpShell(
        tester,
        open: null,
        size: const Size(400, 800),
        prefs: const {'show_experimental_layouts': true},
      );
      expect(_shown(), _Shown.phone);
      await shell.container
          .read(savedLayoutsProvider.notifier)
          .set(DeviceForm.desktop, AppLayout.explorer);
      await tester.pumpAndSettle();
      expect(_shown(), _Shown.explorer);
      expect(tester.takeException(), isNull);
    }, variant: shellPlatform);

    testWidgets('a pick applies at once', (tester) async {
      final shell = await pumpShell(
        tester,
        open: null,
        size: const Size(710, 800),
        prefs: const {'show_experimental_layouts': true},
      );
      shell.set(sidebarVisibleProvider, false);
      final layouts = shell.container.read(savedLayoutsProvider.notifier);
      await layouts.set(DeviceForm.desktop, AppLayout.explorer);
      await tester.pumpAndSettle();
      expect(_shown(), _Shown.explorer);
      await layouts.set(DeviceForm.desktop, AppLayout.airclone);
      await tester.pumpAndSettle();
      expect(_shown(), _Shown.airclone);
    }, variant: shellPlatform);

    testWidgets('each layout keeps its own arrangement', (tester) async {
      final shell = await pumpShell(
        tester,
        prefs: _explorerSaved,
        overrides: [_unfinished],
      );
      await tester.tap(find.byTooltip('Hide transfers'));
      await tester.tap(find.byTooltip('Hide sidebar'));
      await tester.pumpAndSettle();
      final before = shell.state(0);
      await shell.container
          .read(showExperimentalLayoutsProvider.notifier)
          .set(true);
      await tester.pumpAndSettle();
      expect(_shown(), _Shown.explorer);
      expect(shell.state(0).entries, same(before.entries));
      expect((await _stored())['show_experimental_layouts'], true);
      shell.set(jobsDockExpandedProvider, true);
      shell.set(inspectorVisibleProvider, true);
      await tester.pumpAndSettle();
      expect(find.byType(JobsDock), findsOneWidget);
      expect((await _stored())['explorer_details'], true);
      await shell.container
          .read(showExperimentalLayoutsProvider.notifier)
          .set(false);
      await tester.pumpAndSettle();
      expect(_shown(), _Shown.airclone);
      expect(shell.state(0).entries, same(before.entries));
      expect(find.byTooltip('Show transfers'), findsOneWidget);
      expect(find.byTooltip('Show sidebar'), findsOneWidget);
      expect(find.byType(InspectorPanel), findsNothing);
    }, variant: shellPlatform);
  });

  group('the app', () {
    for (final (what, prefs, shell, skin) in [
      (
        'explorer in use',
        {..._explorerOn, 'skin': 'gnome'},
        _Shown.explorer,
        Skin.windows,
      ),
      (
        'explorer saved, experimental hidden',
        {..._explorerSaved, 'skin': 'gnome'},
        _Shown.airclone,
        Skin.gnome,
      ),
      (
        'nothing saved',
        <String, Object>{'skin': 'gnome'},
        _Shown.airclone,
        Skin.gnome,
      ),
    ]) {
      testWidgets('$what: right shell in the first frame, right skin', (
        tester,
      ) async {
        await pumpApp(tester, prefs: prefs, overrides: [_unfinished]);
        expect(_shown(), shell);
        // Airclone's own skin loads just after the first frame, as ever.
        if (shell == _Shown.explorer) {
          expect(_chrome(tester), same(SkinChrome.of(skin)));
        }
        // The change of theme is animated.
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(_shown(), shell);
        expect(_chrome(tester), same(SkinChrome.of(skin)));
        expect(await _stored(), prefs);
        expect(tester.takeException(), isNull);
      }, variant: shellPlatform);
    }

    testWidgets('a small window keeps the skin of the layout', (tester) async {
      await pumpApp(tester, prefs: {..._explorerOn, 'skin': 'gnome'});
      tester.view.physicalSize = const Size(1280, 460);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(_shown(), _Shown.explorer);
      expect(_chrome(tester), same(SkinChrome.of(Skin.windows)));
      expect(find.byType(AircloneApp), findsOneWidget);
    }, variant: shellPlatform);
  });
}
