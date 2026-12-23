/// The page "Choose how Airclone looks" over the real app.
library;

import 'package:airclone/src/state/android_native.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/host_platform.dart';
import 'package:airclone/src/state/look_intro.dart';
import 'package:airclone/src/state/look_preview.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/explorer/explorer_shell.dart';
import 'package:airclone/src/ui/home_screen.dart';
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

import 'look_intro_test.dart' show confirmedOnDesktop, futureRows;
import 'support/shell_harness.dart';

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

/// The app as it starts for [start]. [confirmed] is Explorer once it is ready
/// for the desktop; until then the shell needs the experimental switch as well.
Future<void> _start(
  WidgetTester tester, {
  LookStart? start = _existing,
  bool confirmed = false,
  Map<String, Object> prefs = const {},
  DeviceForm form = DeviceForm.desktop,
  Size size = const Size(1280, 800),
  double textScale = 0.5,
  EnginePhase phase = EnginePhase.ready,
  List<Override> overrides = const [],
}) async {
  await pumpApp(
    tester,
    prefs: {if (confirmed) ..._experimental, ...prefs},
    size: size,
    textScale: textScale,
    phase: phase,
    overrides: [
      lookStartProvider.overrideWithValue(start),
      lookSystemProvider.overrideWithValue(LookSystem.windows),
      deviceFormProvider.overrideWith(() => _Form(form)),
      if (confirmed) lookStatusProvider.overrideWithValue(confirmedOnDesktop),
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
  return {for (final k in p.getKeys()) k: p.get(k)};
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

LayoutStatus _unfinished(AppLayout layout, DeviceForm _) =>
    layout == AppLayout.airclone
    ? LayoutStatus.confirmed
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
      await _start(tester, start: _new, confirmed: true);
      expect(find.text('Choose how Airclone looks'), findsOneWidget);
      expect(find.text('Suggested'), findsOneWidget);
      expect(find.text('What you use now'), findsNothing);
      // The Airclone design is retired.
      expect(_offered(tester), ['Windows Style', 'macOS Style', 'Linux Style']);
      expect(_selected(tester), 'Windows Style');
      expect(find.byType(ExplorerShell), findsOneWidget);
      expect(_use, findsOneWidget);
      expect(_keep, findsNothing);
      // The other two settings of the look are not here.
      expect(find.text('Skin'), findsNothing);
      expect(find.text('Dark'), findsNothing);

      // Also after looking at another one: that was not chosen.
      await _tap(tester, _card('Linux Style'));
      expect(await _stored(), _experimental);
      await _tap(tester, find.byTooltip('Close'));
      expect(_page, findsNothing);
      expect(find.byType(ExplorerShell), findsOneWidget);
      expect(await _stored(), {
        ..._experimental,
        'layout_desktop': 'explorer',
        kLookSeenKey: 1,
      });
    }, variant: shellPlatform);

    testWidgets('a new user who agrees gets the suggestion for good', (
      tester,
    ) async {
      await _start(tester, start: _new, confirmed: true);
      await _tap(tester, _use);
      expect(_page, findsNothing);
      expect(find.byType(ExplorerShell), findsOneWidget);
      expect(_app(tester).read(lookPreviewProvider), isNull);
      expect(await _stored(), {
        ..._experimental,
        'layout_desktop': 'explorer',
        kLookSeenKey: 1,
      });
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
          confirmed: true,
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
        expect(await _stored(), {..._experimental, ...prefs});
        if (_keep.evaluate().isNotEmpty) await _tap(tester, _keep);
        if (_page.evaluate().isNotEmpty) {
          await _press(tester, LogicalKeyboardKey.escape);
        }
        expect(_page, findsNothing);
        expect(await _stored(), {..._experimental, ...prefs, kLookSeenKey: 1});
        expect(_app(tester).read(currentLookProvider), (
          layout: AppLayout.airclone,
          skin: Skin.forHost(),
        ));
        expect(find.byType(ClassicShell), findsOneWidget);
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

    for (final (skin, name) in const [
      (Skin.airclone, 'Airclone'),
      (Skin.windows, 'Windows Style'),
      (Skin.macos, 'macOS Style'),
      (Skin.gnome, 'Linux Style'),
    ]) {
      testWidgets('an existing user who picked ${skin.name}: $name is on, and '
          'every way out but the button keeps it all', (tester) async {
        for (final out in ['keep', 'close', 'escape', 'back']) {
          final prefs = {'skin': skin.name, 'themeMode': 'light'};
          await _start(tester, confirmed: true, prefs: prefs);
          expect(_selected(tester), name);
          // The old Windows look is no row.
          final has = skin != Skin.windows;
          expect(
            find.text('What you use now'),
            has ? findsOneWidget : findsNothing,
          );
          expect(_keep, has ? findsNothing : findsOneWidget);
          await _tap(
            tester,
            _card(name == 'Linux Style' ? 'macOS Style' : 'Linux Style'),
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
          expect(await _stored(), {
            ..._experimental,
            ...prefs,
            kLookSeenKey: 1,
          });
          await tester.pumpWidget(const SizedBox());
        }
      }, variant: shellPlatform);
    }

    testWidgets('someone who agrees to Explorer keeps their skin for the '
        'Airclone layout', (tester) async {
      final prefs = {'skin': 'gnome', 'themeMode': 'dark'};
      await _start(tester, confirmed: true, prefs: prefs);
      await _tap(tester, _card('Windows Style'));
      await _tap(tester, _use);
      expect(find.byType(ExplorerShell), findsOneWidget);
      expect(await _stored(), {
        ..._experimental,
        ...prefs,
        'layout_desktop': 'explorer',
        kLookSeenKey: 1,
      });
    }, variant: shellPlatform);

    testWidgets('a layout picked before is on, one of a newer version stays '
        'stored', (tester) async {
      for (final (layout, skin, on) in const [
        ('explorer', 'gnome', 'Windows Style'),
        ('airclone', 'macos', 'macOS Style'),
        ('later', 'gnome', 'Linux Style'),
        // No row: the suggestion.
        ('airclone', 'windows', 'Windows Style'),
      ]) {
        final prefs = {'layout_desktop': layout, 'skin': skin};
        await _start(tester, confirmed: true, prefs: prefs);
        expect(_selected(tester), on, reason: '$prefs');
        await _tap(
          tester,
          layout == 'airclone' && skin == 'windows' ? _keep : _use,
        );
        expect(await _stored(), {..._experimental, ...prefs, kLookSeenKey: 1});
        await tester.pumpWidget(const SizedBox());
      }
    }, variant: shellPlatform);

    testWidgets('opened from Settings, what they have is on', (tester) async {
      await _start(
        tester,
        start: null,
        confirmed: true,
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
        overrides: [lookStatusProvider.overrideWithValue(_unfinished)],
      );
      expect(_page, findsNothing);
      await _openFromSettings(tester);
      expect(_offered(tester), ['macOS Style', 'Linux Style', 'Airclone']);
      expect(_selected(tester), 'Airclone');
      // It only stands in for the one that is meant for Windows.
      expect(find.text('Suggested'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      // Also for someone whose skin means the unfinished one.
      await _start(
        tester,
        prefs: {..._experimental, 'skin': 'windows'},
        overrides: [lookStatusProvider.overrideWithValue(_unfinished)],
      );
      expect(_page, findsNothing);
      await _openFromSettings(tester);
      expect(_offered(tester), [
        'Windows Style',
        'macOS Style',
        'Linux Style',
        'Airclone',
      ]);
      expect(find.text('Experimental'), findsOneWidget);
      expect(find.text('Suggested'), findsNothing);
      expect(_selected(tester), 'Airclone');
    }, variant: shellPlatform);

    testWidgets('someone who uses an unfinished layout sees it selected', (
      tester,
    ) async {
      await _start(
        tester,
        prefs: {..._experimental, 'layout_desktop': 'explorer'},
        overrides: [lookStatusProvider.overrideWithValue(_unfinished)],
      );
      await _openFromSettings(tester);
      expect(_selected(tester), 'Windows Style');
      expect(find.text('What you use now'), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('a row that gets its own layout asks again, with it selected '
        'for those who had picked the row', (tester) async {
      await _start(
        tester,
        start: const LookStart(isNew: false, seen: 1),
        confirmed: true,
        prefs: {'skin': 'macos'},
        overrides: [
          lookRowsProvider.overrideWithValue(futureRows),
          lookSystemProvider.overrideWithValue(LookSystem.macos),
        ],
      );
      expect(find.text('Arranged like the Finder.'), findsOneWidget);
      expect(find.text('Suggested'), findsOneWidget);
      expect(_selected(tester), 'macOS Style');
      expect(find.text('What you use now'), findsNothing);
      await _tap(tester, _keep);
      expect(await _stored(), {
        ..._experimental,
        'skin': 'macos',
        kLookSeenKey: 2,
      });
      expect(_app(tester).read(currentLookProvider), (
        layout: AppLayout.airclone,
        skin: Skin.macos,
      ));
    }, variant: shellPlatform);
  });

  group('trying it on', () {
    testWidgets('the app changes at once and nothing is stored', (
      tester,
    ) async {
      await _start(
        tester,
        confirmed: true,
        // Someone who has the Airclone design still finds it.
        prefs: {'skin': 'airclone', 'themeMode': 'dark'},
      );
      expect(_selected(tester), 'Airclone');
      final before = await _stored();
      BuildContext home() => tester.element(find.byType(HomeScreen));

      await _tap(tester, _card('macOS Style'));
      expect(AircloneTheme.chromeOf(home()), same(SkinChrome.macos));
      await _tap(tester, _card('Airclone'));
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

    testWidgets('only what was changed is stored', (tester) async {
      // A layout of a newer version is changed too: it would come back later.
      for (final layout in [null, 'later']) {
        await _start(
          tester,
          confirmed: true,
          prefs: {'skin': 'gnome', 'layout_desktop': ?layout},
        );
        await _tap(tester, _card('macOS Style'));
        await _tap(tester, _use);
        expect(await _stored(), {
          ..._experimental,
          'skin': 'macos',
          if (layout != null) 'layout_desktop': 'airclone',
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
          confirmed: true,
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
          confirmed: true,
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
      await _start(
        tester,
        start: const LookStart(isNew: false, seen: 1),
        confirmed: true,
      );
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
        'without them', (tester) async {
      await _start(
        tester,
        start: const LookStart(isNew: false, seen: 1),
        confirmed: true,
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
      expect(c.read(windowTabsProvider).enabled, isFalse);
      await _press(tester, LogicalKeyboardKey.escape);
      expect(c.read(windowTabsProvider), before);
    }, variant: shellPlatform);

    testWidgets('keeping Explorer keeps every tab', (tester) async {
      await _start(
        tester,
        start: const LookStart(isNew: false, seen: 1),
        confirmed: true,
      );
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
        await _start(tester, confirmed: true);
        expect(_page, findsNothing);
        expect(await _stored(), _experimental);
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
        await _start(tester, confirmed: true);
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
        confirmed: true,
        // What they have is on, so the shell behind it stays.
        prefs: {'skin': 'airclone'},
        phase: EnginePhase.needsPassword,
      );
      expect(_page, findsOneWidget);
      final field = find.byType(EditableText, skipOffstage: false);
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
      await _start(
        tester,
        start: _new,
        confirmed: true,
        phase: EnginePhase.notInstalled,
      );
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
    await _start(tester, start: _new, confirmed: true);
    List<Rect> places() => [
      tester.getRect(find.byType(FilledButton)),
      tester.getRect(find.byTooltip('Close')),
      for (final name in ['Windows Style', 'macOS Style', 'Linux Style'])
        tester.getRect(_card(name)),
    ];
    final before = places();
    for (final name in ['macOS Style', 'Linux Style', 'Windows Style']) {
      await _tap(tester, _card(name));
      expect(places(), before, reason: name);
    }
  }, variant: shellPlatform);

  testWidgets('a click takes the keyboard along', (tester) async {
    await _start(tester, confirmed: true);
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
        await _start(
          tester,
          start: _new,
          confirmed: true,
          size: size,
          textScale: 1,
        );
        final order = <String>[];
        for (var i = 0; i < 20; i++) {
          await _press(tester, LogicalKeyboardKey.tab);
          final on = FocusManager.instance.primaryFocus!.context!;
          final card = on.findAncestorWidgetOfExactType<LookLayoutCard>();
          order.add(card?.row.name ?? 'other');
          if (on.findAncestorWidgetOfExactType<FilledButton>() != null) break;
        }
        expect(order.last, 'other');
        expect(order, containsAll(['macOS Style', 'Linux Style']));
      }, variant: shellPlatform);
    }

    testWidgets('the button gets a line around it', (tester) async {
      await _start(tester, confirmed: true);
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
      await _start(tester, start: _new, confirmed: true);
      // The first arrow already moves away from the selected card.
      await _press(tester, LogicalKeyboardKey.arrowRight);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(_selected(tester), 'macOS Style');
      expect(find.byType(ClassicShell), findsOneWidget);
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
        overrides: [
          lookStatusProvider.overrideWithValue(
            (_, _) => LayoutStatus.confirmed,
          ),
          lookSystemProvider.overrideWithValue(LookSystem.android),
        ],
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
      expect(_selected(tester), 'macOS Style');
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

    testWidgets('a television as it is today, without the Explorer layout', (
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
      // Not asked before Windows Style is finished there, but free to look.
      expect(_page, findsNothing);
      await _openFromSettings(tester);
      bool on(Finder what) {
        final at = FocusManager.instance.primaryFocus?.context;
        final target = tester.element(what);
        var found = false;
        at?.visitAncestorElements((e) => !(found = e == target));
        return found;
      }

      expect(_offered(tester), ['macOS Style', 'Linux Style', 'Airclone']);
      expect(on(_card('Airclone')), isTrue);
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      expect(on(_card('Linux Style')), isTrue);
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      expect(on(_card('macOS Style')), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.select, platform: 'android');
      await tester.pumpAndSettle();
      expect(_app(tester).read(lookPreviewProvider)!.skin, Skin.macos);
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
      // Keep what I have now is beside it.
      if (!on(button)) await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(on(button), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.select, platform: 'android');
      await tester.pumpAndSettle();
      expect(_page, findsNothing);
      // That was not the question everybody gets once.
      expect(await _stored(), {'skin': 'macos'});
    }, variant: shellPlatform);

    testWidgets('a screen reader hears one named choice at a time', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _start(tester, confirmed: true);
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
      await _start(tester, confirmed: true);
      final route = ModalRoute.of(tester.element(_page))! as TransitionRoute;
      expect(route.transitionDuration, Duration.zero);
    }, variant: shellPlatform);
  });

  testWidgets('a device that changes form changes what is on offer', (
    tester,
  ) async {
    await _start(tester, confirmed: true, size: const Size(800, 800));
    await _tap(tester, _card('Windows Style'));
    expect(find.byType(ExplorerShell), findsOneWidget);
    final form = _app(tester).read(deviceFormProvider.notifier) as _Form;
    form.turnInto(DeviceForm.phone);
    await tester.pumpAndSettle();
    final offered = AppLayout.explorer.isAvailableOn(
      DeviceForm.phone,
      showExperimental: true,
    );
    expect(_card('Windows Style'), offered ? findsOneWidget : findsNothing);
    if (!offered) expect(_selected(tester), 'Airclone');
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
    for (final what in [_keep, _use, find.text('Selected: Windows Style')]) {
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
      for (final row in kLookRows) tester.getRect(find.text(row.sentence)).top,
    }, hasLength(1));
  }, variant: shellPlatform);

  testWidgets('closing it over the Explorer layout, with a screen reader', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _start(
      tester,
      confirmed: true,
      prefs: const {'layout_desktop': 'explorer'},
    );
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
        for (final name in [
          'Windows Style',
          'macOS Style',
          'Linux Style',
          'Airclone',
        ]) {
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
        lookStatusProvider.overrideWithValue((_, _) => LayoutStatus.confirmed),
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
