import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/skin.dart';
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _roomy = Size(1280, 800);

ResolvedLayout _resolve(
  String? saved, {
  DeviceForm form = DeviceForm.desktop,
  Size window = _roomy,
  bool experimental = true,
  AppLayout? current,
}) => resolveLayout(
  savedName: saved,
  form: form,
  window: window,
  showExperimental: experimental,
  current: current,
);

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

/// The skin on screen on a roomy desktop.
Skin _skinShown(ProviderContainer c) => c.read(
  layoutSkinProvider(
    _resolve(c.read(savedLayoutsProvider)[DeviceForm.desktop]).skinLayout,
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
      expect(a.minWindow, isNull);
      expect(a.status.values.toSet(), {LayoutStatus.confirmed});
      expect(a.skins, Skin.values);
      expect(a.defaultSkin, Skin.forHost());
    });

    test('Explorer is confirmed nowhere yet', () {
      const e = AppLayout.explorer;
      expect(e.skins, [Skin.windows]);
      expect(e.defaultSkin, Skin.windows);
      expect(e.minWindow, const Size(700, 470));
      expect(e.status, {
        DeviceForm.desktop: LayoutStatus.experimental,
        DeviceForm.tablet: LayoutStatus.experimental,
        DeviceForm.phone: LayoutStatus.unsupported,
        DeviceForm.tv: LayoutStatus.unsupported,
        DeviceForm.web: LayoutStatus.experimental,
      });
    });

    test('stored names are fixed', () {
      expect(AppLayout.values.map((l) => l.name), ['airclone', 'explorer']);
      expect(DeviceForm.values.map((f) => f.name), [
        'desktop',
        'tablet',
        'phone',
        'tv',
        'web',
      ]);
    });
  });

  group('pickers', () {
    const both = [AppLayout.airclone, AppLayout.explorer];
    const only = [AppLayout.airclone];
    const withExperimental = {
      DeviceForm.desktop: both,
      DeviceForm.tablet: both,
      DeviceForm.phone: only,
      DeviceForm.tv: only,
      DeviceForm.web: both,
    };
    for (final form in DeviceForm.values) {
      test('availableLayouts on ${form.name}', () {
        expect(availableLayouts(form, showExperimental: false), only);
        expect(
          availableLayouts(form, showExperimental: true),
          withExperimental[form],
        );
      });
    }

    test('skinsFor', () {
      expect(skinsFor(AppLayout.airclone), Skin.values);
      expect(skinsFor(AppLayout.explorer), [Skin.windows]);
    });
  });

  group('resolveLayout', () {
    const a = AppLayout.airclone;
    const e = AppLayout.explorer;

    void check(
      String what,
      ResolvedLayout Function() resolve,
      AppLayout layout,
      LayoutReason reason, {
      AppLayout? skinLayout,
    }) => test('$what -> ${layout.name}, ${reason.name}', () {
      expect(resolve(), (
        layout: layout,
        skinLayout: skinLayout ?? layout,
        reason: reason,
      ));
    });

    for (final form in DeviceForm.values) {
      check(
        'nothing saved on ${form.name}',
        () => _resolve(null, form: form),
        a,
        LayoutReason.nothingSaved,
      );
      check(
        'airclone saved on ${form.name}, tiny window, nothing experimental',
        () => _resolve(
          'airclone',
          form: form,
          window: const Size(200, 200),
          experimental: false,
        ),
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

    for (final form in [
      DeviceForm.desktop,
      DeviceForm.tablet,
      DeviceForm.web,
    ]) {
      check(
        'explorer on ${form.name}, experimental shown',
        () => _resolve('explorer', form: form),
        e,
        LayoutReason.chosen,
      );
      check(
        'explorer on ${form.name}, experimental hidden',
        () => _resolve('explorer', form: form, experimental: false),
        a,
        LayoutReason.experimentalHidden,
      );
    }
    for (final form in [DeviceForm.phone, DeviceForm.tv]) {
      for (final experimental in [true, false]) {
        check(
          'explorer on ${form.name}, experimental $experimental',
          () => _resolve('explorer', form: form, experimental: experimental),
          a,
          LayoutReason.unsupportedOnForm,
        );
      }
    }

    // (window, layout on screen, explorer shown?)
    const sizes = <(Size, AppLayout?, bool)>[
      // First frame, or just picked: the plain minimum, inclusive.
      (Size(700, 470), null, true),
      (Size(699.9, 470), null, false),
      (Size(700, 469.9), null, false),
      // On screen already: stays down to the minimum.
      (Size(700, 470), e, true),
      (Size(699, 800), e, false),
      (Size(1280, 469), e, false),
      // Gave way: returns only past the margin, in both directions.
      (Size(700, 800), a, false),
      (Size(723.9, 800), a, false),
      (Size(1280, 493.9), a, false),
      (Size(724, 494), a, true),
      // No area is not a measurement: keep what is on screen.
      (Size.zero, e, true),
      (Size(1280, 0), e, true),
      (Size.zero, a, false),
      (Size.zero, null, false),
    ];
    for (final (window, current, shown) in sizes) {
      check(
        'explorer at $window while ${current?.name ?? 'nothing'} is shown',
        () => _resolve('explorer', window: window, current: current),
        shown ? e : a,
        shown ? LayoutReason.chosen : LayoutReason.windowTooSmall,
        // The colours never follow the window.
        skinLayout: e,
      );
    }

    test('an edge trembling around the minimum swaps only once', () {
      AppLayout? current;
      final seen = <AppLayout>[];
      for (final width in [760, 701, 699, 701, 698, 710, 699, 723, 740, 701]) {
        final next = _resolve(
          'explorer',
          window: Size(width.toDouble(), 800),
          current: current,
        ).layout;
        if (next != current) seen.add(next);
        current = next;
      }
      expect(seen, [e, a, e]);
    });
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

    test('a pick through today\'s Skin setting is Airclone\'s skin', () async {
      final c = await _start();
      await c.read(skinProvider.notifier).set(Skin.macos);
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
