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
  name: 'macOS Style',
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
  for (final row in kLookRows) row.name == 'macOS Style' ? futureRow : row,
];

const _airclone = AppLayout.airclone;
LookRow _row(String name) => kLookRows.firstWhere((r) => r.name == name);

class _Desktop extends DeviceFormController {
  @override
  DeviceForm build() => DeviceForm.desktop;
}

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
        LookSystem.windows: 'Windows Style',
        LookSystem.macos: 'macOS Style',
        LookSystem.ios: 'macOS Style',
        LookSystem.linux: 'Linux Style',
        LookSystem.android: 'Windows Style',
      };
      for (final form in DeviceForm.values) {
        for (final system in LookSystem.values) {
          expect(
            suggestLook(system, form, statusOn: _allConfirmed).name,
            // It has no system one knows a file manager from.
            form == DeviceForm.tv ? 'Windows Style' : names[system],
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
        Skin.windows: 'Windows Style',
        Skin.macos: 'macOS Style',
        Skin.gnome: 'Linux Style',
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
            ? 'Windows Style'
            : isNull,
      );
    });

    test('with a layout stored, the row that is exactly what they have', () {
      expect(
        picked('explorer', Skin.gnome, (
          layout: AppLayout.explorer,
          skin: Skin.windows,
        )),
        'Windows Style',
      );
      expect(
        picked('airclone', null, (layout: _airclone, skin: Skin.macos)),
        'macOS Style',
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
        'Linux Style',
      );
    });
  });

  group('the Airclone design is retired', () {
    test('where Windows Style is finished, and that is the default there', () {
      for (final form in DeviceForm.values) {
        final windows = form == DeviceForm.desktop;
        final look = defaultLook(form, statusOn: confirmedOnDesktop);
        expect(look.name, windows ? 'Windows Style' : 'Airclone');
      }
      expect(defaultLook(DeviceForm.desktop).name, 'Airclone');
    });

    test('a television gets the default too', () {
      LayoutStatus everywhere(AppLayout l, DeviceForm f) =>
          l == AppLayout.explorer ? LayoutStatus.confirmed : l.statusOn(f);
      for (final system in LookSystem.values) {
        expect(
          suggestLook(system, DeviceForm.tv, statusOn: everywhere).name,
          'Windows Style',
        );
        expect(suggestLook(system, DeviceForm.tv).name, 'Airclone');
      }
    });

    test('only that one', () {
      expect(kLookRows.where((r) => r.isRetired), [kAircloneLook]);
    });

    test('no other finished layout takes its place', () {
      LayoutStatus macFirst(AppLayout l, DeviceForm f) =>
          l == AppLayout.mac ? LayoutStatus.confirmed : l.statusOn(f);
      const rows = [
        LookRow(
          layout: AppLayout.mac,
          skin: Skin.macos,
          name: 'macOS Style',
          sentence: '',
          drawing: drawAircloneLayout,
        ),
        ...kLookRows,
      ];
      final look = defaultLook(
        DeviceForm.desktop,
        rows: rows,
        statusOn: macFirst,
      );
      expect(look, same(kAircloneLook));
    });

    for (final (who, stored, isNew, offered) in [
      ('nobody who has another', {'skin': 'macos'}, false, false),
      (
        'nobody new, before they have chosen',
        {'skin': 'airclone'},
        true,
        false,
      ),
      ('whoever has it', {'skin': 'airclone'}, false, true),
      (
        'nobody with that skin in Explorer behind it',
        {'skin': 'airclone', 'layout_desktop': 'explorer'},
        false,
        false,
      ),
    ]) {
      test('offered to $who', () async {
        final prefs = await _prefs({
          ...stored,
          'show_experimental_layouts': true,
        });
        final c = ProviderContainer(
          overrides: [
            layoutPreferencesProvider.overrideWithValue(prefs),
            deviceFormProvider.overrideWith(_Desktop.new),
            lookStatusProvider.overrideWithValue(confirmedOnDesktop),
            lookStartProvider.overrideWithValue(
              LookStart(isNew: isNew, seen: 0),
            ),
          ],
        );
        addTearDown(c.dispose);
        c.listen(offeredLooksProvider, (_, _) {});
        await pumpEventQueue();
        expect(c.read(offeredLooksProvider).contains(kAircloneLook), offered);
      });
    }
  });

  group('the table', () {
    test('is in the order everybody sees', () {
      expect(kLookRows.map((r) => r.fullName), [
        'Windows Style (like Windows Explorer)',
        'macOS Style (like Finder)',
        'Linux Style (like Nautilus)',
        'Airclone',
      ]);
    });

    test('has every layout and every skin, and no look twice', () {
      // These two stand in with a skin until their own layout is ready.
      const later = {AppLayout.mac, AppLayout.linux};
      expect(
        kLookRows.map((r) => r.layout).toSet(),
        AppLayout.values.toSet().difference(later),
      );
      expect(kLookRows.map((r) => r.skin), unorderedEquals(Skin.values));
      for (final row in kLookRows) {
        // Or it could not be stored.
        expect(row.layout.skins, contains(row.skin));
      }
    });

    test('macOS and Linux do not promise a layout of their own', () {
      for (final name in ['macOS Style', 'Linux Style']) {
        expect(_row(name).layout, _airclone);
        expect(_row(name).sentence, contains('where Airclone puts them'));
      }
    });

    test('an iPhone and an iPad are called what they are', () {
      const ios = LookSystem.ios;
      expect(ios.labelOn(DeviceForm.phone), 'iPhone');
      expect(ios.labelOn(DeviceForm.tablet), 'iPad');
      // A browser does not say which.
      expect(ios.labelOn(DeviceForm.web), 'iPhone and iPad');
      expect(LookSystem.android.labelOn(DeviceForm.phone), 'Android');
      expect(LookSystem.android.labelOn(DeviceForm.tv), 'TV');
    });

    test('every look has a name, a row or not', () {
      expect(lookName(_row('macOS Style').look), 'macOS Style (like Finder)');
      expect(lookName(kAircloneLook.look), 'Airclone');
      expect(
        lookName((layout: _airclone, skin: Skin.windows)),
        'Airclone with Windows colors',
      );
    });

    test('everybody is asked once, when the look for their device is '
        'ready', () {
      for (final form in DeviceForm.values) {
        for (final system in LookSystem.values) {
          for (final status in LayoutStatus.values) {
            LayoutStatus on(AppLayout l, DeviceForm f) =>
                l == AppLayout.explorer ? status : l.statusOn(f);
            final ready =
                status == LayoutStatus.confirmed ||
                form == DeviceForm.tv ||
                !{LookSystem.windows, LookSystem.android}.contains(system);
            final reason = '$system $form $status';
            expect(
              lookHasNews(0, system, form, statusOn: on),
              ready,
              reason: reason,
            );
            expect(
              lookHasNews(1, system, form, statusOn: on),
              isFalse,
              reason: reason,
            );
          }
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
      // News for everybody of a layout that is not confirmed yet.
      final prefs = await _prefs({'skin': 'gnome'});
      const news = LookRow(
        layout: AppLayout.explorer,
        skin: Skin.windows,
        name: 'News',
        sentence: '',
        drawing: drawExplorerLayout,
        news: [LookNews(2)],
      );
      ProviderContainer app(LookStatus status) {
        final c = ProviderContainer(
          overrides: [
            layoutPreferencesProvider.overrideWithValue(prefs),
            lookStartProvider.overrideWithValue(
              readLookStart(prefs, remoteExists: () => false),
            ),
            deviceFormProvider.overrideWith(_Desktop.new),
            lookSystemProvider.overrideWithValue(LookSystem.linux),
            lookRowsProvider.overrideWithValue([news, ...kLookRows.skip(1)]),
            lookStatusProvider.overrideWithValue(status),
          ],
        );
        addTearDown(c.dispose);
        return c;
      }

      final before = app(
        (layout, _) => layout == _airclone
            ? LayoutStatus.confirmed
            : LayoutStatus.experimental,
      );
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

  group('while the look for this device is not ready', () {
    ProviderContainer app(SharedPreferences prefs, {bool ready = false}) {
      final c = ProviderContainer(
        overrides: [
          layoutPreferencesProvider.overrideWithValue(prefs),
          lookStartProvider.overrideWithValue(
            readLookStart(prefs, remoteExists: () => false),
          ),
          deviceFormProvider.overrideWith(_Desktop.new),
          lookSystemProvider.overrideWithValue(LookSystem.windows),
          lookStatusProvider.overrideWithValue(
            ready
                ? _allConfirmed
                : (layout, _) => layout == _airclone
                      ? LayoutStatus.confirmed
                      : LayoutStatus.experimental,
          ),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('nobody is asked, and opening the page from Settings does not use up '
        'the question', () async {
      final prefs = await _prefs({'skin': 'gnome'});
      final early = app(prefs);
      expect(early.read(lookIntroProvider), isFalse);
      await early.read(lookIntroProvider.notifier).done;
      await early.read(lookIntroProvider.notifier).answered();
      expect(prefs.getKeys(), {'skin'});

      final later = app(prefs, ready: true);
      expect(later.read(lookIntroProvider), isTrue);
      await later.read(lookIntroProvider.notifier).answered();
      expect(prefs.get(kLookSeenKey), 1);
    });

    test(
      'a new user has something to keep by the time they are asked',
      () async {
        // As startLookIntro() leaves it on the first start.
        final prefs = await _prefs({kLookNewKey: true});
        expect(app(prefs).read(lookIntroProvider), isFalse);
        await prefs.setDouble('jobs_dock_height', 300);
        final later = app(prefs, ready: true);
        expect(later.read(lookIntroProvider), isTrue);
        expect(later.read(lookStartProvider)!.isNew, isFalse);
      },
    );
  });

  group('a stored layout that is not the one in use', () {
    Future<ProviderContainer> app(
      SharedPreferences prefs, {
      bool experimental = false,
    }) async {
      await prefs.setBool('show_experimental_layouts', experimental);
      final c = ProviderContainer(
        overrides: [
          layoutPreferencesProvider.overrideWithValue(prefs),
          deviceFormProvider.overrideWith(_Desktop.new),
        ],
      );
      addTearDown(c.dispose);
      // The skin is read just after the start.
      c.read(savedSkinProvider);
      await Future<void>.delayed(Duration.zero);
      return c;
    }

    for (final hidden in ['explorer', 'later']) {
      for (final skin in Skin.values) {
        test('$hidden, wearing ${skin.name}: another look replaces it for '
            'good', () async {
          for (final row in kLookRows.where((r) => r.layout == _airclone)) {
            if (row.skin == skin) continue;
            final prefs = await _prefs({
              'layout_desktop': hidden,
              'skin': skin.name,
            });
            // Once Explorer is confirmed there is nothing hidden about it.
            if (AppLayout.fromName(hidden)?.statusOn(DeviceForm.desktop) ==
                LayoutStatus.confirmed) {
              continue;
            }
            final c = await app(prefs);
            expect(c.read(currentLookProvider), (
              layout: _airclone,
              skin: skin,
            ));
            await c.read(lookPreviewProvider.notifier).use(row.look);
            for (final experimental in [false, true]) {
              final next = await app(prefs, experimental: experimental);
              expect(next.read(currentLookProvider), row.look);
            }
          }
        });
      }
    }

    test('the last choice counts, also after one in another browser '
        'tab', () async {
      final prefs = await _prefs({});
      final b = await app(prefs, experimental: true);
      expect(b.read(chosenLayoutProvider), _airclone);
      await prefs.setString('layout_desktop', 'explorer');
      await prefs.setString('skin', 'macos');
      // What this tab shows, and something else.
      for (final look in [
        b.read(currentLookProvider),
        _row('Linux Style').look,
      ]) {
        await b.read(lookPreviewProvider.notifier).use(look);
        final next = await app(prefs, experimental: true);
        expect(next.read(currentLookProvider), look);
        await prefs.setString('layout_desktop', 'explorer');
      }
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
          lookStatusProvider.overrideWithValue(_allConfirmed),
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
