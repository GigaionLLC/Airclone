/// Who is asked to choose a look, when, and what is suggested.
library;

import 'dart:io';

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/build_flavor.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/look_intro.dart';
import 'package:airclone/src/state/look_preview.dart';
import 'package:airclone/src/state/skin.dart';
import 'package:airclone/src/ui/look_intro_preview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Every layout finished everywhere, whatever `AppLayout` says today. A layout
/// that is not in the build is not there all the same.
LayoutStatus allFinished(AppLayout layout, DeviceForm _) =>
    layout.isInBuild ? LayoutStatus.confirmed : LayoutStatus.unsupported;

/// The three styles finished on the desktop and nowhere else.
LayoutStatus finishedOnDesktop(AppLayout layout, DeviceForm form) =>
    layout == AppLayout.airclone || form == DeviceForm.desktop
    ? allFinished(layout, form)
    : LayoutStatus.experimental;

/// Linux Style as the one that is finished after people have answered: the
/// question comes once more, for some of them.
const futureRow = LookRow(
  layout: AppLayout.linux,
  skin: Skin.gnome,
  name: 'Linux Style',
  modelledOn: 'Nautilus',
  sentence: 'Finished since.',
  drawing: drawLinuxLayout,
  news: [
    LookNews(2, systems: {LookSystem.linux}, forms: {DeviceForm.desktop}),
  ],
);

/// All looks with [futureRow] in the place of today's Linux row.
final futureRows = [
  for (final row in kLookRows) row.name == 'Linux Style' ? futureRow : row,
];

const _airclone = AppLayout.airclone;
LookRow _row(String name) => kLookRows.firstWhere((r) => r.name == name);

class _On extends DeviceFormController {
  _On(this.form);
  final DeviceForm form;
  @override
  DeviceForm build() => form;
}

class _Folds extends _On {
  _Folds(super.form);
  void turnInto(DeviceForm next) => state = next;
}

class _Desktop extends DeviceFormController {
  @override
  DeviceForm build() => DeviceForm.desktop;
}

Future<SharedPreferences> _prefs(Map<String, Object> values) {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

void main() {
  test('a sentence promises only what the device has', () {
    for (final row in kLookRows) {
      for (final form in [DeviceForm.phone, DeviceForm.tv]) {
        final said = row.sentenceOn(form);
        expect(said, isNot(contains('columns')), reason: '${row.name} $form');
        expect(said, isNot(contains('large icons')));
      }
    }
  });

  TestWidgetsFlutterBinding.ensureInitialized();

  group('what is suggested', () {
    test('Windows Style on every system and every device', () {
      for (final form in DeviceForm.values) {
        for (final system in LookSystem.values) {
          expect(
            suggestLook(system, form, statusOn: allFinished).name,
            'Windows Style',
            reason: '$system $form',
          );
          // As it is in this version.
          final ready =
              AppLayout.explorer.statusOn(form) == LayoutStatus.confirmed;
          expect(
            suggestLook(system, form).name,
            ready ? 'Windows Style' : 'Airclone',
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
          for (final system in LookSystem.values) {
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
      LayoutStatusOn statusOn = allFinished,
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

    // What version 1.1.0 stored: the colors, before there were layouts.
    test('a skin alone means the row that looks like it', () {
      const names = {
        Skin.airclone: 'Airclone',
        Skin.windows: 'Windows Style',
        Skin.macos: kMacLayoutInBuild ? 'macOS Style' : null,
        Skin.gnome: 'Linux Style',
      };
      for (final skin in Skin.values) {
        final now = (layout: _airclone, skin: skin);
        expect(picked(null, skin, now), names[skin]);
      }
    });

    test('but never an unfinished layout', () {
      for (final skin in [Skin.windows, Skin.macos, Skin.gnome]) {
        expect(
          picked(null, skin, (
            layout: _airclone,
            skin: skin,
          ), statusOn: (l, _) => finishedOnDesktop(l, DeviceForm.phone)),
          isNull,
        );
      }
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
        picked('linux', Skin.windows, (
          layout: AppLayout.linux,
          skin: Skin.gnome,
        )),
        'Linux Style',
      );
      expect(
        picked('airclone', null, (layout: _airclone, skin: Skin.airclone)),
        'Airclone',
      );
      // The old arrangement in other colors is no row, and choosing the layout
      // as well says that the colors were not the whole choice.
      for (final skin in [Skin.windows, Skin.macos, Skin.gnome]) {
        final now = (layout: _airclone, skin: skin);
        expect(picked('airclone', skin, now), isNull);
        // Nor is what stands in for a layout of a newer version.
        expect(picked('later', skin, now), isNull);
      }
    });
  });

  group('the Airclone design is retired', () {
    test('where Windows Style is finished, and that is the default there', () {
      for (final form in DeviceForm.values) {
        final windows = form == DeviceForm.desktop;
        final look = defaultLook(form, statusOn: finishedOnDesktop);
        expect(look.name, windows ? 'Windows Style' : 'Airclone');
        expect(defaultLook(form, statusOn: allFinished).name, 'Windows Style');
      }
    });

    test('a television gets the default too', () {
      LayoutStatus everywhere(AppLayout l, DeviceForm f) =>
          l == AppLayout.explorer
          ? LayoutStatus.confirmed
          : finishedOnDesktop(l, f);
      for (final system in LookSystem.values) {
        expect(
          suggestLook(system, DeviceForm.tv, statusOn: everywhere).name,
          'Windows Style',
        );
        expect(
          suggestLook(system, DeviceForm.tv, statusOn: finishedOnDesktop).name,
          'Airclone',
        );
      }
    });

    test('only that one', () {
      expect(kLookRows.where((r) => r.isRetired), [kAircloneLook]);
    });

    test('no other finished layout takes its place', () {
      LayoutStatus withoutWindows(AppLayout l, DeviceForm f) =>
          l == AppLayout.explorer
          ? LayoutStatus.experimental
          : LayoutStatus.confirmed;
      final look = defaultLook(DeviceForm.desktop, statusOn: withoutWindows);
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
        final prefs = await _prefs(stored);
        final c = ProviderContainer(
          overrides: [
            layoutPreferencesProvider.overrideWithValue(prefs),
            deviceFormProvider.overrideWith(_Desktop.new),
            layoutStatusProvider.overrideWithValue(finishedOnDesktop),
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
        kInMacAppStore ? 'macOS Style' : 'macOS Style (like Finder)',
        'Linux Style (like Nautilus)',
        'Airclone',
      ]);
    });

    test('has every layout and every skin, and no look twice', () {
      expect(kLookRows.map((r) => r.layout), unorderedEquals(AppLayout.values));
      expect(kLookRows.map((r) => r.skin), unorderedEquals(Skin.values));
      for (final row in kLookRows) {
        // Or it could not be stored.
        expect(row.layout.skins, contains(row.skin));
      }
    });

    test('every style is a layout of its own, in its own colors', () {
      for (final (name, layout, skin) in const [
        ('Windows Style', AppLayout.explorer, Skin.windows),
        ('macOS Style', AppLayout.mac, Skin.macos),
        ('Linux Style', AppLayout.linux, Skin.gnome),
      ]) {
        expect(_row(name).look, (layout: layout, skin: skin));
        expect(layout.label, name);
        expect(_row(name).isRetired, isFalse);
      }
    });

    test('one question is enough: nobody was asked before', () {
      expect(
        [for (final row in kLookRows) ...row.news].map((n) => n.revision),
        [1],
      );
    });

    test('every look has a name, a row or not', () {
      expect(
        lookName(_row('macOS Style').look),
        kInMacAppStore ? 'macOS Style' : 'macOS Style (like Finder)',
      );
      expect(lookName(kAircloneLook.look), 'Airclone');
      expect(
        lookName((layout: _airclone, skin: Skin.windows)),
        'Airclone with Windows colors',
      );
      expect(
        lookName((layout: _airclone, skin: Skin.macos)),
        'Airclone with macOS colors',
      );
    });

    test('everybody is asked once, when the look for their device is '
        'ready', () {
      for (final form in DeviceForm.values) {
        for (final system in LookSystem.values) {
          for (final status in LayoutStatus.values) {
            LayoutStatus on(AppLayout l, DeviceForm f) =>
                l == AppLayout.explorer ? status : l.statusOn(f);
            final ready = status == LayoutStatus.confirmed;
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

  group('a style that is finished after people have answered', () {
    final rows = futureRows;

    test('is not the first choice on its system, but for who picked it', () {
      expect(
        suggestLook(
          LookSystem.linux,
          DeviceForm.desktop,
          rows: rows,
          statusOn: finishedOnDesktop,
        ).name,
        'Windows Style',
      );
      const had = (layout: _airclone, skin: Skin.gnome);
      expect(
        pickedLook(
          DeviceForm.desktop,
          savedLayout: null,
          savedSkin: Skin.gnome,
          now: had,
          rows: rows,
          statusOn: finishedOnDesktop,
        ),
        same(futureRow),
      );
      expect(lookName(had, rows: rows), 'Airclone with Linux colors');
    });

    test('asks again, but only whom it is for and where it is confirmed', () {
      bool again(LookSystem system, DeviceForm form, LayoutStatusOn status) =>
          lookHasNews(1, system, form, rows: rows, statusOn: status);
      const desktop = DeviceForm.desktop;
      expect(again(LookSystem.linux, desktop, allFinished), isTrue);
      expect(again(LookSystem.windows, desktop, allFinished), isFalse);
      expect(again(LookSystem.linux, DeviceForm.tablet, allFinished), isFalse);
      expect(
        again(
          LookSystem.linux,
          desktop,
          (l, f) => l == AppLayout.linux
              ? LayoutStatus.experimental
              : allFinished(l, f),
        ),
        isFalse,
      );
      expect(
        lookHasNews(
          2,
          LookSystem.linux,
          desktop,
          rows: rows,
          statusOn: allFinished,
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
      ProviderContainer app(LayoutStatusOn status) {
        final c = ProviderContainer(
          overrides: [
            layoutPreferencesProvider.overrideWithValue(prefs),
            lookStartProvider.overrideWithValue(
              readLookStart(prefs, remoteExists: () => false),
            ),
            deviceFormProvider.overrideWith(_Desktop.new),
            lookSystemProvider.overrideWithValue(LookSystem.linux),
            lookRowsProvider.overrideWithValue([news, ...kLookRows.skip(1)]),
            layoutStatusProvider.overrideWithValue(status),
          ],
        );
        addTearDown(c.dispose);
        return c;
      }

      final before = app(
        (layout, form) => finishedOnDesktop(layout, DeviceForm.phone),
      );
      expect(before.read(lookIntroProvider), isTrue);
      await before.read(lookIntroProvider.notifier).answered();
      expect(prefs.get(kLookSeenKey), 1);

      final after = app(finishedOnDesktop);
      expect(after.read(lookIntroProvider), isTrue);
      expect(await after.read(lookIntroProvider.notifier).stillDue(), isTrue);
      await after.read(lookIntroProvider.notifier).answered();
      expect(prefs.get(kLookSeenKey), 2);
      expect(app(finishedOnDesktop).read(lookIntroProvider), isFalse);
    });

    test('the answer is stored as the newest revision', () async {
      final prefs = await _prefs({kLookSeenKey: 1});
      final c = ProviderContainer(
        overrides: [
          layoutPreferencesProvider.overrideWithValue(prefs),
          lookStartProvider.overrideWithValue(
            readLookStart(prefs, remoteExists: () => false),
          ),
          lookSystemProvider.overrideWithValue(LookSystem.linux),
          lookRowsProvider.overrideWithValue(rows),
          layoutStatusProvider.overrideWithValue(finishedOnDesktop),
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
          layoutStatusProvider.overrideWithValue(
            ready
                ? allFinished
                : (layout, _) => finishedOnDesktop(layout, DeviceForm.phone),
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
      LayoutStatusOn statusOn = allFinished,
    }) async {
      await prefs.setBool('show_experimental_layouts', experimental);
      final c = ProviderContainer(
        overrides: [
          layoutPreferencesProvider.overrideWithValue(prefs),
          deviceFormProvider.overrideWith(_Desktop.new),
          layoutStatusProvider.overrideWithValue(statusOn),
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
          // As if Windows Style were not finished here.
          LayoutStatus statusOn(AppLayout l, DeviceForm f) =>
              l == AppLayout.explorer
              ? LayoutStatus.experimental
              : allFinished(l, f);
          for (final row in kLookRows) {
            if (statusOn(row.layout, DeviceForm.desktop) !=
                    LayoutStatus.confirmed ||
                row.look == (layout: _airclone, skin: skin)) {
              continue;
            }
            final prefs = await _prefs({
              'layout_desktop': hidden,
              'skin': skin.name,
            });
            final c = await app(prefs, statusOn: statusOn);
            expect(c.read(currentLookProvider), (
              layout: _airclone,
              skin: skin,
            ));
            await c.read(lookPreviewProvider.notifier).use(row.look);
            for (final experimental in [false, true]) {
              final next = await app(
                prefs,
                experimental: experimental,
                statusOn: statusOn,
              );
              expect(next.read(currentLookProvider), row.look);
            }
          }
        });
      }
    }

    test('the last choice counts, also after one in another browser '
        'tab', () async {
      final prefs = await _prefs({});
      final b = await app(prefs);
      expect(b.read(chosenLayoutProvider), _airclone);
      await prefs.setString('layout_desktop', 'explorer');
      await prefs.setString('skin', 'macos');
      // What this tab shows, and something else.
      for (final look in [
        b.read(currentLookProvider),
        _row('Linux Style').look,
      ]) {
        await b.read(lookPreviewProvider.notifier).use(look);
        final next = await app(prefs);
        expect(next.read(currentLookProvider), look);
        await prefs.setString('layout_desktop', 'explorer');
      }
    });
  });

  group('a new user', () {
    for (final form in DeviceForm.values) {
      test('on a ${form.name}: asked once, and Windows Style without an '
          'answer', () async {
        final prefs = await _prefs({});
        ProviderContainer start() {
          final c = ProviderContainer(
            overrides: [
              layoutPreferencesProvider.overrideWithValue(prefs),
              lookStartProvider.overrideWithValue(
                readLookStart(prefs, remoteExists: () => false),
              ),
              deviceFormProvider.overrideWith(() => _On(form)),
            ],
          );
          addTearDown(c.dispose);
          return c;
        }

        final c = start();
        // Follows the status, for a form that has to be set back.
        final ready =
            AppLayout.explorer.statusOn(form) == LayoutStatus.confirmed;
        expect(c.read(lookIntroProvider), ready);
        if (!ready) return;
        final look = c.read(newUserLookProvider)!;
        expect(look, _row('Windows Style').look);
        expect(c.read(offeredLooksProvider).map((r) => r.name), [
          for (final row in kLookRows)
            if (!row.isRetired &&
                row.layout.statusOn(form) == LayoutStatus.confirmed)
              row.name,
        ]);
        // As showLookIntro() does when the page is closed.
        await c.read(lookPreviewProvider.notifier).use(look);
        await c.read(lookIntroProvider.notifier).answered();
        expect(prefs.get('layout_${form.name}'), 'explorer');
        final next = start();
        expect(next.read(lookIntroProvider), isFalse);
        expect(next.read(currentLookProvider), look);
        // The old design is not on offer, not even in Settings.
        expect(next.read(offeredLooksProvider), isNot(contains(kAircloneLook)));
      });
    }
  });

  group('a foldable', () {
    Future<ProviderContainer> app(SharedPreferences prefs, _Folds form) async {
      final c = ProviderContainer(
        overrides: [
          layoutPreferencesProvider.overrideWithValue(prefs),
          deviceFormProvider.overrideWith(() => form),
          layoutStatusProvider.overrideWithValue(allFinished),
        ],
      );
      addTearDown(c.dispose);
      c.read(deviceFormProvider);
      return c;
    }

    test('the choice made folded holds when it is opened, and the other way '
        'round', () async {
      for (final (from, to) in const [
        (DeviceForm.phone, DeviceForm.tablet),
        (DeviceForm.tablet, DeviceForm.phone),
      ]) {
        final prefs = await _prefs({});
        final form = _Folds(from);
        final c = await app(prefs, form);
        await c
            .read(lookPreviewProvider.notifier)
            .use(_row('Windows Style').look);
        form.turnInto(to);
        expect(c.read(chosenLayoutProvider), AppLayout.explorer);
        expect(prefs.getKeys(), {'layout_${from.name}'});
        // Another one there is for there alone.
        await c
            .read(lookPreviewProvider.notifier)
            .use(_row('Linux Style').look);
        expect(c.read(chosenLayoutProvider), AppLayout.linux);
        form.turnInto(from);
        expect(c.read(chosenLayoutProvider), AppLayout.explorer);
      }
    });

    test('agreeing with it there makes it a choice of its own', () async {
      final prefs = await _prefs({'layout_phone': 'explorer'});
      final form = _Folds(DeviceForm.tablet);
      final c = await app(prefs, form);
      await c
          .read(lookPreviewProvider.notifier)
          .use(_row('Windows Style').look);
      form.turnInto(DeviceForm.phone);
      await c.read(lookPreviewProvider.notifier).use(_row('Linux Style').look);
      form.turnInto(DeviceForm.tablet);
      expect(c.read(chosenLayoutProvider), AppLayout.explorer);
    });

    test('nothing passes between the other forms', () async {
      for (final saved in DeviceForm.values) {
        final prefs = await _prefs({'layout_${saved.name}': 'explorer'});
        for (final form in DeviceForm.values) {
          final c = await app(prefs, _Folds(form));
          const folds = {DeviceForm.phone, DeviceForm.tablet};
          final holds = form == saved || folds.containsAll({form, saved});
          expect(
            c.read(chosenLayoutProvider),
            holds ? AppLayout.explorer : _airclone,
            reason: '$saved $form',
          );
        }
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
          layoutStatusProvider.overrideWithValue(allFinished),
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
