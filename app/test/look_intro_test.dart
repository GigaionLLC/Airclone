/// Who is asked to choose a look, when, and what is suggested.
library;

import 'dart:io';

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/look_intro.dart';
import 'package:airclone/src/state/skin.dart';
import 'package:airclone/src/ui/look_intro_preview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Explorer as it will be once it is confirmed on the desktop.
LayoutStatus confirmedOnDesktop(AppLayout layout, DeviceForm form) =>
    layout == AppLayout.explorer && form == DeviceForm.desktop
    ? LayoutStatus.confirmed
    : layout.statusOn(form);

/// One row, as a future layout for macOS would add it. Explorer's place in the
/// list of layouts stands in for the layout itself.
const futureRow = LookRow(
  layout: AppLayout.explorer,
  sentence: 'Arranged like the Finder.',
  drawing: drawExplorerLayout,
  suggestedOn: {LookSystem.macos},
  news: [
    LookNews(2, systems: {LookSystem.macos}, forms: {DeviceForm.desktop}),
  ],
);

Future<SharedPreferences> _prefs(Map<String, Object> values) {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('what is suggested', () {
    test(
      'today: the Airclone layout everywhere, in the skin of the system',
      () {
        for (final form in DeviceForm.values) {
          for (final system in LookSystem.values) {
            final s = suggestLook(system, form);
            expect(s.layout, AppLayout.airclone);
            expect(
              s.skin,
              form == DeviceForm.desktop ? system.skin : Skin.airclone,
            );
          }
        }
      },
    );

    test('Explorer on a Windows desktop, once it is confirmed there', () {
      for (final form in DeviceForm.values) {
        for (final system in LookSystem.values) {
          expect(
            suggestLook(system, form, statusOn: confirmedOnDesktop).layout,
            system == LookSystem.windows && form == DeviceForm.desktop
                ? AppLayout.explorer
                : AppLayout.airclone,
          );
        }
      }
      expect(
        suggestLook(
          LookSystem.windows,
          DeviceForm.desktop,
          statusOn: confirmedOnDesktop,
        ).skin,
        Skin.windows,
      );
    });

    test('the skin per system is the one a new install wears anyway', () {
      final host = switch (Platform.operatingSystem) {
        'windows' => LookSystem.windows,
        'macos' => LookSystem.macos,
        'linux' => LookSystem.linux,
        _ => LookSystem.other,
      };
      expect(host.skin, Skin.forHost());
    });
  });

  group('what the page opens on for someone who already had Airclone', () {
    AppLayout? opensOn(
      LookSystem system,
      DeviceForm form, {
      String? picked,
      LookStatus statusOn = confirmedOnDesktop,
      List<LookRow> rows = kLookRows,
    }) => preselectedForExisting(
      system,
      form,
      picked: picked,
      rows: rows,
      statusOn: statusOn,
    );

    test('Explorer on a Windows computer, what they have elsewhere', () {
      for (final form in DeviceForm.values) {
        for (final system in LookSystem.values) {
          expect(
            opensOn(system, form),
            system == LookSystem.windows && form == DeviceForm.desktop
                ? AppLayout.explorer
                : isNull,
            reason: '$system $form',
          );
        }
      }
    });

    test('never instead of a layout they picked, known or not', () {
      for (final picked in ['airclone', 'explorer', 'later', '']) {
        expect(
          opensOn(LookSystem.windows, DeviceForm.desktop, picked: picked),
          isNull,
        );
      }
    });

    test('not before the layout is confirmed there', () {
      for (final status in [
        LayoutStatus.experimental,
        LayoutStatus.unsupported,
      ]) {
        expect(
          opensOn(
            LookSystem.windows,
            DeviceForm.desktop,
            statusOn: (l, f) =>
                l == AppLayout.explorer ? status : l.statusOn(f),
          ),
          isNull,
        );
      }
    });

    test('a future layout decides that for itself', () {
      expect(
        opensOn(
          LookSystem.macos,
          DeviceForm.desktop,
          rows: [kLookRows.first, futureRow],
        ),
        isNull,
      );
    });
  });

  group('the table', () {
    test('has every layout once', () {
      expect(kLookRows.map((r) => r.layout).toSet(), AppLayout.values.toSet());
      expect(kLookRows, hasLength(AppLayout.values.length));
    });

    test('everybody is asked once, on every device', () {
      for (final form in DeviceForm.values) {
        for (final system in LookSystem.values) {
          expect(lookHasNews(0, system, form), isTrue);
          expect(lookHasNews(1, system, form), isFalse);
        }
      }
    });
  });

  group('a future layout is one row', () {
    final rows = [kLookRows.first, futureRow];

    test('suggested on its own system only', () {
      AppLayout on(LookSystem system) => suggestLook(
        system,
        DeviceForm.desktop,
        rows: rows,
        statusOn: confirmedOnDesktop,
      ).layout;
      expect(on(LookSystem.macos), futureRow.layout);
      expect(on(LookSystem.windows), AppLayout.airclone);
      expect(on(LookSystem.linux), AppLayout.airclone);
    });

    test('asks again, but only whom it is for and where it is confirmed', () {
      bool again(LookSystem system, DeviceForm form, LookStatus status) =>
          lookHasNews(1, system, form, rows: rows, statusOn: status);
      const desktop = DeviceForm.desktop;
      expect(again(LookSystem.macos, desktop, confirmedOnDesktop), isTrue);
      expect(again(LookSystem.windows, desktop, confirmedOnDesktop), isFalse);
      expect(
        again(LookSystem.macos, DeviceForm.tablet, confirmedOnDesktop),
        isFalse,
      );
      expect(
        again(LookSystem.macos, desktop, (l, f) => l.statusOn(f)),
        isFalse,
      );
      expect(
        lookHasNews(
          2,
          LookSystem.macos,
          desktop,
          rows: rows,
          statusOn: confirmedOnDesktop,
        ),
        isFalse,
      );
    });

    test('an answer does not cover what was not on the page', () async {
      // The row is there already, its layout is not confirmed yet.
      final prefs = await _prefs({'skin': 'macos'});
      ProviderContainer app(LookStatus status) {
        final c = ProviderContainer(
          overrides: [
            layoutPreferencesProvider.overrideWithValue(prefs),
            lookStartProvider.overrideWithValue(
              readLookStart(prefs, remoteExists: () => false),
            ),
            lookSystemProvider.overrideWithValue(LookSystem.macos),
            lookRowsProvider.overrideWithValue(rows),
            lookStatusProvider.overrideWithValue(status),
          ],
        );
        addTearDown(c.dispose);
        return c;
      }

      final before = app((layout, form) => layout.statusOn(form));
      expect(before.read(lookIntroProvider), isTrue);
      await before.read(lookIntroProvider.notifier).answered();
      expect(prefs.get(kLookSeenKey), 1);

      final after = app(confirmedOnDesktop);
      expect(after.read(lookIntroProvider), isTrue);
      expect(await after.read(lookIntroProvider.notifier).stillDue(), isTrue);
      await after.read(lookIntroProvider.notifier).answered();
      expect(prefs.get(kLookSeenKey), 2);
      expect(app(confirmedOnDesktop).read(lookIntroProvider), isFalse);
    });

    test('the answer is stored as the newest revision', () async {
      final prefs = await _prefs({kLookSeenKey: 1});
      final c = ProviderContainer(
        overrides: [
          layoutPreferencesProvider.overrideWithValue(prefs),
          lookStartProvider.overrideWithValue(
            readLookStart(prefs, remoteExists: () => false),
          ),
          lookSystemProvider.overrideWithValue(LookSystem.macos),
          lookRowsProvider.overrideWithValue(rows),
          lookStatusProvider.overrideWithValue(confirmedOnDesktop),
        ],
      );
      addTearDown(c.dispose);
      expect(c.read(lookIntroProvider), isTrue);
      await c.read(lookIntroProvider.notifier).answered();
      expect(prefs.get(kLookSeenKey), 2);
    });
  });

  group('new or existing', () {
    Future<LookStart?> start(
      Map<String, Object> values, {
      bool remote = false,
    }) async => readLookStart(await _prefs(values), remoteExists: () => remote);

    test('nothing stored and no remotes is a new install', () async {
      final s = await start({});
      expect(s!.isNew, isTrue);
      expect(s.seen, 0);
    });

    test('any preference at all means Airclone was here before', () async {
      expect((await start({'skin': 'gnome'}))!.isNew, isFalse);
      expect((await start({'something_old': 1}))!.isNew, isFalse);
    });

    test('so does a remote', () async {
      expect((await start({}, remote: true))!.isNew, isFalse);
    });

    test('a first run that ended early is still new', () async {
      final s = await start({
        kLookNewKey: true,
        'jobs_dock_height': 300.0,
      }, remote: true);
      expect(s!.isNew, isTrue);
    });

    test('but not once a look has been chosen', () async {
      for (final chosen in const [
        'skin',
        'skin_explorer',
        'themeMode',
        'layout_desktop',
      ]) {
        final s = await start({kLookNewKey: true, chosen: 'anything'});
        expect(s!.isNew, isFalse, reason: chosen);
        expect(s.seen, 0);
      }
    });

    test('whatever an older version stored, it was here before', () async {
      for (final old in const <Map<String, Object>>[
        {'themeMode': 'dark'},
        {'skin': 'macos', 'themeMode': 'light', 'advanced_mode': true},
        {'transfer_tasks': '[]'},
        {'bookmarks': <String>[]},
        {'jobs_dock_height': 240.0, 'pane_split_ratio': 0.5},
        {'close_to_tray': false},
        // Of a type it no longer has.
        {'skin': 3, 'themeMode': false},
      ]) {
        final s = await start(old);
        expect(s!.isNew, isFalse, reason: '$old');
        expect(s.seen, 0);
      }
    });

    test('someone who has answered is not new', () async {
      final s = await start({kLookSeenKey: 1});
      expect(s!.isNew, isFalse);
      expect(s.seen, 1);
    });

    test('preferences that cannot be read: nobody is asked', () {
      expect(readLookStart(null), isNull);
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(lookIntroProvider), isFalse);
    });

    test('a value of another type does not break the start', () async {
      final s = await start({kLookSeenKey: 'one', kLookNewKey: 'yes'});
      expect(s!.isNew, isFalse);
      expect(s.seen, 0);
    });

    test('a rclone config counts once there is a remote in it', () {
      final dir = Directory.systemTemp.createTempSync('look_intro');
      addTearDown(() => dir.deleteSync(recursive: true));
      String file(String name, String text) =>
          (File('${dir.path}/$name')..writeAsStringSync(text)).path;
      expect(rcloneConfigHasRemotes(['${dir.path}/none', '']), isFalse);
      expect(rcloneConfigHasRemotes([file('empty', '\n# nothing\n')]), isFalse);
      expect(
        rcloneConfigHasRemotes([file('one', '# x\n[work]\ntype = drive\n')]),
        isTrue,
      );
      expect(
        rcloneConfigHasRemotes([
          file('locked', '# Encrypted\n\nRCLONE_ENCRYPT_V0:\nabc'),
        ]),
        isTrue,
      );
    });
  });

  group('remembering', () {
    Future<ProviderContainer> container(SharedPreferences prefs) async {
      final c = ProviderContainer(
        overrides: [
          layoutPreferencesProvider.overrideWithValue(prefs),
          lookStartProvider.overrideWithValue(
            readLookStart(prefs, remoteExists: () => false),
          ),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('nothing is remembered until it is answered', () async {
      final prefs = await _prefs({'skin': 'gnome'});
      final c = await container(prefs);
      expect(c.read(lookIntroProvider), isTrue);
      expect(prefs.getKeys(), {'skin'});

      var done = false;
      c.read(lookIntroProvider.notifier).done.then((_) => done = true);
      await Future<void>.delayed(Duration.zero);
      expect(done, isFalse);

      await c.read(lookIntroProvider.notifier).answered();
      expect(done, isTrue);
      expect(c.read(lookIntroProvider), isFalse);
      expect(prefs.get(kLookSeenKey), 1);
      expect(prefs.get(kLookNewKey), isNull);
      expect((await container(prefs)).read(lookIntroProvider), isFalse);
    });

    test('an answer to a newer version is not lowered', () async {
      final prefs = await _prefs({kLookSeenKey: 7});
      final c = await container(prefs);
      expect(c.read(lookIntroProvider), isFalse);
      await c.read(lookIntroProvider.notifier).answered();
      expect(prefs.get(kLookSeenKey), 7);
    });

    test('answered in another window meanwhile: not asked here', () async {
      final prefs = await _prefs({'skin': 'gnome'});
      final c = await container(prefs);
      expect(await c.read(lookIntroProvider.notifier).stillDue(), isTrue);
      await prefs.setInt(kLookSeenKey, 1);
      expect(await c.read(lookIntroProvider.notifier).stillDue(), isFalse);
      expect(c.read(lookIntroProvider), isFalse);
    });
  });
}
