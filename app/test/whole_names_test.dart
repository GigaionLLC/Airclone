/// Every layout shows the names of remotes whole, whatever the size of the
/// window, the side bar and the text. A new layout is asked as soon as it is in
/// `layoutSpecs`.
library;

import 'dart:convert';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/bookmarks_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/ui/commands/side_panes.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane.dart';
import 'package:airclone/src/ui/layouts/layout_spec.dart';
import 'package:airclone/src/ui/layouts/plain_shell.dart';
import 'package:airclone/src/ui/mobile_home.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';
import 'support/whole_names.dart';

/// Pinned: the top of a remote, and a folder.
const _pin = 'Quarterly reports, invoices and receipts of 2026';
const _disk = 'Backup of the office computers, second copy (X:)';

/// How wide the windows are that each kind of device is asked with. They are high
/// enough for a list to build all of its rows.
const _widths = {
  DeviceForm.desktop: [1280.0, 760.0, 420.0],
  DeviceForm.web: [1280.0],
  DeviceForm.tablet: [1180.0, 820.0],
  DeviceForm.phone: [360.0],
  DeviceForm.tv: [960.0],
};

class _Device extends DeviceFormController {
  _Device(this.form);
  final DeviceForm form;
  @override
  DeviceForm build() => form;
}

void main() {
  setUpAll(loadNameFonts);

  for (final MapEntry(key: layout, value: spec) in layoutSpecs.entries) {
    // Airclone's own arrangement is the one for every device.
    final forms = spec.shell == null ? {...DeviceForm.values} : spec.forms;
    for (final form in forms) {
      for (final width in _widths[form]!) {
        for (final text in const [1.0, 2.0]) {
          testWidgets('${layout.name} on ${form.name}, '
              '${width.round()} wide, ${(text * 100).round()}% text', (
            t,
          ) async {
            final prefs = <String, Object>{
              'layout_${form.name}': layout.name,
              'show_experimental_layouts': true,
              'mac_enter_hint_seen': true,
              'bookmarks': jsonEncode([
                Bookmark(
                  name: kLongNames.first,
                  type: 's3',
                  fs: '${kLongNames.first}:',
                  path: 'Office/$_pin',
                ).toJson(),
              ]),
            };
            SharedPreferences.setMockInitialValues(prefs);
            final loaded = await loadLayoutPreferences();
            final shell = await pumpShell(
              t,
              skin: layout.defaultSkin,
              size: Size(width, 3000),
              open: null,
              textScale: text,
              prefs: prefs,
              overrides: [
                layoutPreferencesProvider.overrideWithValue(loaded),
                deviceFormProvider.overrideWith(() => _Device(form)),
                remotesProvider.overrideWith((_) => kLongRemotes),
                drivesProvider.overrideWithValue(const [
                  LocalLocation(
                    remote: Remote(
                      name: _disk,
                      type: 'local',
                      fs: 'X:/',
                      isLocal: true,
                    ),
                    kind: LocalKind.drive,
                  ),
                ]),
              ],
            );
            // As narrow as it goes: each layout stops at its own least width.
            shell
              ..set(sidebarWidthProvider, 170.0)
              ..set(explorerNavWidthProvider, 0.0);
            await t.pumpAndSettle();
            expect(t.takeException(), isNull);
            expectWholeNames(t, where: 'start page');

            // In a small window it comes over the files.
            final panes = shell.container.read(sidePanesProvider.notifier);
            if (!panes.isShown(SidePane.navigation)) {
              panes.show(SidePane.navigation, true);
              await t.pumpAndSettle();
              expect(t.takeException(), isNull);
            }
            expectWholeNames(
              t,
              names: [
                ...kLongNames,
                // Its own arrangement names them in another way.
                if (find.byType(MobileHomeScreen).evaluate().isEmpty) _disk,
                if (find.byType(PlainShell).evaluate().isEmpty &&
                    spec.shell != null)
                  _pin,
              ],
              where: 'side bar',
            );
          }, variant: shellPlatform);
        }
      }
    }
  }
}
