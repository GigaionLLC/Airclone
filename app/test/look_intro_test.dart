/// Who is asked to choose a look, when, and what is suggested.
library;

import 'dart:io';

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/look_intro.dart';
import 'package:airclone/src/state/look_preview.dart';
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

/// The macOS row once it has a layout of its own. Explorer's place in the list
/// of layouts stands in for that layout.
const futureRow = LookRow(
  layout: AppLayout.explorer,
  skin: Skin.macos,
  name: 'macOS',
  modelledOn: 'Finder',
  sentence: 'Arranged like the Finder.',
  drawing: drawExplorerLayout,
  suggestedOn: {LookSystem.macos},
  news: [
    LookNews(2, systems: {LookSystem.macos}, forms: {DeviceForm.desktop}),
  ],
);

/// All looks with [futureRow] in the place of today's macOS row.
final futureRows = [
  for (final row in kLookRows) row.name == 'macOS' ? futureRow : row,
];

const _airclone = AppLayout.airclone;
LookRow _row(String name) => kLookRows.firstWhere((r) => r.name == name);

LayoutStatus _allConfirmed(AppLayout _, DeviceForm _) => LayoutStatus.confirmed;

Future<SharedPreferences> _prefs(Map<String, Object> values) {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('what is suggested', () {
    test('the look of the system, once its layout is confirmed', () {
      const names = {
        LookSystem.windows: 'Windows',
        LookSystem.macos: 'macOS',
        LookSystem.ios: 'macOS',
        LookSystem.linux: 'Linux',
        LookSystem.android: 'Windows',
      };
      for (final form in DeviceForm.values) {
        for (final system in LookSystem.values) {
          expect(
            suggestLook(system, form, statusOn: _allConfirmed).name,
            // Its own design is made for a remote control.
            form == DeviceForm.tv ? 'Airclone' : names[system],
            reason: '$system $form',
          );
        }
      }
    });

    test('Airclone where that layout is not confirmed', () {
      for (final status in [
        LayoutStatus.experimental,
        LayoutStatus.unsupported,
      ]) {
        for (final form in DeviceForm.values) {
          for (final system in [LookSystem.windows, LookSystem.android]) {
            expect(
              suggestLook(
                system,
                form,
                statusOn: (l, f) =>
                    l == AppLayout.explorer ? status : l.statusOn(f),
              ),
              same(kAircloneLook),
            );
          }
        }
      }
    });
  });

  group('the look someone picked before', () {
    const form = DeviceForm.desktop;
    String? picked(
      String? layout,
      Skin? skin,
      Look now, {
      LookStatus statusOn = _allConfirmed,
      List<LookRow> rows = kLookRows,
    }) => pickedLook(
      form,
      savedLayout: layout,
      savedSkin: skin,
      now: now,
      rows: rows,
      statusOn: statusOn,
    )?.name;

    test('nothing stored: none', () {
      for (final skin in Skin.values) {
        expect(picked(null, null, (layout: _airclone, skin: skin)), isNull);
      }
    });

    test('a skin alone means the row that looks like it', () {
      const names = {
        Skin.airclone: 'Airclone',
        Skin.windows: 'Windows',
        Skin.macos: 'macOS',
        Skin.gnome: 'Linux',
      };
      for (final skin in Skin.values) {
        final now = (layout: _airclone, skin: skin);
        expect(picked(null, skin, now), names[skin]);
      }
    });

    test('but never an unfinished layout', () {
      expect(
        picked(null, Skin.windows, (
          layout: _airclone,
          skin: Skin.windows,
        ), statusOn: (l, f) => l.statusOn(f)),
        AppLayout.explorer.statusOn(form) == LayoutStatus.confirmed
            ? 'Windows'
            : isNull,
      );
    });

    test('with a layout stored, the row that is exactly what they have', () {
      expect(
        picked('explorer', Skin.gnome, (
          layout: AppLayout.explorer,
          skin: Skin.windows,
        )),
        'Windows',
      );
      expect(
        picked('airclone', null, (layout: _airclone, skin: Skin.macos)),
        'macOS',
      );
      expect(
        picked('airclone', Skin.windows, (
          layout: _airclone,
          skin: Skin.windows,
        )),
        isNull,
      );
      // Stored by a newer version: what stands in for it.
      expect(
        picked('later', Skin.gnome, (layout: _airclone, skin: Skin.gnome)),
        'Linux',
      );
    });
  });

  group('the table', () {
    test('is in the order everybody sees', () {
      expect(kLookRows.map((r) => r.fullName), [
        'Windows (Windows Explorer)',
        'macOS (Finder)',
        'Linux (Nautilus)',
        'Airclone',
      ]);
    });

    test('has every layout and every skin, and no look twice', () {
      expect(kLookRows.map((r) => r.layout).toSet(), AppLayout.values.toSet());
      expect(kLookRows.map((r) => r.skin), unorderedEquals(Skin.values));
      for (final row in kLookRows) {
        // Or it could not be stored.
        expect(row.layout.skins, contains(row.skin));
      }
    });

    test('macOS and Linux do not promise a layout of their own', () {
      for (final name in ['macOS', 'Linux']) {
        expect(_row(name).layout, _airclone);
        expect(_row(name).sentence, contains('Airclone arrangement'));
      }
    });

    test('every look has a name, a row or not', () {
      expect(lookName(_row('macOS').look), 'macOS (Finder)');
      expect(lookName(kAircloneLook.look), 'Airclone');
      expect(
        lookName((layout: _airclone, skin: Skin.windows)),
        'Airclone with Windows colors',
      );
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

  group('a row that gets a layout of its own', () {
    final rows = futureRows;

    test('is still the one for its system and for who picked it', () {
      expect(
        suggestLook(
          LookSystem.macos,
          DeviceForm.desktop,
          rows: rows,
          statusOn: confirmedOnDesktop,
        ),
        same(futureRow),
      );
      const had = (layout: _airclone, skin: Skin.macos);
      expect(
        pickedLook(
          DeviceForm.desktop,
          savedLayout: null,
          savedSkin: Skin.macos,
          now: had,
          rows: rows,
          statusOn: confirmedOnDesktop,
        ),
        same(futureRow),
      );
      expect(lookName(had, rows: rows), 'Airclone with macOS colors');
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

  test('choosing what the app wears anyway is remembered as a choice, and '
      'takes nothing from a newer version', () async {
    final host = (layout: _airclone, skin: Skin.forHost());
    for (final before in <Map<String, Object>>[
      {},
      {'skin': 'someday', 'layout_desktop': 'later'},
    ]) {
      final prefs = await _prefs(before);
      final c = ProviderContainer(
        overrides: [layoutPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(c.dispose);
      expect(c.read(currentLookProvider), host);
      await c.read(lookPreviewProvider.notifier).use(host);
      expect({
        for (final k in prefs.getKeys()) k: prefs.get(k),
      }, before.isEmpty ? {'skin': host.skin.name} : before);
    }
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
