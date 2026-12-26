/// The page "Choose how Airclone looks" over the real app.
library;

import 'dart:convert';

import 'package:airclone/src/state/android_native.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/build_flavor.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/host_platform.dart';
import 'package:airclone/src/state/look_intro.dart';
import 'package:airclone/src/state/look_preview.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/explorer/explorer_shell.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/linux/linux_message.dart';
import 'package:airclone/src/ui/linux/linux_shell.dart';
import 'package:airclone/src/ui/mac/mac_shell.dart';
import 'package:airclone/src/ui/inspector_panel.dart'
    show inspectorVisibleProvider;
import 'package:airclone/src/ui/look_intro.dart';
import 'package:airclone/src/ui/look_intro_choice.dart';
import 'package:airclone/src/ui/look_intro_preview.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:airclone/src/ui/shell/classic_shell.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'look_intro_test.dart' show allFinished, finishedOnDesktop, futureRows;
import 'support/shell_harness.dart';
import 'support/side_open.dart';

const _new = LookStart(isNew: true, seen: 0);
const _existing = LookStart(isNew: false, seen: 0);
const _experimental = {'show_experimental_layouts': true};

class _Form extends DeviceFormController {
  _Form(this.form);
  final DeviceForm form;
  @override
  DeviceForm build() => form;
  void turnInto(DeviceForm next) => state = next;
}

/// The looks to choose from in this build, in their order. The one for iPhone and
/// iPad from the App Store (`--dart-define=AIRCLONE_IOS_STORE=true`) is without
/// macOS Style. This file is meant to pass with that, with
/// `--dart-define=AIRCLONE_MAS=true` and without either.
const _styles = [
  'Windows Style',
  if (kMacLayoutInBuild) 'macOS Style',
  'Linux Style',
];

/// The app as it starts for [start], with every layout finished.
Future<void> _start(
  WidgetTester tester, {
  LookStart? start = _existing,
  Map<String, Object> prefs = const {},
  DeviceForm form = DeviceForm.desktop,
  Size size = const Size(1280, 800),
  double textScale = 0.5,
  EnginePhase phase = EnginePhase.ready,
  List<Override> overrides = const [],
}) async {
  await pumpApp(
    tester,
    prefs: prefs,
    size: size,
    textScale: textScale,
    phase: phase,
    overrides: [
      lookStartProvider.overrideWithValue(start),
      lookSystemProvider.overrideWithValue(LookSystem.windows),
      deviceFormProvider.overrideWith(() => _Form(form)),
      layoutStatusProvider.overrideWithValue(allFinished),
      ...overrides,
    ],
  );
  await tester.pumpAndSettle();
}

final _page = find.byType(LookIntroPage);

ProviderContainer _app(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(HomeScreen)));

Future<Map<String, Object?>> _stored() async {
  final p = await SharedPreferences.getInstance();
  return storedIn(p);
}

Finder _card(String name) =>
    find.byWidgetPredicate((w) => w is LookLayoutCard && w.row.name == name);

/// The name on the card that is selected. Never more than one is.
String _selected(WidgetTester tester) => tester
    .widgetList<LookLayoutCard>(find.byType(LookLayoutCard))
    .singleWhere((card) => card.selected)
    .row
    .name;

List<String> _offered(WidgetTester tester) => [
  for (final card in tester.widgetList<LookLayoutCard>(
    find.byType(LookLayoutCard),
  ))
    card.row.name,
];

/// As if the styles were not finished on this device yet.
LayoutStatus _unfinished(AppLayout layout, DeviceForm form) =>
    layout == AppLayout.airclone || !layout.isInBuild
    ? allFinished(layout, form)
    : LayoutStatus.experimental;

Future<void> _openFromSettings(WidgetTester tester) async {
  showLookIntro(
    tester.element(find.byType(HomeScreen)),
    LookIntroReason.settings,
  ).ignore();
  await tester.pumpAndSettle();
}

final _use = find.text('Use this look');
final _keep = find.text('Keep what I have now');

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what);
  await tester.tap(what);
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// Everything about the panes that must be as before after only trying a look.
Object _panes(ProviderContainer c) => [
  for (final p in [browserAProvider, browserBProvider]) ...[
    [for (final t in c.read(p.notifier).openTabs) identityHashCode(t)],
    c.read(p).activeTab,
    c.read(p).path,
    c.read(p).viewMode,
  ],
  c.read(singlePaneProvider),
  c.read(activePaneProvider),
];

/// Two panes with several tabs, which window tabs would arrange differently.
Future<ProviderContainer> _openTabs(WidgetTester tester) async {
  final c = _app(tester);
  c.read(singlePaneProvider.notifier).state = false;
  final a = c.read(browserAProvider.notifier);
  final b = c.read(browserBProvider.notifier);
  await a.open(kDrive);
  a.newTab();
  await a.open(kBox);
  await b.open(kBox);
  b.newTab();
  await b.open(kDrive);
  await b.navigateTo('Photos');
  b.newTab();
  await b.open(kDrive);
  c.read(activePaneProvider.notifier).state = 1;
  await tester.pumpAndSettle();
  return c;
}

/// The window's runner, which answers how the app was started.
void _window({required bool hidden}) => TestDefaultBinaryMessengerBinding
    .instance
    .defaultBinaryMessenger
    .setMockMethodCallHandler(
      const MethodChannel('airclone/window'),
      (call) async => call.method == 'startedHidden' ? hidden : null,
    );

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    _window(hidden: false);
  });
  tearDown(() => androidIsTelevision = false);

  group('who sees it', () {
    testWidgets('nobody who has answered, or whose settings cannot be read', (
      tester,
    ) async {
      await _start(tester, start: const LookStart(isNew: false, seen: 1));
      expect(_page, findsNothing);
      await tester.pumpWidget(const SizedBox());
      await _start(tester, start: null);
      expect(_page, findsNothing);
    }, variant: shellPlatform);

    testWidgets('a new user: the suggestion is on, and closing keeps it', (
      tester,
    ) async {
      await _start(tester, start: _new);
      expect(find.text('Choose how Airclone looks'), findsOneWidget);
      expect(find.text('Suggested'), findsOneWidget);
      expect(find.text('What you use now'), findsNothing);
      // The Airclone design is retired.
      expect(_offered(tester), _styles);
      expect(_selected(tester), 'Windows Style');
      expect(find.byType(ExplorerShell), findsOneWidget);
      expect(_use, findsOneWidget);
      expect(_keep, findsNothing);
      // The other two settings of the look are not here.
      expect(find.text('Skin'), findsNothing);
      expect(find.text('Dark'), findsNothing);

      // Also after looking at another one: that was not chosen.
      await _tap(tester, _card('Linux Style'));
      expect(find.byType(LinuxShell), findsOneWidget);
      expect(await _stored(), isEmpty);
      await _tap(tester, find.byTooltip('Close'));
      expect(_page, findsNothing);
      expect(find.byType(ExplorerShell), findsOneWidget);
      expect(await _stored(), {'layout_desktop': 'explorer', kLookSeenKey: 1});
    }, variant: shellPlatform);

    for (final (form, size) in const [
      (DeviceForm.desktop, Size(1280, 800)),
      (DeviceForm.web, Size(1280, 800)),
      (DeviceForm.phone, Size(360, 800)),
      (DeviceForm.tablet, Size(1024, 768)),
      (DeviceForm.tv, Size(960, 540)),
    ]) {
      testWidgets('a new user on a ${form.name} who goes back without '
          'choosing has Windows Style from then on', (tester) async {
        androidIsTelevision = form == DeviceForm.tv;
        await _start(tester, start: _new, form: form, size: size);
        expect(_offered(tester), _styles);
        expect(_selected(tester), 'Windows Style');
        await _tap(tester, _card('Linux Style'));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(_page, findsNothing);
        expect(_app(tester).read(shownLayoutProvider), AppLayout.explorer);
        expect((await _stored())..remove('window_tabs_v1'), {
          'layout_${form.name}': 'explorer',
          kLookSeenKey: 1,
        });
        expect(tester.takeException(), isNull);
      }, variant: shellPlatform);
    }

    testWidgets('a new user who agrees gets the suggestion for good', (
      tester,
    ) async {
      await _start(tester, start: _new);
      await _tap(tester, _use);
      expect(_page, findsNothing);
      expect(find.byType(ExplorerShell), findsOneWidget);
      expect(_app(tester).read(lookPreviewProvider), isNull);
      expect(await _stored(), {'layout_desktop': 'explorer', kLookSeenKey: 1});
    }, variant: shellPlatform);

    testWidgets('an existing user who never chose: the suggestion is on, and '
        'what they have is one press away', (tester) async {
      final prefs = {'themeMode': 'dark'};
      for (final system in const [
        LookSystem.windows,
        LookSystem.macos,
        LookSystem.linux,
      ]) {
        await _start(
          tester,
          prefs: prefs,
          overrides: [lookSystemProvider.overrideWithValue(system)],
        );
        expect(find.text('New: choose how Airclone looks'), findsOneWidget);
        expect(find.text('Suggested'), findsOneWidget);
        expect(
          find.textContaining('Nothing changes until you press Use this look.'),
          findsOneWidget,
        );
        expect(_selected(tester), 'Windows Style');
        // Nothing is stored by showing it.
        expect(await _stored(), prefs);
        if (_keep.evaluate().isNotEmpty) await _tap(tester, _keep);
        if (_page.evaluate().isNotEmpty) {
          await _press(tester, LogicalKeyboardKey.escape);
        }
        expect(_page, findsNothing);
        expect(await _stored(), {...prefs, kLookSeenKey: 1});
        expect(_app(tester).read(currentLookProvider), (
          layout: AppLayout.airclone,
          skin: Skin.forHost(),
        ));
        expect(find.byType(ClassicShell), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    }, variant: shellPlatform);

    testWidgets('someone with the Airclone design sees it, and closing keeps '
        'it', (tester) async {
      for (final prefs in <Map<String, Object>>[
        {'skin': 'airclone'},
        {'skin': 'airclone', 'layout_desktop': 'airclone'},
      ]) {
        await _start(tester, prefs: prefs);
        expect(_offered(tester), [..._styles, 'Airclone']);
        expect(_selected(tester), 'Airclone');
        expect(find.text('What you use now'), findsOneWidget);
        await _tap(tester, find.byTooltip('Close without changing anything'));
        expect(find.byType(ClassicShell), findsOneWidget);
        expect(await _stored(), {...prefs, kLookSeenKey: 1});
        // And it is still there to be found, until they choose another.
        await _openFromSettings(tester);
        expect(_offered(tester), contains('Airclone'));
        await _tap(tester, _card('Linux Style'));
        await _tap(tester, _use);
        await _openFromSettings(tester);
        expect(_offered(tester), _styles);
        await tester.pumpWidget(const SizedBox());
      }
    }, variant: shellPlatform);

    testWidgets('phones and tablets: Windows Style on Android and iOS', (
      tester,
    ) async {
      for (final (system, form) in const [
        (LookSystem.android, DeviceForm.phone),
        (LookSystem.android, DeviceForm.tablet),
        (LookSystem.ios, DeviceForm.phone),
        (LookSystem.ios, DeviceForm.tablet),
      ]) {
        await _pumpPage(
          tester,
          form: form,
          size: const Size(800, 1200),
          textScale: 0.5,
          system: system,
        );
        expect(_selected(tester), 'Windows Style', reason: '$system $form');
        expect(find.text('Suggested'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    }, variant: shellPlatform);

    for (final (skin, name, shell) in const [
      (Skin.airclone, 'Airclone', ClassicShell),
      (Skin.windows, 'Windows Style', ExplorerShell),
      // The suggestion, in a build without that style.
      kMacLayoutInBuild
          ? (Skin.macos, 'macOS Style', MacShell)
          : (Skin.macos, 'Windows Style', ExplorerShell),
      (Skin.gnome, 'Linux Style', LinuxShell),
    ]) {
      testWidgets('someone who picked the ${skin.name} colors in 1.1.0: $name '
          'is on, and one press keeps it', (tester) async {
        final prefs = {'skin': skin.name, 'themeMode': 'light'};
        await _start(tester, prefs: prefs);
        expect(_offered(tester), [
          ..._styles,
          if (skin == Skin.airclone) 'Airclone',
        ]);
        expect(_selected(tester), name);
        expect(find.byType(shell), findsOneWidget);
        await _tap(tester, _use);
        expect(find.byType(shell), findsOneWidget);
        final row = kLookRows.firstWhere((r) => r.name == name);
        expect(_app(tester).read(currentLookProvider), row.look);
        expect(await _stored(), {
          // For the old arrangement, and for an older version.
          ...prefs,
          if (row.layout != AppLayout.airclone)
            'layout_desktop': row.layout.name,
          kLookSeenKey: 1,
        });
        expect(tester.takeException(), isNull);
      }, variant: shellPlatform);

      testWidgets('someone who picked the ${skin.name} colors in 1.1.0: every '
          'way out but the button leaves it all as it was', (tester) async {
        for (final out in ['keep', 'close', 'escape', 'back']) {
          final prefs = {'skin': skin.name, 'themeMode': 'light'};
          await _start(tester, prefs: prefs);
          expect(_selected(tester), name);
          // The old arrangement in the colors of a system is no row.
          final has = skin == Skin.airclone;
          expect(
            find.text('What you use now'),
            has ? findsOneWidget : findsNothing,
          );
          expect(_keep, has ? findsNothing : findsOneWidget);
          await _tap(
            tester,
            _card(name == 'Linux Style' ? 'Windows Style' : 'Linux Style'),
          );
          expect(_keep, findsOneWidget);
          switch (out) {
            case 'keep':
              await _tap(tester, _keep);
            case 'close':
              await _tap(
                tester,
                find.byTooltip('Close without changing anything'),
              );
            case 'escape':
              await _press(tester, LogicalKeyboardKey.escape);
            case 'back':
              await tester.binding.handlePopRoute();
              await tester.pumpAndSettle();
          }
          expect(_page, findsNothing);
          final home = tester.element(find.byType(HomeScreen));
          expect(find.byType(ClassicShell), findsOneWidget);
          expect(_app(tester).read(shownSkinProvider), skin);
          expect(Theme.of(home).brightness, Brightness.light);
          expect(_app(tester).read(lookPreviewProvider), isNull);
          expect(await _stored(), {...prefs, kLookSeenKey: 1});
          await tester.pumpWidget(const SizedBox());
        }
      }, variant: shellPlatform);
    }

    testWidgets('someone who agrees to Explorer keeps their skin for the '
        'Airclone layout', (tester) async {
      final prefs = {'skin': 'gnome', 'themeMode': 'dark'};
      await _start(tester, prefs: prefs);
      await _tap(tester, _card('Windows Style'));
      await _tap(tester, _use);
      expect(find.byType(ExplorerShell), findsOneWidget);
      expect(await _stored(), {
        ...prefs,
        'layout_desktop': 'explorer',
        kLookSeenKey: 1,
      });
    }, variant: shellPlatform);

    testWidgets('a layout picked before is on, one of a newer version stays '
        'stored', (tester) async {
      for (final (layout, skin, on, isRow) in const [
        ('explorer', 'gnome', 'Windows Style', true),
        ('linux', 'windows', 'Linux Style', true),
        ('airclone', 'airclone', 'Airclone', true),
        // No row: the suggestion.
        ('airclone', 'windows', 'Windows Style', false),
        ('later', 'gnome', 'Windows Style', false),
      ]) {
        final prefs = {'layout_desktop': layout, 'skin': skin};
        await _start(tester, prefs: prefs);
        expect(_selected(tester), on, reason: '$prefs');
        await _tap(tester, isRow ? _use : _keep);
        expect(await _stored(), {...prefs, kLookSeenKey: 1});
        await tester.pumpWidget(const SizedBox());
      }
    }, variant: shellPlatform);

    testWidgets('opened from Settings, what they have is on', (tester) async {
      await _start(
        tester,
        start: null,
        prefs: {'layout_desktop': 'airclone', 'skin': 'airclone'},
      );
      final home = tester.element(find.byType(HomeScreen));
      showLookIntro(home, LookIntroReason.settings).ignore();
      await tester.pumpAndSettle();
      expect(_selected(tester), 'Airclone');
      expect(_keep, findsNothing);
      await _tap(tester, _card('Windows Style'));
      expect(_keep, findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('unfinished layouts only for those who asked to see them', (
      tester,
    ) async {
      // Nobody is asked before the look for their system is finished.
      await _start(
        tester,
        start: _new,
        overrides: [layoutStatusProvider.overrideWithValue(_unfinished)],
      );
      expect(_page, findsNothing);
      await _openFromSettings(tester);
      expect(_offered(tester), ['Airclone']);
      expect(_selected(tester), 'Airclone');
      // It only stands in for the one that is meant for Windows.
      expect(find.text('Suggested'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      // Also for someone whose skin means the unfinished one.
      await _start(
        tester,
        prefs: {..._experimental, 'skin': 'windows'},
        overrides: [layoutStatusProvider.overrideWithValue(_unfinished)],
      );
      expect(_page, findsNothing);
      await _openFromSettings(tester);
      expect(_offered(tester), [..._styles, 'Airclone']);
      expect(find.text('Experimental'), findsNWidgets(_styles.length));
      expect(find.text('Suggested'), findsNothing);
      expect(_selected(tester), 'Airclone');
    }, variant: shellPlatform);

    testWidgets('someone who uses an unfinished layout sees it selected', (
      tester,
    ) async {
      await _start(
        tester,
        prefs: {..._experimental, 'layout_desktop': 'explorer'},
        overrides: [layoutStatusProvider.overrideWithValue(_unfinished)],
      );
      await _openFromSettings(tester);
      expect(_selected(tester), 'Windows Style');
      expect(find.text('What you use now'), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('a style that is finished later asks again, with it selected '
        'for those who had picked its colors', (tester) async {
      await _start(
        tester,
        start: const LookStart(isNew: false, seen: 1),
        prefs: {'skin': 'gnome'},
        overrides: [
          lookRowsProvider.overrideWithValue(futureRows),
          lookSystemProvider.overrideWithValue(LookSystem.linux),
        ],
      );
      expect(find.text('Finished since.'), findsOneWidget);
      expect(find.text('Suggested'), findsOneWidget);
      expect(_selected(tester), 'Linux Style');
      expect(find.text('What you use now'), findsNothing);
      await _tap(tester, _keep);
      expect(await _stored(), {'skin': 'gnome', kLookSeenKey: 2});
      expect(_app(tester).read(currentLookProvider), (
        layout: AppLayout.airclone,
        skin: Skin.gnome,
      ));
    }, variant: shellPlatform);
  });

  testWidgets('a message of Linux Style covers neither the side bar nor the '
      'edges of a small window', (tester) async {
    await _start(
      tester,
      start: null,
      prefs: {'layout_desktop': 'linux', 'skin': 'gnome', kLookSeenKey: 1},
    );
    expect(find.byType(LinuxShell), findsOneWidget);
    for (final width in [1280.0, 420.0]) {
      tester.view.physicalSize =
          Size(width, 800) * tester.view.devicePixelRatio;
      await tester.pumpAndSettle();
      showLinuxMessage(
        tester.element(find.byType(LinuxShell)),
        'It is already in this folder.',
      );
      await tester.pumpAndSettle();
      final bar = tester.getRect(
        find
            .descendant(
              of: find.byType(SnackBar),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(bar.left, greaterThan(width == 1280 ? 264 : 0));
      expect(bar.right, lessThan(width));
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    }
  }, variant: shellPlatform);

  group('trying it on', () {
    testWidgets('the app changes at once and nothing is stored', (
      tester,
    ) async {
      await _start(
        tester,
        // Someone who has the Airclone design still finds it.
        prefs: {'skin': 'airclone', 'themeMode': 'dark'},
      );
      expect(_selected(tester), 'Airclone');
      final before = await _stored();
      BuildContext home() => tester.element(find.byType(HomeScreen));

      await _tap(tester, _card('Linux Style'));
      expect(find.byType(LinuxShell), findsOneWidget);
      expect(AircloneTheme.chromeOf(home()), same(SkinChrome.gnome));
      if (kMacLayoutInBuild) {
        await _tap(tester, _card('macOS Style'));
        expect(find.byType(MacShell), findsOneWidget);
        expect(AircloneTheme.chromeOf(home()), same(SkinChrome.macos));
      } else {
        // Straight from Linux Style to Airclone a debug check of Flutter objects
        // to the theme halfway: the width of the messages without `floating`. A
        // release has no such check and nothing to see. Not repaired.
        await _tap(tester, _card('Windows Style'));
      }
      await _tap(tester, _card('Airclone'));
      expect(find.byType(ClassicShell), findsOneWidget);
      expect(AircloneTheme.chromeOf(home()), same(SkinChrome.airclone));
      await _tap(tester, _card('Windows Style'));
      expect(find.byType(ExplorerShell), findsOneWidget);
      expect(AircloneTheme.chromeOf(home()), same(SkinChrome.windows));
      expect(Theme.of(home()).brightness, Brightness.dark);
      expect(await _stored(), before);

      await _press(tester, LogicalKeyboardKey.escape);
      expect(_page, findsNothing);
      expect(find.byType(ClassicShell), findsOneWidget);
      expect(AircloneTheme.chromeOf(home()), same(SkinChrome.airclone));
      expect(await _stored(), {...before, kLookSeenKey: 1});
    }, variant: shellPlatform);

    testWidgets(
      'on a tablet, whose tabs are remembered, nothing is written down '
      'and none of last time open',
      (tester) async {
        for (final before in [
          null,
          jsonEncode({
            'current': 0,
            'tabs': [
              {
                'a': {
                  'name': kDrive.name,
                  'type': kDrive.type,
                  'fs': kDrive.fs,
                  'isLocal': false,
                  'path': 'Photos',
                },
              },
            ],
          }),
        ]) {
          final prefs = {'skin': 'airclone', 'window_tabs_v1': ?before};
          await _start(
            tester,
            form: DeviceForm.tablet,
            size: const Size(1024, 768),
            prefs: prefs,
          );
          Object panes() => [
            for (final p in [browserAProvider, browserBProvider]) ...[
              _app(tester).read(p.notifier).openTabs.length,
              _app(tester).read(p).path,
            ],
            identityHashCode(
              _app(tester).read(browserAProvider.notifier).shownTab,
            ),
          ];
          final had = panes();
          await _tap(tester, _card('Windows Style'));
          expect(_app(tester).read(windowTabsProvider).enabled, isTrue);
          await _press(tester, LogicalKeyboardKey.escape);
          expect(panes(), had);
          expect(await _stored(), {...prefs, kLookSeenKey: 1});

          // Chosen, it does both.
          await _openFromSettings(tester);
          await _tap(tester, _card('Windows Style'));
          await _tap(tester, _use);
          expect(_app(tester).read(windowTabsProvider).tabs, hasLength(1));
          expect(
            _app(tester).read(browserAProvider).path,
            before == null ? '' : 'Photos',
          );
          expect(await _stored(), contains('window_tabs_v1'));
          await tester.pumpWidget(const SizedBox());
        }
      },
      variant: shellPlatform,
    );

    testWidgets('only what was changed is stored', (tester) async {
      // A layout of a newer version is changed too: it would come back later.
      for (final layout in [null, 'later']) {
        await _start(
          tester,
          prefs: {'skin': 'airclone', 'layout_desktop': ?layout},
        );
        await _tap(tester, _card('Linux Style'));
        await _tap(tester, _use);
        expect(await _stored(), {
          'skin': 'airclone',
          'layout_desktop': 'linux',
          kLookSeenKey: 1,
        });
        await tester.pumpWidget(const SizedBox());
      }
    }, variant: shellPlatform);

    for (final (how, end) in <(String, Future<void> Function(WidgetTester))>[
      ('closing', (t) => _press(t, LogicalKeyboardKey.escape)),
      (
        'choosing the Airclone layout again',
        (t) async {
          await _tap(t, _card('Airclone'));
          await _tap(t, _use);
        },
      ),
    ]) {
      testWidgets('$how gives both panes their own tabs back', (tester) async {
        await _start(
          tester,
          start: const LookStart(isNew: false, seen: 1),
          prefs: {'skin': 'airclone'},
        );
        final c = await _openTabs(tester);
        final before = _panes(c);
        showLookIntro(
          tester.element(find.byType(HomeScreen)),
          LookIntroReason.settings,
        );
        await tester.pumpAndSettle();
        await _tap(tester, _card('Windows Style'));
        expect(c.read(windowTabsProvider).enabled, isTrue);
        expect(c.read(windowTabsProvider).tabs, hasLength(4));
        await end(tester);
        expect(_page, findsNothing);
        expect(c.read(windowTabsProvider).enabled, isFalse);
        expect(_panes(c), before);
        expect(tester.takeException(), isNull);
      }, variant: shellPlatform);
    }

    for (final frames in const [0, 1, 2, 3, 6]) {
      testWidgets('closed $frames frames after trying Explorer, it is as '
          'before', (tester) async {
        await _start(
          tester,
          start: const LookStart(isNew: false, seen: 1),
          prefs: {'skin': 'gnome', 'themeMode': 'dark'},
        );
        final c = await _openTabs(tester);
        final pane = c.read(browserAProvider.notifier);
        c.read(activePaneProvider.notifier).state = 0;
        pane.setViewMode(ViewMode.tree);
        c.read(browserBProvider.notifier).selectAll();
        c.read(inspectorVisibleProvider.notifier).state = true;
        c.read(jobsDockExpandedProvider.notifier).state = false;
        await tester.pumpAndSettle();
        List<Object?> all() => [
          _panes(c),
          c.read(browserAProvider).selected,
          c.read(browserBProvider).selected,
          c.read(inspectorVisibleProvider),
          c.read(jobsDockExpandedProvider),
          c.read(windowTabsProvider).enabled,
        ];
        final before = all();
        expect(c.read(browserBProvider).selected, isNotEmpty);
        final stored = await _stored();
        showLookIntro(
          tester.element(find.byType(HomeScreen)),
          LookIntroReason.settings,
        );
        await tester.pumpAndSettle();
        await tester.tap(_card('Windows Style'));
        for (var i = 0; i < frames; i++) {
          await tester.pump();
        }
        await _press(tester, LogicalKeyboardKey.escape);
        expect(_page, findsNothing);
        expect(find.byType(ClassicShell), findsOneWidget);
        expect(all(), before);
        expect(await _stored(), {...stored, kLookSeenKey: 1});
        // And the next time as well.
        showLookIntro(
          tester.element(find.byType(HomeScreen)),
          LookIntroReason.settings,
        );
        await tester.pumpAndSettle();
        await _tap(tester, _card('Windows Style'));
        await _press(tester, LogicalKeyboardKey.escape);
        expect(all(), before);
        expect(tester.takeException(), isNull);
      }, variant: shellPlatform);
    }

    testWidgets('a window made too small meanwhile does not lose tabs', (
      tester,
    ) async {
      await _start(tester, start: const LookStart(isNew: false, seen: 1));
      final c = await _openTabs(tester);
      final before = _panes(c);
      showLookIntro(
        tester.element(find.byType(HomeScreen)),
        LookIntroReason.settings,
      );
      await tester.pumpAndSettle();
      await _tap(tester, _card('Windows Style'));
      tester.view.physicalSize = const Size(500, 500);
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.escape);
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();
      expect(find.byType(ClassicShell), findsOneWidget);
      expect(_panes(c), before);
    }, variant: shellPlatform);

    testWidgets('Explorer users keep their window tabs when trying a look '
        'with them, and one without', (tester) async {
      await _start(
        tester,
        start: const LookStart(isNew: false, seen: 1),
        prefs: {'layout_desktop': 'explorer'},
      );
      final c = _app(tester);
      final tabs = c.read(windowTabsProvider.notifier);
      tabs.openNew(remote: kDrive);
      tabs.setSplit(true);
      tabs.openNew(remote: kBox);
      tabs.openNew(remote: kDrive, path: 'Photos');
      tabs.setSplit(true);
      tabs.previous();
      await tester.pumpAndSettle();
      final before = c.read(windowTabsProvider);
      showLookIntro(
        tester.element(find.byType(HomeScreen)),
        LookIntroReason.settings,
      );
      await tester.pumpAndSettle();
      expect(_offered(tester), isNot(contains('Airclone')));
      await _tap(tester, _card('Linux Style'));
      expect(find.byType(LinuxShell), findsOneWidget);
      expect(c.read(windowTabsProvider), before);
      await _press(tester, LogicalKeyboardKey.escape);
      expect(find.byType(ExplorerShell), findsOneWidget);
      expect(c.read(windowTabsProvider), before);

      // Not on their page, but what somebody going the other way has.
      final preview = c.read(lookPreviewProvider.notifier);
      preview.show(kAircloneLook.look);
      await tester.pumpAndSettle();
      expect(c.read(windowTabsProvider).enabled, isFalse);
      preview.undo();
      await tester.pumpAndSettle();
      expect(c.read(windowTabsProvider), before);
    }, variant: shellPlatform);

    testWidgets('keeping Explorer keeps every tab', (tester) async {
      await _start(tester, start: const LookStart(isNew: false, seen: 1));
      final c = await _openTabs(tester);
      showLookIntro(
        tester.element(find.byType(HomeScreen)),
        LookIntroReason.settings,
      );
      await tester.pumpAndSettle();
      await _tap(tester, _card('Windows Style'));
      final trying = c.read(windowTabsProvider);
      await _tap(tester, _use);
      expect(c.read(windowTabsProvider), trying);
      expect(c.read(chosenLayoutProvider), AppLayout.explorer);
    }, variant: shellPlatform);
  });

  group('when', () {
    testWidgets(
      'started in the tray: when the window is first opened',
      (tester) async {
        _window(hidden: true);
        await _start(tester);
        expect(_page, findsNothing);
        expect(await _stored(), isEmpty);
        tester.binding
          ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
          ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();
        expect(_page, findsOneWidget);
      },
      variant: shellPlatform,
      skip: !HostPlatform.isDesktop,
    );

    testWidgets(
      'never over another dialog: after it',
      (tester) async {
        _window(hidden: true);
        await _start(tester);
        showDialog<void>(
          context: tester.element(find.byType(HomeScreen)),
          builder: (_) => const AlertDialog(title: Text('A question')),
        );
        await tester.pumpAndSettle();
        tester.binding
          ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
          ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();
        expect(_page, findsNothing);
        Navigator.of(tester.element(find.text('A question'))).pop();
        await tester.pumpAndSettle();
        expect(_page, findsOneWidget);
      },
      variant: shellPlatform,
      skip: !HostPlatform.isDesktop,
    );

    testWidgets('the password of the config waits behind it, then has the '
        'focus', (tester) async {
      await _start(
        tester,
        // What they have is on, so the shell behind it stays.
        prefs: {'skin': 'airclone'},
        phase: EnginePhase.needsPassword,
      );
      expect(_page, findsOneWidget);
      // Home, behind it as well, has a field to filter with.
      final field = find.byWidgetPredicate(
        (w) => w is EditableText && w.obscureText,
        skipOffstage: false,
      );
      expect(field, findsOneWidget);
      bool typing() =>
          tester.widget<EditableText>(field).focusNode.hasPrimaryFocus;
      // What appears behind the page may ask for the focus. It does not get it
      // yet: the keys would go to something nobody can see.
      tester.widget<EditableText>(field).focusNode.requestFocus();
      await tester.pumpAndSettle();
      expect(typing(), isFalse);
      expect(
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<LookIntroPage>(),
        isNotNull,
      );
      await _press(tester, LogicalKeyboardKey.escape);
      expect(_page, findsNothing);
      expect(typing(), isTrue);
    }, variant: shellPlatform);

    testWidgets('the download of the engine waits behind it', (tester) async {
      await _start(tester, start: _new, phase: EnginePhase.notInstalled);
      expect(_page, findsOneWidget);
      await _tap(tester, _use);
      expect(find.text('Set up the rclone engine'), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('from Settings, by its button', (tester) async {
      await _start(tester, start: null);
      showSettingsDialog(tester.element(find.byType(HomeScreen)));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Choose with pictures…'));
      expect(find.text('Choose how Airclone looks'), findsOneWidget);
      expect(_use, findsOneWidget);
      await _press(tester, LogicalKeyboardKey.escape);
      expect(_page, findsNothing);
      expect(find.byType(SettingsDialog), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('a second press closes nothing behind it', (tester) async {
      await _start(tester, start: null);
      showSettingsDialog(tester.element(find.byType(HomeScreen)));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Choose with pictures…'));
      for (final type in [FilledButton, OutlinedButton]) {
        final button = find.descendant(of: _page, matching: find.byType(type));
        if (button.evaluate().isEmpty) continue;
        tester.widget<ButtonStyleButton>(button).onPressed!();
      }
      await tester.pumpAndSettle();
      expect(_page, findsNothing);
      expect(find.byType(SettingsDialog), findsOneWidget);
    }, variant: shellPlatform);
  });

  testWidgets('nothing moves when another look is picked', (tester) async {
    await _start(tester, start: _new);
    List<Rect> places() => [
      tester.getRect(find.byType(FilledButton)),
      tester.getRect(find.byTooltip('Close')),
      for (final name in _styles) tester.getRect(_card(name)),
    ];
    final before = places();
    for (final name in [..._styles.skip(1), _styles.first]) {
      await _tap(tester, _card(name));
      expect(places(), before, reason: name);
    }
  }, variant: shellPlatform);

  testWidgets('nor on a television, where the styles have letters of their own '
      'size', (tester) async {
    androidIsTelevision = true;
    await _start(
      tester,
      start: _new,
      form: DeviceForm.tv,
      size: const Size(960, 540),
    );
    List<Rect> places() => [
      tester.getRect(find.byType(FilledButton)),
      for (final name in _styles) tester.getRect(_card(name)),
    ];
    final before = places();
    for (final name in [..._styles.skip(1), _styles.first]) {
      await _tap(tester, _card(name));
      expect(places(), before, reason: name);
    }
  }, variant: shellPlatform);

  testWidgets('a click takes the keyboard along', (tester) async {
    await _start(tester);
    await _tap(tester, _card('Linux Style'));
    await _press(tester, LogicalKeyboardKey.enter);
    expect(_selected(tester), 'Linux Style');
    final on = FocusManager.instance.primaryFocus!.context!;
    expect(
      on.findAncestorWidgetOfExactType<LookLayoutCard>()!.row.name,
      startsWith('Linux Style'),
    );
  }, variant: shellPlatform);

  group('without a mouse', () {
    for (final size in const [Size(360, 300), Size(480, 400)]) {
      testWidgets('Tab reaches every choice before the button at '
          '${size.width.round()}x${size.height.round()}', (tester) async {
        await _start(tester, start: _new, size: size, textScale: 1);
        final order = <String>[];
        for (var i = 0; i < 20; i++) {
          await _press(tester, LogicalKeyboardKey.tab);
          final on = FocusManager.instance.primaryFocus!.context!;
          final card = on.findAncestorWidgetOfExactType<LookLayoutCard>();
          order.add(card?.row.name ?? 'other');
          if (on.findAncestorWidgetOfExactType<FilledButton>() != null) break;
        }
        expect(order.last, 'other');
        expect(order, containsAll(_styles.skip(1)));
      }, variant: shellPlatform);
    }

    testWidgets('the button gets a line around it', (tester) async {
      await _start(tester);
      BorderSide side() =>
          (tester
                      .widget<Material>(
                        find.descendant(
                          of: find.byType(FilledButton),
                          matching: find.byType(Material),
                        ),
                      )
                      .shape!
                  as OutlinedBorder)
              .side;
      expect(side().width, 0);
      for (var i = 0; i < 20 && side().width == 0; i++) {
        await _press(tester, LogicalKeyboardKey.tab);
      }
      expect(side().width, 2);
    }, variant: shellPlatform);

    testWidgets('all of it with the keyboard', (tester) async {
      await _start(tester, start: _new);
      // The first arrow already moves away from the selected card.
      await _press(tester, LogicalKeyboardKey.arrowRight);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(_selected(tester), _styles[1]);
      expect(find.byType(ExplorerShell), findsNothing);
      for (var i = 0; i < 12; i++) {
        final on = FocusManager.instance.primaryFocus?.context;
        if (on?.findAncestorWidgetOfExactType<FilledButton>() != null) break;
        await _press(tester, LogicalKeyboardKey.tab);
      }
      await _press(tester, LogicalKeyboardKey.enter);
      expect(_page, findsNothing);
    }, variant: shellPlatform);

    testWidgets('a television remote reaches everything; Back closes it', (
      tester,
    ) async {
      androidIsTelevision = true;
      await _start(
        tester,
        form: DeviceForm.tv,
        size: const Size(960, 540),
        overrides: [lookSystemProvider.overrideWithValue(LookSystem.android)],
      );
      Type? focused() {
        final at = FocusManager.instance.primaryFocus?.context;
        if (at == null) return null;
        for (final type in [LookLayoutCard, OutlinedButton, FilledButton]) {
          var found = false;
          at.visitAncestorElements((e) {
            found = e.widget.runtimeType == type;
            return !found && e.widget is! LookIntroPage;
          });
          if (found) return type;
        }
        return null;
      }

      expect(_selected(tester), 'Windows Style');
      expect(find.text('Suggested'), findsOneWidget);
      expect(focused(), LookLayoutCard);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(_selected(tester), _styles[1]);
      expect(find.byTooltip('Close without changing anything'), findsNothing);
      final seen = <Type?>{};
      for (var i = 0; i < 3; i++) {
        await _press(tester, LogicalKeyboardKey.arrowDown);
        seen.add(focused());
        await _press(tester, LogicalKeyboardKey.arrowRight);
        seen.add(focused());
      }
      expect(seen, {OutlinedButton, FilledButton});
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_page, findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(await _stored(), {kLookSeenKey: 1});
    }, variant: shellPlatform);

    testWidgets('a television whose styles are not finished', (tester) async {
      androidIsTelevision = true;
      await _start(
        tester,
        start: _new,
        form: DeviceForm.tv,
        size: const Size(960, 540),
        overrides: [
          lookSystemProvider.overrideWithValue(LookSystem.android),
          layoutStatusProvider.overrideWithValue(finishedOnDesktop),
        ],
      );
      // Not asked before Windows Style is finished there, but free to look.
      expect(_page, findsNothing);
      await _openFromSettings(tester);
      expect(_offered(tester), ['Airclone']);
      await _tap(tester, _use);
      // That was not the question everybody gets once.
      expect((await _stored()).keys, isNot(contains(kLookSeenKey)));
    }, variant: shellPlatform);

    testWidgets('a new television, by its remote control alone', (
      tester,
    ) async {
      androidIsTelevision = true;
      await _start(
        tester,
        start: _new,
        form: DeviceForm.tv,
        size: const Size(960, 540),
        overrides: [lookSystemProvider.overrideWithValue(LookSystem.android)],
      );
      expect(_page, findsOneWidget);
      bool on(Finder what) {
        final at = FocusManager.instance.primaryFocus?.context;
        final target = tester.element(what);
        var found = false;
        at?.visitAncestorElements((e) => !(found = e == target));
        return found;
      }

      expect(_offered(tester), _styles);
      expect(on(_card('Windows Style')), isTrue);
      for (final name in _styles.skip(1)) {
        await _press(tester, LogicalKeyboardKey.arrowRight);
        expect(on(_card(name)), isTrue);
        // Going past one does not choose it.
        expect(_selected(tester), 'Windows Style');
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.select, platform: 'android');
      await tester.pumpAndSettle();
      expect(_selected(tester), 'Linux Style');
      expect(_app(tester).read(lookPreviewProvider)!.layout, AppLayout.linux);
      // Whatever has the focus is on the screen, and down ends at the button.
      final button = find.descendant(
        of: _page,
        matching: find.byType(FilledButton),
      );
      for (var i = 0; i < 6 && !on(button); i++) {
        await _press(tester, LogicalKeyboardKey.arrowDown);
        final focus = FocusManager.instance.primaryFocus!.rect;
        expect(
          (Offset.zero & const Size(960, 540)).expandToInclude(focus),
          Offset.zero & const Size(960, 540),
        );
      }
      expect(on(button), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.select, platform: 'android');
      await tester.pumpAndSettle();
      expect(_page, findsNothing);
      expect(await _stored(), {'layout_tv': 'linux', kLookSeenKey: 1});
    }, variant: shellPlatform);

    testWidgets('a screen reader hears one named choice at a time', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _start(tester);
      final card = tester.getSemantics(
        find
            .descendant(
              of: _card('Windows Style'),
              matching: find.byType(MergeSemantics),
            )
            .first,
      );
      expect(
        card.label,
        startsWith('Windows Style\nLike Windows Explorer\nArranged '),
      );
      expect(card.label, contains('Suggested'));
      expect(
        card,
        isSemantics(
          hasCheckedState: true,
          isChecked: true,
          isInMutuallyExclusiveGroup: true,
          hasTapAction: true,
          isFocusable: true,
        ),
      );
      // The app behind it is out of reach.
      expect(find.semantics.byLabel(RegExp('engine ok')), findsNothing);
      semantics.dispose();
    }, variant: shellPlatform);

    testWidgets('less motion: it is there at once', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await _start(tester);
      final route = ModalRoute.of(tester.element(_page))! as TransitionRoute;
      expect(route.transitionDuration, Duration.zero);
    }, variant: shellPlatform);
  });

  testWidgets('a device that changes form changes what is on offer', (
    tester,
  ) async {
    await _start(
      tester,
      size: const Size(800, 800),
      overrides: [layoutStatusProvider.overrideWithValue(finishedOnDesktop)],
    );
    await _tap(tester, _card('Windows Style'));
    expect(find.byType(ExplorerShell), findsOneWidget);
    final form = _app(tester).read(deviceFormProvider.notifier) as _Form;
    form.turnInto(DeviceForm.phone);
    await tester.pumpAndSettle();
    expect(_card('Windows Style'), findsNothing);
    expect(_selected(tester), 'Airclone');
    expect(tester.takeException(), isNull);
  }, variant: shellPlatform);

  testWidgets('a tiny window with large text names what the button chooses', (
    tester,
  ) async {
    const size = Size(360, 300);
    await _pumpPage(tester, form: DeviceForm.desktop, size: size, textScale: 2);
    final named = find.text('Selected: Windows Style');
    expect(tester.getRect(named).bottom, lessThan(size.height));
    expect(tester.takeException(), isNull);
    // With room for the cards it would only say it twice.
    await _pumpPage(
      tester,
      form: DeviceForm.desktop,
      size: const Size(1280, 720),
      textScale: 1,
    );
    expect(named, findsNothing);
  }, variant: shellPlatform);

  testWidgets('a phone on its side: both answers are in sight', (tester) async {
    const size = Size(640, 360);
    await _pumpPage(tester, form: DeviceForm.phone, size: size, textScale: 0.5);
    for (final what in [
      _keep,
      _use,
      // Without macOS Style all cards are in sight, and it is not said twice.
      if (kMacLayoutInBuild) find.text('Selected: Windows Style'),
    ]) {
      expect(
        (Offset.zero & size).contains(tester.getBottomRight(what)),
        isTrue,
        reason: '$what',
      );
    }
    // The cards keep most of it.
    final cards = tester.getSize(find.byType(SingleChildScrollView));
    expect(cards.height, greaterThan(size.height * 0.7));
  }, variant: shellPlatform);

  testWidgets('the selected card is in sight when the page opens', (
    tester,
  ) async {
    for (final (form, size, scale) in const [
      (DeviceForm.tv, Size(960, 540), 1.0),
      (DeviceForm.phone, Size(360, 640), 1.0),
      // Part of it is, so the page stays where its title is.
      (DeviceForm.phone, Size(360, 800), 0.5),
    ]) {
      await _pumpPage(
        tester,
        form: form,
        size: size,
        textScale: scale,
        // Airclone is the last card.
        prefs: const {'skin': 'airclone'},
      );
      expect(_selected(tester), 'Airclone');
      final card = tester.getRect(_card('Airclone'));
      final view = tester.getRect(find.byType(SingleChildScrollView));
      expect(
        card.top + card.height / 4,
        lessThanOrEqualTo(view.bottom),
        reason: '$form',
      );
      if (scale < 1) {
        final title = find.text('New: choose how Airclone looks');
        expect(tester.getRect(title).top, greaterThan(view.top));
      }
      await tester.pumpWidget(const SizedBox());
    }
  }, variant: shellPlatform);

  testWidgets('a browser on a phone shows pictures of a phone', (tester) async {
    for (final (width, form) in const [
      (390.0, DeviceForm.phone),
      (699.0, DeviceForm.phone),
      (700.0, DeviceForm.web),
    ]) {
      await _pumpPage(
        tester,
        form: DeviceForm.web,
        size: Size(width, 700),
        textScale: 0.5,
      );
      final pictures = tester.widgetList<LookPreviewPicture>(
        find.byType(LookPreviewPicture),
      );
      expect(pictures.map((p) => p.form).toSet(), {form});
      await tester.pumpWidget(const SizedBox());
    }
  }, variant: shellPlatform);

  testWidgets('in Settings, large text on a phone still says the whole name', (
    tester,
  ) async {
    await pumpShell(
      tester,
      prefs: {'skin': 'windows'},
      skin: Skin.windows,
      size: const Size(360, 800),
      open: null,
      textScale: 1,
    );
    showSettingsDialog(tester.element(find.byType(HomeScreen)));
    await tester.pumpAndSettle();
    // Other sections do not fit text this wide.
    tester.takeException();
    final name = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text('Airclone with Windows colors'),
        matching: find.byType(RichText),
      ),
    );
    expect(name.didExceedMaxLines, isFalse);
    expect(name.overflow, TextOverflow.clip);
    expect(
      name.size.height,
      greaterThanOrEqualTo(name.getMinIntrinsicHeight(name.size.width)),
    );
    // Above the theme, and with the pictures right below it.
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Layout'), lessThan(top('Choose with pictures…')));
    expect(top('Choose with pictures…'), lessThan(top('Theme')));
  }, variant: shellPlatform);

  testWidgets('cards beside each other have their sentences level', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      form: DeviceForm.desktop,
      size: const Size(1280, 800),
      textScale: 0.5,
      prefs: const {'skin': 'airclone'},
    );
    expect({
      for (final row in kLookRows)
        if (row.layout.isInBuild) tester.getRect(find.text(row.sentence)).top,
    }, hasLength(1));
  }, variant: shellPlatform);

  testWidgets('closing it over the Explorer layout, with a screen reader', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _start(tester, prefs: const {'layout_desktop': 'explorer'});
    expect(_page, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_page, findsNothing);
    expect(tester.takeException(), isNull);
    handle.dispose();
  }, variant: shellPlatform);

  // The test font is about twice as wide as a real one, so 1.0 here takes the
  // width of 200% on a screen, and 2.0 takes its height as well.
  for (final (form, size) in const [
    (DeviceForm.phone, Size(320, 568)),
    (DeviceForm.phone, Size(360, 800)),
    (DeviceForm.phone, Size(412, 915)),
    (DeviceForm.phone, Size(800, 360)),
    (DeviceForm.tablet, Size(673, 841)),
    (DeviceForm.tablet, Size(768, 1024)),
    (DeviceForm.tablet, Size(1024, 768)),
    (DeviceForm.desktop, Size(420, 400)),
    (DeviceForm.desktop, Size(1280, 720)),
    (DeviceForm.desktop, Size(3840, 2160)),
    (DeviceForm.tv, Size(960, 540)),
  ]) {
    for (final scale in const [0.5, 1.0, 2.0]) {
      testWidgets('fits ${form.name} ${size.width.round()}x'
          '${size.height.round()}, test font at $scale', (tester) async {
        // The page alone: what the shells do at these sizes has its own tests.
        // With the Airclone look in use there are the most cards.
        await _pumpPage(
          tester,
          form: form,
          size: size,
          textScale: scale,
          prefs: const {'skin': 'airclone'},
        );
        expect(tester.takeException(), isNull);
        final button = tester.getRect(find.byType(FilledButton));
        expect((Offset.zero & size).contains(button.center), isTrue);
        for (final target in [
          ...find.byType(LookChoice).evaluate(),
          ...find.byType(FilledButton).evaluate(),
          ...find.byType(OutlinedButton).evaluate(),
        ]) {
          expect(target.size!.height, greaterThanOrEqualTo(48));
        }
        for (final name in [..._styles, 'Airclone']) {
          // Its top, because with the largest text a card can be higher than
          // the room for it.
          await tester.ensureVisible(_card(name));
          await tester.pumpAndSettle();
          await tester.tapAt(
            tester.getRect(_card(name)).topCenter + const Offset(0, 24),
          );
          await tester.pumpAndSettle();
          expect(_selected(tester), name);
          expect(_use, findsOneWidget);
          expect(
            size.contains(tester.getCenter(find.byType(FilledButton))),
            isTrue,
          );
        }
        expect(tester.takeException(), isNull);
      }, variant: shellPlatform);
    }
  }
}

/// The page over nothing, with every layout finished.
Future<void> _pumpPage(
  WidgetTester tester, {
  required DeviceForm form,
  required Size size,
  required double textScale,
  LookSystem system = LookSystem.windows,
  Map<String, Object> prefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        deviceFormProvider.overrideWith(() => _Form(form)),
        lookSystemProvider.overrideWithValue(system),
        layoutStatusProvider.overrideWithValue(allFinished),
      ],
      child: MaterialApp(
        theme: AppTheme.build(Skin.windows, Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const LookIntroPage(reason: LookIntroReason.update),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
