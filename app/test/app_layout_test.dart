import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/build_flavor.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/skin.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ResolvedLayout _resolve(
  String? saved, {
  DeviceForm form = DeviceForm.desktop,
  bool experimental = true,
  LayoutStatusOn statusOn = layoutStatusOn,
}) => resolveLayout(
  savedName: saved,
  form: form,
  showExperimental: experimental,
  statusOn: statusOn,
);

/// As if no style were finished yet.
LayoutStatus _unfinished(AppLayout layout, DeviceForm _) =>
    layout == AppLayout.airclone
    ? LayoutStatus.confirmed
    : LayoutStatus.experimental;

/// Lets the providers' asynchronous loads finish.
Future<void> _settle() => Future<void>.delayed(Duration.zero);

Future<Map<String, Object?>> _stored() async {
  final p = await SharedPreferences.getInstance();
  return {for (final k in p.getKeys()) k: p.get(k)};
}

/// A running app: every provider of the setting read once and loaded.
Future<ProviderContainer> _start() async {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  c.read(savedLayoutsProvider);
  for (final layout in AppLayout.values) {
    c.read(layoutSkinProvider(layout));
  }
  await _settle();
  return c;
}

/// The skin on screen on a desktop.
Skin _skinShown(ProviderContainer c) => c.read(
  layoutSkinProvider(
    _resolve(c.read(savedLayoutsProvider)[DeviceForm.desktop]).layout,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('declarations', () {
    test('every layout declares every device form', () {
      for (final layout in AppLayout.values) {
        expect(
          layout.status.keys.toSet(),
          DeviceForm.values.toSet(),
          reason: '${layout.name} must say where it works',
        );
      }
    });

    test('every layout offers its default skin, and no skin twice', () {
      for (final layout in AppLayout.values) {
        expect(layout.label, isNotEmpty);
        expect(layout.skins, contains(layout.defaultSkin));
        expect(layout.skins.toSet(), hasLength(layout.skins.length));
      }
    });

    test('Airclone can always be the fallback', () {
      const a = AppLayout.airclone;
      expect(a.status.values.toSet(), {LayoutStatus.confirmed});
      expect(a.skins, Skin.values);
      expect(a.defaultSkin, Skin.forHost());
    });

    test('people read the name of the look, and the saved id stays', () {
      expect(AppLayout.explorer.label, 'Windows Style');
      expect(AppLayout.explorer.name, 'explorer');
    });

    test('the three styles are finished on every device, each in one skin', () {
      // One that is set back on a form for now goes in here as well. Everything
      // else follows the status by itself.
      const setBack = <(AppLayout, DeviceForm)>{};
      for (final (layout, skin) in [
        (AppLayout.explorer, Skin.windows),
        (AppLayout.mac, Skin.macos),
        (AppLayout.linux, Skin.gnome),
      ]) {
        expect(layout.skins, [skin]);
        expect(layout.defaultSkin, skin);
        final inBuild = layout != AppLayout.mac || kMacLayoutInBuild;
        for (final form in DeviceForm.values) {
          expect(
            layout.statusOn(form),
            !inBuild
                ? LayoutStatus.unsupported
                : setBack.contains((layout, form))
                ? LayoutStatus.experimental
                : LayoutStatus.confirmed,
            reason: '${layout.name} ${form.name}',
          );
        }
      }
    });

    test('stored names are fixed', () {
      expect(AppLayout.values.map((l) => l.name), [
        'airclone',
        'explorer',
        'mac',
        'linux',
      ]);
      expect(DeviceForm.values.map((f) => f.name), [
        'desktop',
        'tablet',
        'phone',
        'tv',
        'web',
      ]);
    });
  });

  group('resolveLayout', () {
    const a = AppLayout.airclone;
    const e = AppLayout.explorer;

    void check(
      String what,
      ResolvedLayout Function() resolve,
      AppLayout layout,
      LayoutReason reason,
    ) => test('$what -> ${layout.name}, ${reason.name}', () {
      expect(resolve(), (layout: layout, reason: reason));
    });

    for (final form in DeviceForm.values) {
      check(
        'nothing saved on ${form.name}',
        () => _resolve(null, form: form),
        a,
        LayoutReason.nothingSaved,
      );
      check(
        'airclone saved on ${form.name}, nothing experimental',
        () => _resolve('airclone', form: form, experimental: false),
        a,
        LayoutReason.chosen,
      );
    }

    for (final name in ['', 'Explorer', 'someday']) {
      check(
        'unknown name "$name"',
        () => _resolve(name),
        a,
        LayoutReason.unknownName,
      );
    }

    for (final form in DeviceForm.values) {
      check(
        'unfinished on ${form.name}, experimental shown',
        () => _resolve('explorer', form: form, statusOn: _unfinished),
        e,
        LayoutReason.chosen,
      );
      check(
        'unfinished on ${form.name}, experimental hidden',
        () => _resolve(
          'explorer',
          form: form,
          experimental: false,
          statusOn: _unfinished,
        ),
        a,
        LayoutReason.experimentalHidden,
      );
      for (final experimental in [false, true]) {
        check(
          'finished on ${form.name}, experimental $experimental',
          () => _resolve(
            'explorer',
            form: form,
            experimental: experimental,
            statusOn: (_, _) => LayoutStatus.confirmed,
          ),
          e,
          LayoutReason.chosen,
        );
        check(
          'not in the build, on ${form.name}, experimental $experimental',
          () => _resolve(
            'explorer',
            form: form,
            experimental: experimental,
            statusOn: (_, _) => LayoutStatus.unsupported,
          ),
          a,
          LayoutReason.unsupportedOnForm,
        );
      }
    }
  });

  group('upgrade from existing preferences', () {
    final installs = <String, Map<String, Object>>{
      'nothing saved': {},
      for (final s in Skin.values) 'skin ${s.name}': {'skin': s.name},
      'a skin this version does not know': {'skin': 'someday'},
      'other settings only': {'advanced_mode': true, 'pane_split_ratio': 0.3},
      'an unknown layout': {'skin': 'macos', 'layout_desktop': 'someday'},
      'an unknown and an unsuitable remembered skin': {
        'skin_explorer': 'gnome',
        'layout_web': 'explorer',
      },
      'values of the wrong type': {'layout_desktop': 3, 'skin_explorer': true},
    };
    installs.forEach((what, prefs) {
      test('$what: same skin, Airclone, and starting writes nothing', () async {
        SharedPreferences.setMockInitialValues(prefs);
        // What the app shows without any of this.
        final before = ProviderContainer();
        addTearDown(before.dispose);
        before.read(skinProvider);
        await _settle();

        final c = await _start();
        expect(
          _resolve(c.read(savedLayoutsProvider)[DeviceForm.desktop]).layout,
          AppLayout.airclone,
        );
        expect(_skinShown(c), before.read(skinProvider));
        expect(c.read(skinProvider), before.read(skinProvider));
        expect(
          c.read(layoutSkinProvider(AppLayout.explorer)),
          AppLayout.explorer.defaultSkin,
        );
        expect(await _stored(), prefs);
      });
    });
  });

  group('saved layouts', () {
    test('are kept per device form, across restarts', () async {
      final c = await _start();
      await c
          .read(savedLayoutsProvider.notifier)
          .set(DeviceForm.desktop, AppLayout.explorer);
      await c
          .read(savedLayoutsProvider.notifier)
          .set(DeviceForm.tablet, AppLayout.airclone);
      expect(await _stored(), {
        'layout_desktop': 'explorer',
        'layout_tablet': 'airclone',
      });

      final again = await _start();
      expect(again.read(savedLayoutsProvider), {
        DeviceForm.desktop: 'explorer',
        DeviceForm.tablet: 'airclone',
      });
    });

    test('one unreadable value does not lose the others', () async {
      SharedPreferences.setMockInitialValues({
        'layout_desktop': 3,
        'layout_web': 'explorer',
      });
      final c = await _start();
      expect(c.read(savedLayoutsProvider), {DeviceForm.web: 'explorer'});
    });

    test('an unknown name survives a choice made on another form', () async {
      SharedPreferences.setMockInitialValues({'layout_desktop': 'someday'});
      final c = await _start();
      await c
          .read(savedLayoutsProvider.notifier)
          .set(DeviceForm.web, AppLayout.explorer);
      expect(c.read(savedLayoutsProvider)[DeviceForm.desktop], 'someday');
      expect((await _stored())['layout_desktop'], 'someday');
    });

    test('a choice made while loading beats the stored one', () async {
      SharedPreferences.setMockInitialValues({
        'layout_desktop': 'airclone',
        'layout_web': 'explorer',
      });
      // Already loaded, as it is after main(): only then does the load finish
      // before the write, and hand back the older name.
      await SharedPreferences.getInstance();
      final c = ProviderContainer();
      addTearDown(c.dispose);
      // Reading the notifier starts the load; this set does not wait for it.
      final done = c
          .read(savedLayoutsProvider.notifier)
          .set(DeviceForm.desktop, AppLayout.explorer);
      await done;
      await _settle();
      expect(c.read(savedLayoutsProvider), {
        DeviceForm.desktop: 'explorer',
        // ...and the forms it did not touch still load.
        DeviceForm.web: 'explorer',
      });
      expect((await _stored())['layout_desktop'], 'explorer');
    });
  });

  group('skin per layout', () {
    for (final skin in [null, ...Skin.values]) {
      test(
        'Explorer and back restores ${skin?.name ?? 'an unset'} skin',
        () async {
          final prefs = {if (skin != null) 'skin': skin.name};
          SharedPreferences.setMockInitialValues(prefs);
          final c = await _start();
          final before = _skinShown(c);
          final layouts = c.read(savedLayoutsProvider.notifier);

          await layouts.set(DeviceForm.desktop, AppLayout.explorer);
          expect(_skinShown(c), Skin.windows);
          await layouts.set(DeviceForm.desktop, AppLayout.airclone);
          expect(_skinShown(c), before);
          // The skin key is as it was, absent included.
          expect((await _stored())..remove('layout_desktop'), prefs);
        },
      );
    }

    test('each layout stores its own choice', () async {
      final c = await _start();
      final skins = c.read(layoutSkinsProvider.notifier);
      await skins.set(AppLayout.airclone, Skin.gnome);
      await skins.set(AppLayout.explorer, Skin.windows);
      expect(c.read(skinProvider), Skin.gnome);
      expect(await _stored(), {'skin': 'gnome', 'skin_explorer': 'windows'});

      final again = await _start();
      expect(again.read(layoutSkinProvider(AppLayout.airclone)), Skin.gnome);
      expect(again.read(layoutSkinsProvider), {
        AppLayout.explorer: Skin.windows,
      });
    });

    test('the skin key is Airclone\'s only', () async {
      final c = await _start();
      await c.read(savedSkinProvider.notifier).set(Skin.macos);
      expect(c.read(layoutSkinProvider(AppLayout.airclone)), Skin.macos);
      expect(c.read(layoutSkinProvider(AppLayout.explorer)), Skin.windows);
    });

    test('a skin the layout does not offer is ignored', () async {
      final c = await _start();
      await c
          .read(layoutSkinsProvider.notifier)
          .set(AppLayout.explorer, Skin.macos);
      expect(c.read(layoutSkinProvider(AppLayout.explorer)), Skin.windows);
      expect(await _stored(), isEmpty);
    });
  });
}
