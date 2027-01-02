/// The 1.5.0 migration from the retired Airclone look: who is asked, what is
/// rewritten, and that the fallback works on every device form.
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/arranged_layout.dart';
import 'package:airclone/src/state/build_flavor.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/look_intro.dart';
import 'package:airclone/src/state/look_preview.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/explorer/explorer_shell.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone/src/ui/layout_kit/sides.dart';
import 'package:airclone/src/ui/layout_kit/sides_fit.dart';
import 'package:airclone/src/ui/with_console.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

class _Form extends DeviceFormController {
  _Form(this.form);
  final DeviceForm form;
  @override
  DeviceForm build() => form;
}

Future<SharedPreferences> _prefs([Map<String, Object> values = const {}]) {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

ProviderContainer _app(
  SharedPreferences prefs,
  LookStart start, {
  DeviceForm form = DeviceForm.desktop,
  LookSystem system = LookSystem.windows,
}) {
  final c = ProviderContainer(
    overrides: [
      layoutPreferencesProvider.overrideWithValue(prefs),
      lookStartProvider.overrideWithValue(start),
      deviceFormProvider.overrideWith(() => _Form(form)),
      lookSystemProvider.overrideWithValue(system),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('lookIntroAsk', () {
    test('old look is asked once; stored styles never; new installs once', () {
      expect(
        lookIntroAsk(savedLayout: 'airclone', isNew: false, seen: 0),
        LookIntroAsk.oldLookGone,
      );
      expect(
        lookIntroAsk(savedLayout: 'airclone', isNew: false, seen: 1),
        LookIntroAsk.oldLookGone,
      );
      expect(
        lookIntroAsk(savedLayout: 'airclone', isNew: false, seen: 2),
        LookIntroAsk.none,
      );
      expect(
        lookIntroAsk(savedLayout: null, isNew: false, seen: 0),
        LookIntroAsk.oldLookGone,
      );
      expect(
        lookIntroAsk(savedLayout: null, isNew: false, seen: 1),
        LookIntroAsk.oldLookGone,
      );
      expect(
        lookIntroAsk(savedLayout: null, isNew: false, seen: 2),
        LookIntroAsk.none,
      );
      expect(
        lookIntroAsk(savedLayout: null, isNew: true, seen: 0),
        LookIntroAsk.newInstall,
      );
      expect(
        lookIntroAsk(savedLayout: null, isNew: true, seen: 1),
        LookIntroAsk.none,
      );
      for (final layout in ['explorer', 'mac', 'linux']) {
        for (final isNew in [true, false]) {
          for (final seen in [0, 1, 2]) {
            expect(
              lookIntroAsk(savedLayout: layout, isNew: isNew, seen: seen),
              LookIntroAsk.none,
              reason: '$layout $isNew $seen',
            );
          }
        }
      }
      expect(
        lookIntroAsk(savedLayout: 'later', isNew: false, seen: 0),
        LookIntroAsk.none,
      );
    });
  });

  group('migration of stored preferences', () {
    test(
      'rewrites every stored airclone layout to explorer and keeps the rest',
      () async {
        final values = <String, Object>{
          for (final form in DeviceForm.values)
            'layout_${form.name}': form == DeviceForm.tablet
                ? 'mac'
                : form == DeviceForm.phone
                ? 'linux'
                : 'airclone',
        };
        final prefs = await _prefs(values);
        await migrateOldLookPreferences(prefs);
        for (final form in DeviceForm.values) {
          final rewritten =
              form != DeviceForm.tablet && form != DeviceForm.phone;
          expect(
            prefs.getString('layout_${form.name}'),
            form == DeviceForm.tablet
                ? 'mac'
                : form == DeviceForm.phone
                ? 'linux'
                : 'explorer',
            reason: form.name,
          );
          expect(
            prefs.getBool(kLookOldGoneKey(form)),
            rewritten ? true : isNull,
            reason: form.name,
          );
        }
        // 1.4.x knows explorer.
        expect(prefs.getString('layout_desktop'), 'explorer');
      },
    );

    test(
      'copies the old session to explorer only where nothing is there',
      () async {
        final prefs = await _prefs({
          'airclone_sidebar': false,
          'airclone_details': true,
          'airclone_preview': true,
          'airclone_path_bar': false,
          'airclone_status_bar': false,
          'airclone_nav_width': 320.5,
          'airclone_details_width': 360.5,
          'airclone_tabs': '[]',
          'explorer_details': false,
          'explorer_nav_width': 200.0,
        });
        await migrateOldLookPreferences(prefs);
        expect(prefs.getBool('explorer_sidebar'), isFalse);
        expect(prefs.getBool('explorer_nav'), isFalse);
        // An Explorer choice already there is not overwritten.
        expect(prefs.getBool('explorer_details'), isFalse);
        expect(prefs.getBool('explorer_preview'), isTrue);
        expect(prefs.getBool('explorer_path_bar'), isFalse);
        expect(prefs.getBool('explorer_status_bar'), isFalse);
        expect(prefs.getDouble('explorer_details_width'), 360.5);
        expect(prefs.getDouble('explorer_nav_width'), 200.0);
        expect(prefs.getString('explorer_tabs'), '[]');
        // The old keys stay for going back to 1.4.x.
        expect(prefs.getBool('airclone_sidebar'), isFalse);
        expect(prefs.getBool('airclone_details'), isTrue);
        expect(prefs.getDouble('airclone_nav_width'), 320.5);
      },
    );

    test('an airclone value of another type does not crash', () async {
      final prefs = await _prefs({
        'layout_desktop': 'airclone',
        'airclone_sidebar': 7,
      });
      await migrateOldLookPreferences(prefs);
      expect(prefs.getString('layout_desktop'), 'explorer');
      expect(prefs.getBool(kLookOldGoneKey(DeviceForm.desktop)), isTrue);
      expect(prefs.getInt('airclone_sidebar'), 7);
      expect(prefs.getInt('explorer_sidebar'), 7);
    });
  });

  group('starting normally and asking once', () {
    test(
      'stored airclone on every form starts in Windows Style and asks the old-look page',
      () async {
        for (final form in DeviceForm.values) {
          final prefs = await _prefs({'layout_${form.name}': 'airclone'});
          final start = readLookStart(prefs, remoteExists: () => false)!;
          expect(start.layoutFor(form), 'airclone');
          await migrateOldLookPreferences(prefs);
          final c = _app(prefs, start, form: form);
          expect(c.read(lookIntroAskProvider), LookIntroAsk.oldLookGone);
          expect(c.read(lookIntroProvider), isTrue, reason: form.name);
          expect(c.read(chosenLayoutProvider), AppLayout.explorer);
          expect(c.read(currentLookProvider).skin, Skin.windows);
          expect(
            c.read(offeredLooksProvider).map((r) => r.name),
            isNot(contains('Airclone')),
          );
        }
      },
    );

    test(
      'old stored airclone: close the page, restart, never asked again',
      () async {
        final prefs = await _prefs({
          'layout_desktop': 'airclone',
          'airclone_sidebar': false,
          'airclone_nav_width': 310.0,
        });
        final start = readLookStart(prefs, remoteExists: () => false)!;
        await migrateOldLookPreferences(prefs);
        expect(prefs.getString('layout_desktop'), 'explorer');
        expect(prefs.getBool('explorer_nav'), isFalse);

        final c = _app(prefs, start);
        expect(c.read(lookIntroAskProvider), LookIntroAsk.oldLookGone);
        expect(c.read(lookIntroProvider), isTrue);
        // As showLookIntro does when the page is closed without a choice.
        await c
            .read(lookPreviewProvider.notifier)
            .use(c.read(newUserLookProvider)!);
        await c.read(lookIntroProvider.notifier).answered();
        expect(prefs.get(kLookSeenKey), kOldLookGoneRevision);
        expect(prefs.getBool(kLookOldGoneKey(DeviceForm.desktop)), isNull);

        // Restart.
        final after = await _prefs({
          for (final k in prefs.getKeys()) k: prefs.get(k)!,
        });
        final start2 = readLookStart(after, remoteExists: () => false)!;
        final c2 = _app(after, start2);
        expect(c2.read(lookIntroAskProvider), LookIntroAsk.none);
        expect(c2.read(lookIntroProvider), isFalse);
        expect(c2.read(chosenLayoutProvider), AppLayout.explorer);
      },
    );

    test(
      'rewritten but unanswered: second start still asks, then third does not',
      () async {
        final prefs = await _prefs({'layout_desktop': 'airclone'});
        final start1 = readLookStart(prefs, remoteExists: () => false)!;
        await migrateOldLookPreferences(prefs);
        expect(prefs.getString('layout_desktop'), 'explorer');
        expect(prefs.getBool(kLookOldGoneKey(DeviceForm.desktop)), isTrue);
        final c1 = _app(prefs, start1);
        expect(c1.read(lookIntroAskProvider), LookIntroAsk.oldLookGone);
        expect(c1.read(lookIntroProvider), isTrue);
        // App ends before the page is answered; the next start still asks.
        final start2 = readLookStart(prefs, remoteExists: () => false)!;
        expect(start2.oldGoneForms, contains(DeviceForm.desktop));
        final c2 = _app(prefs, start2);
        expect(c2.read(lookIntroAskProvider), LookIntroAsk.oldLookGone);
        expect(c2.read(lookIntroProvider), isTrue);
        await c2
            .read(lookPreviewProvider.notifier)
            .use(c2.read(newUserLookProvider)!);
        await c2.read(lookIntroProvider.notifier).answered();
        expect(prefs.getBool(kLookOldGoneKey(DeviceForm.desktop)), isNull);
        final start3 = readLookStart(prefs, remoteExists: () => false)!;
        final c3 = _app(prefs, start3);
        expect(c3.read(lookIntroAskProvider), LookIntroAsk.none);
        expect(c3.read(lookIntroProvider), isFalse);
      },
    );

    test(
      'folded phone answered, the unfolded tablet follows the answer',
      () async {
        final prefs = await _prefs({
          'layout_phone': 'airclone',
          'layout_tablet': 'airclone',
        });
        final start1 = readLookStart(prefs, remoteExists: () => false)!;
        await migrateOldLookPreferences(prefs);
        expect(prefs.getString('layout_phone'), 'explorer');
        expect(prefs.getString('layout_tablet'), 'explorer');
        expect(prefs.getBool(kLookOldGoneKey(DeviceForm.phone)), isTrue);
        expect(prefs.getBool(kLookOldGoneKey(DeviceForm.tablet)), isTrue);
        final phone = _app(prefs, start1, form: DeviceForm.phone);
        expect(phone.read(lookIntroAskProvider), LookIntroAsk.oldLookGone);
        expect(phone.read(lookIntroProvider), isTrue);
        await phone
            .read(lookPreviewProvider.notifier)
            .use(phone.read(newUserLookProvider)!);
        await phone.read(lookIntroProvider.notifier).answered();
        expect(prefs.getBool(kLookOldGoneKey(DeviceForm.phone)), isNull);
        expect(prefs.getBool(kLookOldGoneKey(DeviceForm.tablet)), isNull);

        final start2 = readLookStart(prefs, remoteExists: () => false)!;
        final tablet = _app(prefs, start2, form: DeviceForm.tablet);
        expect(tablet.read(lookIntroAskProvider), LookIntroAsk.none);
        expect(tablet.read(lookIntroProvider), isFalse);
      },
    );

    test(
      'only one form stored airclone: its folded partner follows it too',
      () async {
        final prefs = await _prefs({'layout_phone': 'airclone'});
        final start = readLookStart(prefs, remoteExists: () => false)!;
        await migrateOldLookPreferences(prefs);
        final tablet = _app(prefs, start, form: DeviceForm.tablet);
        expect(tablet.read(lookIntroAskProvider), LookIntroAsk.oldLookGone);
        await tablet
            .read(lookPreviewProvider.notifier)
            .use(tablet.read(newUserLookProvider)!);
        await tablet.read(lookIntroProvider.notifier).answered();
        final start2 = readLookStart(prefs, remoteExists: () => false)!;
        final phone = _app(prefs, start2, form: DeviceForm.phone);
        expect(phone.read(lookIntroAskProvider), LookIntroAsk.none);
        expect(phone.read(lookIntroProvider), isFalse);
      },
    );

    test('readLookStart neither rewrites nor uses up the question', () async {
      final prefs = await _prefs({'layout_desktop': 'airclone'});
      final start = readLookStart(prefs, remoteExists: () => false)!;
      expect(prefs.getString('layout_desktop'), 'airclone');
      expect(prefs.getBool(kLookOldGoneKey(DeviceForm.desktop)), isNull);
      expect(start.oldGoneForms, isEmpty);
      expect(start.layoutFor(DeviceForm.desktop), 'airclone');
    });

    test('lookIntroAsk treats the marker like the old value', () {
      expect(
        lookIntroAsk(
          savedLayout: 'explorer',
          isNew: false,
          seen: 0,
          oldLookGone: true,
        ),
        LookIntroAsk.oldLookGone,
      );
      expect(
        lookIntroAsk(
          savedLayout: 'explorer',
          isNew: false,
          seen: 1,
          oldLookGone: true,
        ),
        LookIntroAsk.oldLookGone,
      );
      expect(
        lookIntroAsk(
          savedLayout: 'explorer',
          isNew: false,
          seen: 2,
          oldLookGone: true,
        ),
        LookIntroAsk.none,
      );
    });

    test(
      'nothing stored but not new: asked with the sentence once, then stays quiet',
      () async {
        final prefs = await _prefs({'advanced_mode': true});
        final start = readLookStart(prefs, remoteExists: () => false)!;
        expect(start.isNew, isFalse);
        await migrateOldLookPreferences(prefs);
        final c = _app(prefs, start);
        expect(c.read(lookIntroAskProvider), LookIntroAsk.oldLookGone);
        expect(c.read(lookIntroProvider), isTrue);
        await c
            .read(lookPreviewProvider.notifier)
            .use(c.read(newUserLookProvider)!);
        await c.read(lookIntroProvider.notifier).answered();
        expect(prefs.getString('layout_desktop'), 'explorer');
        expect(prefs.get(kLookSeenKey), kOldLookGoneRevision);

        final start2 = readLookStart(prefs, remoteExists: () => false)!;
        final c2 = _app(prefs, start2);
        expect(c2.read(lookIntroAskProvider), LookIntroAsk.none);
        expect(c2.read(lookIntroProvider), isFalse);
      },
    );

    test(
      'new install: normal page once without the old-look revision',
      () async {
        for (final form in DeviceForm.values) {
          final prefs = await _prefs();
          final start = readLookStart(prefs, remoteExists: () => false)!;
          expect(start.isNew, isTrue);
          await migrateOldLookPreferences(prefs);
          final c = _app(prefs, start, form: form);
          expect(
            c.read(lookIntroAskProvider),
            LookIntroAsk.newInstall,
            reason: form.name,
          );
          expect(c.read(lookIntroProvider), isTrue, reason: form.name);
          await c
              .read(lookPreviewProvider.notifier)
              .use(c.read(newUserLookProvider)!);
          await c.read(lookIntroProvider.notifier).answered();
          expect(prefs.get(kLookSeenKey), kLookSeenRevision);
          expect(prefs.getString('layout_${form.name}'), 'explorer');
          final start2 = readLookStart(prefs, remoteExists: () => false)!;
          final c2 = _app(prefs, start2, form: form);
          expect(c2.read(lookIntroAskProvider), LookIntroAsk.none);
          expect(c2.read(lookIntroProvider), isFalse, reason: form.name);
        }
      },
    );

    test(
      'stored explorer, mac and linux are never asked, even with seen 0',
      () async {
        for (final layout in ['explorer', 'mac', 'linux']) {
          final prefs = await _prefs({'layout_desktop': layout});
          final start = readLookStart(prefs, remoteExists: () => false)!;
          expect(start.isNew, isFalse);
          final c = _app(prefs, start);
          expect(
            c.read(lookIntroAskProvider),
            LookIntroAsk.none,
            reason: layout,
          );
          expect(c.read(lookIntroProvider), isFalse, reason: layout);
        }
      },
    );
  });

  group('fallback on every device form', () {
    test(
      'resolveLayout falls back to Windows Style for nothing, airclone and unknown',
      () {
        for (final form in DeviceForm.values) {
          for (final saved in [null, 'airclone', 'someday', '']) {
            final r = resolveLayout(
              savedName: saved,
              form: form,
              showExperimental: true,
            );
            expect(r.layout, AppLayout.explorer, reason: '$saved $form');
          }
          for (final layout in [
            AppLayout.explorer,
            AppLayout.mac,
            AppLayout.linux,
          ]) {
            if (layout == AppLayout.mac && !kMacLayoutInBuild) continue;
            final r = resolveLayout(
              savedName: layout.name,
              form: form,
              showExperimental: true,
            );
            expect(r.layout, layout, reason: '${layout.name} $form');
          }
        }
      },
    );
  });

  testWidgets('first start arranges Explorer and runs its enter', (t) async {
    final shell = await pumpShell(
      t,
      prefs: const {'layout_desktop': 'explorer'},
    );
    expect(find.byType(ExplorerShell), findsOneWidget);
    expect(shell.container.read(arrangedLayoutReadyProvider), isTrue);
    expect(shell.container.read(windowTabsProvider).enabled, isTrue);
  }, variant: shellPlatform);

  testWidgets(
    'the old-look page says the older look is gone and closing answers it',
    (t) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('airclone/window'),
            (call) async => call.method == 'startedHidden' ? false : null,
          );
      await pumpApp(
        t,
        prefs: const {'layout_desktop': 'airclone'},
        overrides: [
          lookStartProvider.overrideWithValue(
            const LookStart(
              isNew: false,
              seen: 1,
              layouts: {DeviceForm.desktop: 'airclone'},
            ),
          ),
          lookSystemProvider.overrideWithValue(LookSystem.windows),
          deviceFormProvider.overrideWith(() => _Form(DeviceForm.desktop)),
        ],
      );
      await t.pumpAndSettle();
      expect(find.text('Choose how Airclone looks'), findsOneWidget);
      expect(
        find.textContaining('The older Airclone look is gone.'),
        findsOneWidget,
      );
      await t.tap(find.byTooltip('Close without changing anything'));
      await t.pumpAndSettle();
      expect(
        find.textContaining('The older Airclone look is gone.'),
        findsNothing,
      );
    },
    variant: shellPlatform,
  );

  testWidgets('the new-install page has no older-look sentence', (t) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('airclone/window'),
          (call) async => call.method == 'startedHidden' ? false : null,
        );
    await pumpApp(
      t,
      prefs: const {},
      overrides: [
        lookStartProvider.overrideWithValue(
          const LookStart(isNew: true, seen: 0),
        ),
        lookSystemProvider.overrideWithValue(LookSystem.windows),
        deviceFormProvider.overrideWith(() => _Form(DeviceForm.desktop)),
      ],
    );
    await t.pumpAndSettle();
    expect(find.text('Choose how Airclone looks'), findsOneWidget);
    expect(
      find.textContaining('The older Airclone look is gone.'),
      findsNothing,
    );
  }, variant: shellPlatform);

  group('split orientation', () {
    test('a stored choice survives and is read at start', () async {
      final prefs = await _prefs({'pane_split_orientation': 'stacked'});
      final c = ProviderContainer(
        overrides: [layoutPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(c.dispose);
      expect(
        c.read(paneSplitOrientationProvider),
        PaneSplitOrientation.stacked,
      );
      await c
          .read(paneSplitOrientationProvider.notifier)
          .set(PaneSplitOrientation.sideBySide);
      final again = ProviderContainer(
        overrides: [layoutPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(again.dispose);
      expect(
        again.read(paneSplitOrientationProvider),
        PaneSplitOrientation.sideBySide,
      );
    });

    for (final layout in ['explorer', 'mac', 'linux']) {
      testWidgets('$layout honors the stored split orientation', (t) async {
        if (layout == 'mac' && !kMacLayoutInBuild) return;
        final shell = await pumpShell(
          t,
          prefs: {
            'layout_desktop': layout,
            'pane_split_orientation': 'sideBySide',
          },
        );
        expect(
          shell.container.read(paneSplitOrientationProvider),
          PaneSplitOrientation.sideBySide,
        );
        shell.set(singlePaneProvider, false);
        await t.pumpAndSettle();
        final sides = find.byType(WithConsole);
        expect(sides, findsNWidgets(2), reason: layout);
        SidesFit? fit() => KitSideScope.of(t.element(sides.first));
        expect(fit(), SidesFit.beside, reason: layout);

        await shell.container
            .read(paneSplitOrientationProvider.notifier)
            .set(PaneSplitOrientation.stacked);
        await t.pumpAndSettle();
        expect(fit(), SidesFit.stacked, reason: layout);
      }, variant: shellPlatform);
    }
  });
}
