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
    LayoutStatus.experimental;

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
      expect(AppLayout.values.map((l) => l.name), ['explorer', 'mac', 'linux']);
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
    const e = AppLayout.explorer;
    const m = AppLayout.mac;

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
        e,
        LayoutReason.nothingSaved,
      );
      check(
        'the old Airclone look saved on ${form.name}, nothing experimental',
        () => _resolve('airclone', form: form, experimental: false),
        e,
        LayoutReason.unknownName,
      );
    }

    for (final name in ['', 'Explorer', 'someday']) {
      check(
        'unknown name "$name"',
        () => _resolve(name),
        e,
        LayoutReason.unknownName,
      );
    }

    for (final form in DeviceForm.values) {
      check(
        'unfinished on ${form.name}, experimental shown',
        () => _resolve('mac', form: form, statusOn: _unfinished),
        m,
        LayoutReason.chosen,
      );
      check(
        'unfinished on ${form.name}, experimental hidden',
        () => _resolve(
          'mac',
          form: form,
          experimental: false,
          statusOn: _unfinished,
        ),
        e,
        LayoutReason.experimentalHidden,
      );
      for (final experimental in [false, true]) {
        check(
          'finished on ${form.name}, experimental $experimental',
          () => _resolve(
            'mac',
            form: form,
            experimental: experimental,
            statusOn: (_, _) => LayoutStatus.confirmed,
          ),
          m,
          LayoutReason.chosen,
        );
        check(
          'not in the build, on ${form.name}, experimental $experimental',
          () => _resolve(
            'mac',
            form: form,
            experimental: experimental,
            statusOn: (_, _) => LayoutStatus.unsupported,
          ),
          e,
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
      test('$what: Explorer, and starting writes nothing', () async {
        SharedPreferences.setMockInitialValues(prefs);

        final c = await _start();
        expect(
          _resolve(c.read(savedLayoutsProvider)[DeviceForm.desktop]).layout,
          AppLayout.explorer,
        );
        expect(_skinShown(c), AppLayout.explorer.defaultSkin);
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
          .set(DeviceForm.tablet, AppLayout.linux);
      expect(await _stored(), {
        'layout_desktop': 'explorer',
        'layout_tablet': 'linux',
      });

      final again = await _start();
      expect(again.read(savedLayoutsProvider), {
        DeviceForm.desktop: 'explorer',
        DeviceForm.tablet: 'linux',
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
        'layout_desktop': 'linux',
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
    test(
      'each layout wears its own skin, whatever an older skin key says',
      () async {
        for (final skin in [null, ...Skin.values]) {
          final prefs = {if (skin != null) 'skin': skin.name};
          SharedPreferences.setMockInitialValues(prefs);
          final c = await _start();
          for (final layout in AppLayout.values) {
            expect(
              c.read(layoutSkinProvider(layout)),
              layout.defaultSkin,
              reason: '$layout with ${skin?.name}',
            );
          }
        }
      },
    );

    test('a skin the layout does not offer is ignored', () async {
      final c = await _start();
      for (final layout in AppLayout.values) {
        final wrong = Skin.values.firstWhere((s) => !layout.skins.contains(s));
        await c.read(layoutSkinsProvider.notifier).set(layout, wrong);
        expect(c.read(layoutSkinProvider(layout)), layout.defaultSkin);
      }
      expect(await _stored(), isEmpty);
    });
  });
}
