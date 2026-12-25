/// Pictures of the folders for clouds, to look at. Only made with
/// `--dart-define=shots=true`; they go to `build/explorer_shots/folders_*.png`.
library;

import 'package:airclone/src/native/explorer_places.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/explorer_places.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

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

Remote _r(String name, String type, [String folder = '']) =>
    Remote(name: name, type: type, fs: '$name:', folder: folder);

final _clouds = [
  _r('photos', 'onedrive', 'Home'),
  _r('home-server', 'sftp', 'Home'),
  _r('invoices', 'dropbox', 'Work'),
  _r('website', 'sftp', 'Work/Clients'),
  _r('press-kit', 'drive', 'Work/Clients'),
  _r('backups', 'b2'),
  _r('shared', 'pcloud'),
];

void main() {
  if (!tvShots) {
    test('pictures', () {}, skip: 'only with --dart-define=shots=true');
    return;
  }
  for (final MapEntry(key: layout, value: skin) in _layouts.entries) {
    for (final (form, size, b) in [
      (DeviceForm.desktop, const Size(1000, 760), Brightness.light),
      (DeviceForm.desktop, const Size(1000, 760), Brightness.dark),
      (DeviceForm.phone, const Size(400, 860), Brightness.light),
    ]) {
      testWidgets('${layout.name} ${form.name} ${b.name}', (t) async {
        await loadLinuxFonts();
        await loadMacFonts();
        final prefs = <String, Object>{
          'show_experimental_layouts': true,
          'mac_enter_hint_seen': true,
          'cloud_folders_v1': '{"made":["Old projects"],"folded":["Home"]}',
          for (final f in DeviceForm.values) 'layout_${f.name}': layout.name,
        };
        SharedPreferences.setMockInitialValues(prefs);
        final loaded = await loadLayoutPreferences();
        await pumpShell(
          t,
          skin: skin,
          brightness: b,
          size: size,
          open: form == DeviceForm.phone ? null : _clouds[4],
          textScale: 1,
          prefs: prefs,
          overrides: [
            layoutPreferencesProvider.overrideWithValue(loaded),
            deviceFormProvider.overrideWith(() => FakeDevice(form)),
            remotesProvider.overrideWith((_) => _clouds),
            if (form == DeviceForm.desktop)
              explorerPlacesReaderProvider.overrideWithValue(
                () async => (
                  <ExplorerFolder>[
                    (name: 'Trips', path: '/home/me/Trips', program: null),
                    (
                      name: 'Google Drive',
                      path: '/home/me/G',
                      program: 'Google Drive',
                    ),
                  ],
                  const <String, String>{},
                ),
              ),
          ],
        );
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 500)),
        );
        await t.pumpAndSettle();
        await explorerShot(
          t,
          'folders_${layout.name}_${form.name}_${b.name}',
          whole: true,
        );
      }, variant: shellPlatform);
    }
  }
}
