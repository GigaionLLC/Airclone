/// Pictures of the logos of the services, to look at: all of them in the sizes
/// they are used in, and in every style. Only made with
/// `--dart-define=shots=true`; they go to `build/explorer_shots/logo_*.png`.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/ui/layout_kit/service_logo.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone/src/native/explorer_places.dart';
import 'package:airclone/src/state/explorer_places.dart';
import 'package:airclone/src/ui/explorer/explorer_side.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vector_graphics/vector_graphics.dart';

import 'support/explorer_shot.dart';
import 'support/linux_rig.dart' show loadLinuxFonts;
import 'support/mac_rig.dart' show loadMacFonts;
import 'support/mac_touch_rig.dart' show FakeDevice;
import 'support/shell_harness.dart';
import 'support/tv_remote.dart';

const _layouts = {
  AppLayout.explorer: Skin.windows,
  AppLayout.mac: Skin.macos,
  AppLayout.linux: Skin.gnome,
  AppLayout.airclone: Skin.airclone,
};

Remote _r(String name, String type, [String? service]) =>
    Remote(name: name, type: type, fs: '$name:', service: service);

final _clouds = [
  _r('work', 'drive'),
  _r('family', 'onedrive'),
  _r('shared', 'dropbox'),
  _r('archive', 's3', 'amazon'),
  _r('website', 's3', 'cloudflare'),
  _r('backups', 'b2'),
  _r('photos', 'google photos'),
  _r('spaces', 's3', 'digitalocean'),
  _r('private', 'protondrive'),
  _r('home-server', 'sftp'),
  _r('secret', 'crypt'),
];

/// The assets come from the disk, which the test's own clock does not wait for.
Future<void> _loaded(WidgetTester t) async {
  final context = t.element(find.byType(Scaffold).first);
  await t.runAsync(() async {
    for (final file in kServiceLogos.values) {
      final asset = 'assets/service_logos/$file';
      if (file.endsWith('.png')) {
        await precacheImage(AssetImage(asset), context);
      } else {
        await vg.loadPicture(AssetBytesLoader(asset), context);
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });
  await t.pumpAndSettle();
}

void main() {
  if (!tvShots) {
    test('pictures', () {}, skip: 'only with --dart-define=shots=true');
    return;
  }

  for (final b in Brightness.values) {
    testWidgets('all ${b.name}', (t) async {
      t.view.physicalSize = const Size(1240, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: b),
          home: RepaintBoundary(
            child: Scaffold(
              body: Wrap(
                children: [
                  for (final id in kServiceLogos.keys)
                    Padding(
                      padding: const EdgeInsets.all(6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final size in [16.0, 24.0, 64.0])
                            Padding(
                              padding: const EdgeInsets.all(3),
                              child: ServiceLogoOf(
                                id,
                                child: SizedBox.square(dimension: size),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await _loaded(t);
      await explorerShot(t, 'logo_all_${b.name}', whole: true);
    });
  }

  for (final b in Brightness.values) {
    testWidgets('from Explorer ${b.name}', (t) async {
      await loadLinuxFonts();
      await loadMacFonts();
      final prefs = <String, Object>{'layout_desktop': 'explorer'};
      SharedPreferences.setMockInitialValues(prefs);
      final loaded = await loadLayoutPreferences();
      ExplorerFolder folder(String name, [String? program]) =>
          (name: name, path: 'C:\\Users\\me\\$name', program: program);
      await pumpShell(
        t,
        skin: Skin.windows,
        brightness: b,
        size: const Size(1100, 900),
        open: null,
        textScale: 1,
        prefs: prefs,
        overrides: [
          layoutPreferencesProvider.overrideWithValue(loaded),
          deviceFormProvider.overrideWith(() => FakeDevice(DeviceForm.desktop)),
          remotesProvider.overrideWith((_) => _clouds),
          explorerPlacesReaderProvider.overrideWithValue(
            () async => (
              [
                folder('Me - Personal', 'OneDrive - Personal'),
                for (final n in ['Desktop', 'Downloads', 'Pictures']) folder(n),
                folder('Trips'),
                folder('iCloud Drive', 'iCloud Drive'),
                folder('Proton Drive', 'Proton Drive'),
              ],
              {
                for (final n in ['Desktop', 'Downloads', 'Pictures'])
                  n.toLowerCase(): 'C:\\Users\\me\\$n',
              },
            ),
          ),
        ],
      );
      await _loaded(t);
      await t.tap(find.text(kExplorerPlaces), buttons: kSecondaryButton);
      await _loaded(t);
      await explorerShot(t, 'logo_from_explorer_${b.name}', whole: true);
    }, variant: shellPlatform);
  }

  for (final MapEntry(key: layout, value: skin) in _layouts.entries) {
    for (final b in Brightness.values) {
      for (final (form, size) in [
        (DeviceForm.desktop, const Size(1100, 700)),
        (DeviceForm.phone, const Size(400, 800)),
      ]) {
        testWidgets('${layout.name} ${form.name} ${b.name}', (t) async {
          await loadLinuxFonts();
          await loadMacFonts();
          final prefs = <String, Object>{
            'show_experimental_layouts': true,
            'mac_enter_hint_seen': true,
            for (final f in DeviceForm.values) 'layout_${f.name}': layout.name,
          };
          SharedPreferences.setMockInitialValues(prefs);
          final loaded = await loadLayoutPreferences();
          for (final open in [null, _clouds[1]]) {
            await pumpShell(
              t,
              skin: skin,
              brightness: b,
              size: size,
              open: open,
              textScale: 1,
              prefs: prefs,
              overrides: [
                layoutPreferencesProvider.overrideWithValue(loaded),
                deviceFormProvider.overrideWith(() => FakeDevice(form)),
                remotesProvider.overrideWith((_) => _clouds),
              ],
            );
            await _loaded(t);
            await explorerShot(
              t,
              'logo_${layout.name}_${form.name}_${b.name}_'
              '${open == null ? 'start' : 'open'}',
              whole: true,
            );
            await t.pumpWidget(const SizedBox());
            await t.pump(const Duration(seconds: 5));
          }
        }, variant: shellPlatform);
      }
    }
  }
}
