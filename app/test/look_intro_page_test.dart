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

import 'package:airclone/src/state/settings_controller.dart';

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
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'look_intro_test.dart' show confirmedOnDesktop, futureRow;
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

Finder _card(AppLayout layout) => find.byWidgetPredicate(
  (w) => w is LookLayoutCard && w.row.layout == layout,
);

bool _selected(WidgetTester tester, AppLayout layout) =>
    tester.widget<LookLayoutCard>(_card(layout)).selected;

Finder _tile(String label) =>
    find.byWidgetPredicate((w) => w is LookTile && w.label == label);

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

    testWidgets('a new user: the suggestion is on, and closing is as before', (
      tester,
    ) async {
      await _start(tester, start: _new, confirmed: true);
      expect(find.text('Choose how Airclone looks'), findsOneWidget);
      expect(find.text('Suggested for Windows'), findsOneWidget);
      expect(find.text('What you use now'), findsNothing);
      expect(_selected(tester, AppLayout.explorer), isTrue);
      expect(find.byType(ExplorerShell), findsOneWidget);
      expect(find.text('Use this look'), findsOneWidget);

      await _tap(tester, find.byTooltip('Close without changing anything'));
      expect(_page, findsNothing);
      expect(find.byType(ClassicShell), findsOneWidget);
      expect(await _stored(), {..._experimental, kLookSeenKey: 1});
    }, variant: shellPlatform);

    testWidgets('a new user who agrees gets the suggestion for good', (
      tester,
    ) async {
      await _start(tester, start: _new, confirmed: true);
      await _tap(tester, find.text('Use this look'));
      expect(_page, findsNothing);
      expect(find.byType(ExplorerShell), findsOneWidget);
      expect(_app(tester).read(lookPreviewProvider), isNull);
      expect(await _stored(), {
        ..._experimental,
        'layout_desktop': 'explorer',
        kLookSeenKey: 1,
      });
    }, variant: shellPlatform);

    testWidgets('an existing user on Windows: Explorer is on, and what they '
        'have is one press away', (tester) async {
      final prefs = {'skin': 'gnome', 'themeMode': 'dark'};
      await _start(tester, confirmed: true, prefs: prefs);
      expect(find.text('New: choose how Airclone looks'), findsOneWidget);
      expect(find.text('What you use now'), findsOneWidget);
      expect(find.text('Suggested for Windows'), findsOneWidget);
      expect(_selected(tester, AppLayout.explorer), isTrue);
      expect(find.byType(ExplorerShell), findsOneWidget);
      expect(_app(tester).read(lookPreviewProvider)?.skin, Skin.windows);
      expect(tester.widget<LookTile>(_tile('Dark')).selected, isTrue);
      expect(find.text('Use this look'), findsOneWidget);
      // Nothing is stored by showing it.
      expect(await _stored(), {..._experimental, ...prefs});

      await _tap(tester, _card(AppLayout.airclone));
      expect(tester.widget<LookTile>(_tile('Linux (GNOME)')).selected, isTrue);
      await _tap(tester, find.text('Keep my look'));
      expect(await _stored(), {..._experimental, ...prefs, kLookSeenKey: 1});
      expect(find.byType(ClassicShell), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('an existing user on Windows who agrees gets Explorer, and '
        'keeps their skin for the Airclone layout', (tester) async {
      final prefs = {'skin': 'gnome', 'themeMode': 'dark'};
      await _start(tester, confirmed: true, prefs: prefs);
      await _tap(tester, find.text('Use this look'));
      expect(find.byType(ExplorerShell), findsOneWidget);
      expect(await _stored(), {
        ..._experimental,
        ...prefs,
        'layout_desktop': 'explorer',
        kLookSeenKey: 1,
      });
    }, variant: shellPlatform);

    testWidgets('a layout someone picked before is on, not the suggestion', (
      tester,
    ) async {
      for (final picked in ['airclone', 'later']) {
        final prefs = {'layout_desktop': picked};
        await _start(tester, confirmed: true, prefs: prefs);
        expect(_selected(tester, AppLayout.airclone), isTrue, reason: picked);
        expect(_app(tester).read(lookPreviewProvider), isNull);
        await _tap(tester, find.text('Keep my look'));
        expect(await _stored(), {..._experimental, ...prefs, kLookSeenKey: 1});
        await tester.pumpWidget(const SizedBox());
      }
    }, variant: shellPlatform);

    testWidgets('opened from Settings, what they have is on', (tester) async {
      await _start(tester, start: null, confirmed: true);
      final home = tester.element(find.byType(HomeScreen));
      showLookIntro(home, LookIntroReason.settings).ignore();
      await tester.pumpAndSettle();
      expect(_selected(tester, AppLayout.airclone), isTrue);
      expect(_selected(tester, AppLayout.explorer), isFalse);
      expect(find.text('Keep my look'), findsOneWidget);
    }, variant: shellPlatform);

    for (final system in [LookSystem.macos, LookSystem.linux]) {
      testWidgets('an existing user on ${system.label}: what they have is on, '
          'and stays', (tester) async {
        final prefs = {'skin': 'gnome', 'themeMode': 'dark'};
        await _start(
          tester,
          confirmed: true,
          prefs: prefs,
          overrides: [lookSystemProvider.overrideWithValue(system)],
        );
        expect(_selected(tester, AppLayout.airclone), isTrue);
        expect(_app(tester).read(lookPreviewProvider), isNull);
        await _tap(tester, find.text('Keep my look'));
        expect(await _stored(), {..._experimental, ...prefs, kLookSeenKey: 1});
        expect(find.byType(ClassicShell), findsOneWidget);
      }, variant: shellPlatform);
    }

    for (final skin in Skin.values) {
      testWidgets('an existing user in ${skin.label} looks the same after '
          'keeping it or closing the page', (tester) async {
        for (final out in ['button', 'escape']) {
          final prefs = {'skin': skin.name, 'themeMode': 'light'};
          await _start(tester, confirmed: true, prefs: prefs);
          void same() {
            final home = tester.element(find.byType(HomeScreen));
            expect(find.byType(ClassicShell), findsOneWidget);
            expect(_app(tester).read(shownSkinProvider), skin);
            expect(Theme.of(home).brightness, Brightness.light);
            expect(_app(tester).read(lookPreviewProvider), isNull);
          }

          expect(find.byType(ExplorerShell), findsOneWidget);
          if (out == 'button') {
            await _tap(tester, _card(AppLayout.airclone));
            await _tap(tester, find.text('Keep my look'));
          } else {
            await _press(tester, LogicalKeyboardKey.escape);
          }
          expect(_page, findsNothing);
          same();
          expect(await _stored(), {
            ..._experimental,
            ...prefs,
            kLookSeenKey: 1,
          });
          await tester.pumpWidget(const SizedBox());
        }
      }, variant: shellPlatform);
    }

    testWidgets('unfinished layouts only for those who asked to see them', (
      tester,
    ) async {
      await _start(tester, start: _new);
      expect(find.byType(LookLayoutCard), findsNothing);
      expect(find.text('Skin'), findsOneWidget);
      expect(find.text('Theme'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      await _start(tester, start: _new, prefs: _experimental);
      expect(find.text('Experimental'), findsOneWidget);
      // Not beside a card that says it is arranged like Windows Explorer.
      expect(find.textContaining('Suggested for'), findsNothing);
      expect(_selected(tester, AppLayout.airclone), isTrue);
    }, variant: shellPlatform);

    testWidgets('a layout that is one row in the table is on the page', (
      tester,
    ) async {
      await _start(
        tester,
        start: const LookStart(isNew: false, seen: 1),
        confirmed: true,
        overrides: [
          lookRowsProvider.overrideWithValue([kLookRows.first, futureRow]),
          lookSystemProvider.overrideWithValue(LookSystem.macos),
        ],
      );
      expect(find.text('Arranged like the Finder.'), findsOneWidget);
      expect(find.text('Suggested for macOS'), findsOneWidget);
      expect(
        find.descendant(
          of: _card(futureRow.layout),
          matching: find.byType(LookPreviewPicture),
        ),
        findsOneWidget,
      );
      await _tap(tester, _card(futureRow.layout));
      await _tap(tester, find.text('Use this look'));
      final stored = await _stored();
      expect(stored['layout_desktop'], futureRow.layout.name);
      expect(stored[kLookSeenKey], 2);
    }, variant: shellPlatform);
  });

  group('trying it on', () {
    testWidgets('layout, skin and theme change at once and are not stored', (
      tester,
    ) async {
      await _start(tester, confirmed: true, prefs: {'skin': 'gnome'});
      final before = await _stored();
      BuildContext home() => tester.element(find.byType(HomeScreen));

      await _tap(tester, _card(AppLayout.airclone));
      await _tap(tester, _tile('Dark'));
      await _tap(tester, _tile('macOS Finder'));
      expect(Theme.of(home()).brightness, Brightness.dark);
      expect(AircloneTheme.chromeOf(home()), same(SkinChrome.macos));
      await _tap(tester, _card(AppLayout.explorer));
      expect(find.byType(ExplorerShell), findsOneWidget);
      expect(find.text('Skin'), findsNothing);
      await _tap(tester, _card(AppLayout.airclone));
      // The skin picked for a layout comes back with it.
      expect(tester.widget<LookTile>(_tile('macOS Finder')).selected, isTrue);
      await _tap(tester, _card(AppLayout.explorer));
      expect(await _stored(), before);

      await _press(tester, LogicalKeyboardKey.escape);
      expect(_page, findsNothing);
      expect(find.byType(ClassicShell), findsOneWidget);
      expect(Theme.of(home()).brightness, Brightness.light);
      expect(AircloneTheme.chromeOf(home()), same(SkinChrome.gnome));
      expect(await _stored(), {...before, kLookSeenKey: 1});
    }, variant: shellPlatform);

    testWidgets('only what was changed is stored', (tester) async {
      await _start(tester, prefs: {'skin': 'gnome', 'layout_desktop': 'later'});
      await _tap(tester, _tile('Light'));
      await _tap(tester, find.text('Use this look'));
      expect(await _stored(), {
        'skin': 'gnome',
        'layout_desktop': 'later',
        'themeMode': 'light',
        kLookSeenKey: 1,
      });
      expect(
        _app(tester).read(settingsControllerProvider).themeMode,
        ThemeMode.light,
      );
    }, variant: shellPlatform);

    for (final (how, end) in <(String, Future<void> Function(WidgetTester))>[
      ('closing', (t) => _press(t, LogicalKeyboardKey.escape)),
      (
        'choosing Airclone again',
        (t) async {
          await _tap(t, _card(AppLayout.airclone));
          await _tap(t, _tile('Dark'));
          await _tap(t, find.text('Use this look'));
        },
      ),
    ]) {
      testWidgets('$how gives both panes their own tabs back', (tester) async {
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
        await _tap(tester, _card(AppLayout.explorer));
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
        await tester.tap(_card(AppLayout.explorer));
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
        await _tap(tester, _card(AppLayout.explorer));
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
      await _tap(tester, _card(AppLayout.explorer));
      tester.view.physicalSize = const Size(500, 500);
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.escape);
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();
      expect(find.byType(ClassicShell), findsOneWidget);
      expect(_panes(c), before);
    }, variant: shellPlatform);

    testWidgets('Explorer users keep their window tabs when trying Airclone', (
      tester,
    ) async {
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
      await _tap(tester, _card(AppLayout.airclone));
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
      await _tap(tester, _card(AppLayout.explorer));
      final trying = c.read(windowTabsProvider);
      await _tap(tester, find.text('Use this look'));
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
      await _start(tester, phase: EnginePhase.needsPassword);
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
      await _start(tester, start: _new, phase: EnginePhase.notInstalled);
      expect(_page, findsOneWidget);
      await _tap(tester, find.text('Use this look'));
      expect(find.text('Set up the rclone engine'), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('from Settings, by its button', (tester) async {
      await _start(tester, start: null);
      showSettingsDialog(tester.element(find.byType(HomeScreen)));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Choose your look…'));
      expect(find.text('Choose how Airclone looks'), findsOneWidget);
      expect(find.text('Keep my look'), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.escape);
      expect(_page, findsNothing);
      expect(find.byType(SettingsDialog), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('a second press closes nothing behind it', (tester) async {
      await _start(tester, start: null);
      showSettingsDialog(tester.element(find.byType(HomeScreen)));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Choose your look…'));
      final button = tester.widget<FilledButton>(
        find.descendant(of: _page, matching: find.byType(FilledButton)),
      );
      button.onPressed!();
      button.onPressed!();
      await tester.pumpAndSettle();
      expect(_page, findsNothing);
      expect(find.byType(SettingsDialog), findsOneWidget);
    }, variant: shellPlatform);
  });

  group('without a mouse', () {
    testWidgets('all of it with the keyboard', (tester) async {
      await _start(tester, start: _new, confirmed: true);
      // The first arrow already moves away from the selected card.
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(_selected(tester, AppLayout.airclone), isTrue);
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
          lookSystemProvider.overrideWithValue(LookSystem.other),
        ],
      );
      Type? focused() {
        final at = FocusManager.instance.primaryFocus?.context;
        if (at == null) return null;
        for (final type in [LookLayoutCard, LookTile, FilledButton]) {
          var found = false;
          at.visitAncestorElements((e) {
            found = e.widget.runtimeType == type;
            return !found && e.widget is! LookIntroPage;
          });
          if (found) return type;
        }
        return null;
      }

      expect(focused(), LookLayoutCard);
      expect(find.byTooltip('Close without changing anything'), findsNothing);
      final seen = <Type?>{};
      for (var i = 0; i < 5; i++) {
        seen.add(focused());
        await _press(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(seen, {LookLayoutCard, LookTile, FilledButton});
      expect(focused(), FilledButton);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_page, findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(await _stored(), {kLookSeenKey: 1});
    }, variant: shellPlatform);

    testWidgets('a television as it is today, with one layout', (tester) async {
      androidIsTelevision = true;
      await _start(
        tester,
        start: _new,
        form: DeviceForm.tv,
        size: const Size(960, 540),
        overrides: [lookSystemProvider.overrideWithValue(LookSystem.other)],
      );
      bool on(Finder what) {
        final at = FocusManager.instance.primaryFocus?.context;
        final target = tester.element(what);
        var found = false;
        at?.visitAncestorElements((e) => !(found = e == target));
        return found;
      }

      expect(on(_tile('Airclone')), isTrue);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(on(_tile('Windows Explorer')), isTrue);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(on(_tile('macOS Finder')), isTrue);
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
      expect(on(button), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.select, platform: 'android');
      await tester.pumpAndSettle();
      expect(_page, findsNothing);
      expect(await _stored(), {'skin': 'macos', kLookSeenKey: 1});
    }, variant: shellPlatform);

    testWidgets('a screen reader hears one named choice at a time', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _start(tester, confirmed: true);
      final card = tester.getSemantics(
        find
            .descendant(
              of: _card(AppLayout.explorer),
              matching: find.byType(MergeSemantics),
            )
            .first,
      );
      expect(card.label, contains('Explorer'));
      expect(card.label, contains('Arranged like Windows Explorer.'));
      expect(card.label, contains('Suggested for Windows'));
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
    await _start(tester, prefs: _experimental, size: const Size(800, 800));
    await _tap(tester, _card(AppLayout.explorer));
    expect(find.byType(ExplorerShell), findsOneWidget);
    final form = _app(tester).read(deviceFormProvider.notifier) as _Form;
    form.turnInto(DeviceForm.phone);
    await tester.pumpAndSettle();
    final offered = AppLayout.explorer.isAvailableOn(
      DeviceForm.phone,
      showExperimental: true,
    );
    expect(_card(AppLayout.explorer), offered ? findsOneWidget : findsNothing);
    if (!offered) {
      expect(
        _app(tester).read(lookPreviewProvider)!.layout,
        AppLayout.airclone,
      );
      expect(find.text('Keep my look'), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  }, variant: shellPlatform);

  testWidgets('a tiny window with large text names what the button chooses', (
    tester,
  ) async {
    const size = Size(360, 300);
    await _pumpPage(tester, form: DeviceForm.desktop, size: size, textScale: 2);
    final named = find.text('Selected: Explorer');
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
        await _pumpPage(tester, form: form, size: size, textScale: scale);
        expect(tester.takeException(), isNull);
        final button = tester.getRect(find.byType(FilledButton));
        expect((Offset.zero & size).contains(button.center), isTrue);
        for (final target in [
          ...find.byType(LookChoice).evaluate(),
          ...find.byType(FilledButton).evaluate(),
        ]) {
          expect(target.size!.height, greaterThanOrEqualTo(48));
        }
        await _tap(tester, _tile('Dark'));
        expect(find.text('Use this look'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, variant: shellPlatform);
    }
  }
}

/// The page over nothing, with both layouts on offer.
Future<void> _pumpPage(
  WidgetTester tester, {
  required DeviceForm form,
  required Size size,
  required double textScale,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        deviceFormProvider.overrideWith(() => _Form(form)),
        lookSystemProvider.overrideWithValue(LookSystem.windows),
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
