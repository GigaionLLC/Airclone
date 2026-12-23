import 'dart:async';

import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/thumbnail_load.dart';
import 'package:airclone/src/state/thumbnail_prefs.dart';
import 'package:airclone/src/state/thumbnail_rule.dart';
import 'package:airclone/src/state/thumbnail_service.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/command_menus.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/commands/thumbnail_commands.dart';
import 'package:airclone/src/ui/explorer/explorer_status_bar.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/thumbnail_load_status.dart';
import 'package:airclone/src/ui/thumbnail_settings.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/mac_touch_rig.dart' show FakeDevice;
import 'support/real_work.dart' hide pass;
import 'support/real_work.dart' as real show pass;
import 'support/shell_harness.dart';
import 'support/slow_cloud.dart';
import 'support/thumb_harness.dart' show useTempCacheDir;

/// Where people find the choices about thumbnails, and what they say.
void main() {
  CommandScope scope(Shell shell, {CommandPlace? place, EntryLoc? clicked}) {
    final element = shell.tester.element(find.byType(HomeScreen));
    return CommandScope(
      element,
      element as WidgetRef,
      place: place,
      clicked: clicked,
    );
  }

  List<String> menu(CommandScope s) => [
    for (final g in menuGroups(s, AppCommands.thumbnails.children!(s)))
      for (final c in g) '${c.isOn?.call(s) ?? false ? '* ' : ''}${c.label(s)}',
  ];
  ThumbnailPrefs prefs(Shell shell) =>
      shell.container.read(thumbnailPrefsProvider);

  const box = CommandPlace(PlaceKind.cloud, kBox);
  final disk = CommandPlace(PlaceKind.disk, kDisk.remote);

  testWidgets('each place has its own choice, in the menu of the place', (
    t,
  ) async {
    final shell = await pumpShell(t, prefs: {'thumb_disabled': '["box:"]'});
    expect(menu(scope(shell)), [
      'In work',
      '* Pictures and videos',
      'Pictures only',
      'Off, show icons',
      'Load all in this folder…',
      'Load missing thumbnails',
      'Make thumbnails again',
    ]);
    // What an older version saved as off.
    expect(menu(scope(shell, place: box)), [
      'In box',
      'Pictures and videos',
      'Pictures only',
      '* Off, show icons',
    ]);
    expect(menu(scope(shell, place: disk)), [
      'On this computer',
      '* Pictures and videos',
      'Pictures only',
      'Off, show icons',
      'Load missing thumbnails',
      'Make thumbnails again',
    ]);
    for (final (place, there) in [
      (box, true),
      (disk, true),
      (CommandPlace(PlaceKind.location, kLocation.remote), true),
      (const CommandPlace(PlaceKind.favorite, kBox, path: 'a'), false),
    ]) {
      final s = scope(shell, place: place);
      expect(
        [
          for (final g in menuGroups(s, CommandMenus.place)) ...g,
        ].contains(AppCommands.thumbnails),
        there,
        reason: '${place.kind}',
      );
    }

    await ThumbnailCommands.choices[1].call(scope(shell, place: box));
    await ThumbnailCommands.choices[2].call(scope(shell, place: disk));
    expect(prefs(shell).choiceFor('box:'), ThumbChoice.pictures);
    expect(prefs(shell).choiceFor('work:'), ThumbChoice.all);
    expect(prefs(shell).choiceFor(kThisComputer), ThumbChoice.off);
    // One choice for the whole computer.
    expect(thumbnailsOn(kLocation.remote, prefs(shell)), isFalse);
  }, variant: shellPlatform);

  testWidgets('a phone is not called a computer', (t) async {
    final shell = await pumpShell(
      t,
      overrides: [
        deviceFormProvider.overrideWith(() => FakeDevice(DeviceForm.phone)),
      ],
    );
    final s = scope(shell, place: disk);
    expect(menu(s).first, 'On this phone');
    expect(
      ThumbnailCommands.scope.blocked(s),
      'Each remote has its own choice, and so has this phone',
    );
  }, variant: shellPlatform);

  testWidgets('the menu says what overrules the choice', (t) async {
    final shell = await pumpShell(
      t,
      overrides: [mobileDataProvider.overrideWith(_Mobile.new)],
    );
    expect(menu(scope(shell)).first, 'Saving mobile data');
    expect(menu(scope(shell, place: disk)).first, 'On this computer');
    expect(ThumbnailCommands.scope.blocked(scope(shell)), isNotNull);
    await ThumbnailCommands.never.call(scope(shell));
    expect(menu(scope(shell)), [
      'Off everywhere (Settings)',
      '* Pictures and videos',
      'Pictures only',
      'Off, show icons',
    ]);
    expect(menu(scope(shell, place: disk)).first, 'Off everywhere (Settings)');
  }, variant: shellPlatform);

  testWidgets('"Show thumbnail" is there for what is not loaded unasked', (
    t,
  ) async {
    final cloud = _Cloud();
    final shell = await pumpShell(t, client: cloud);
    String? label(String name) {
      final st = shell.state(0);
      final s = scope(
        shell,
        clicked: EntryLoc(
          parentPath: '',
          file: st.entries.firstWhere((e) => e.name == name),
          siblings: st.entries,
          visibleSiblings: st.entries,
        ),
      );
      return AppCommands.showThumbnail.applies(s)
          ? AppCommands.showThumbnail.label(s)
          : null;
    }

    expect(label('large.jpg'), 'Show thumbnail (downloads 38 MB)');
    expect(label('unknown.jpg'), 'Show thumbnail (downloads it)');
    expect(label('p0.jpg'), isNull);
    expect(label('film.mp4'), isNull);
    expect(label('drawing.svg'), isNull);
    expect(label('huge.png'), isNull, reason: 'over 128 MB, asked or not');
    await t.pumpWidget(const SizedBox());
  }, variant: shellPlatform);

  Future<void> loadAll(
    WidgetTester t,
    Future<void> Function(Shell shell, _Cloud cloud) body, {
    Map<String, Object> saved = const {},
  }) async {
    final cloud = _Cloud();
    await http.runWithClient(() async {
      useTempCacheDir();
      final shell = await pumpShell(t, client: cloud, prefs: saved);
      final container = shell.container;
      watchThumbnails(container, cloud.files);
      // A test that fails leaves here too, and the next one must not wait for it.
      addTearDown(() => unwatch(container));
      await body(shell, cloud);
      await finishRealWork(t, writes: true);
      unwatch(container);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 3));
    }, () => cloud.files.web);
  }

  /// Lets [times] tenths of a second pass in the app.
  Future<void> pass(WidgetTester t, [int times = 10]) => real.pass(
    t,
    times,
    const Duration(milliseconds: 100),
    real: const Duration(milliseconds: 3),
  );

  /// Waits for one that depends on files the thumbnail queue does not read.
  Future<void> appears(WidgetTester t, String text) => untilReally(
    t,
    'waiting for "$text"',
    () => find.text(text).evaluate().isNotEmpty,
  );

  testWidgets('"Load all" asks, with the count and the size', (t) async {
    await loadAll(t, (shell, cloud) async {
      final s = scope(shell);
      final done = Future.value(ThumbnailCommands.loadAll.call(s));
      await pass(t, 60);
      // 30 photos of 4 MB and a video; not what is too large or no picture.
      expect(find.text('Load 31 thumbnails?'), findsOneWidget);
      expect(
        find.text(
          'This downloads up to 120 MB from work, and part of 1 video.',
        ),
        findsOneWidget,
      );
      await t.tap(find.text('Cancel'));
      await pass(t);
      await done;
      expect(cloud.files.fetched, isEmpty);
      expect(shell.container.read(thumbnailLoadProvider), isNull);
    });
  }, variant: shellPlatform);

  testWidgets('"Load all" counts in the status bar, and Stop stops it', (
    t,
  ) async {
    await loadAll(t, saved: {'thumb_pictures_only': '["work:"]'}, (
      shell,
      cloud,
    ) async {
      cloud.files.takes = (_) => const Duration(seconds: 1);
      unawaited(Future.value(ThumbnailCommands.loadAll.call(scope(shell))));
      await pass(t);
      expect(find.text('Load 30 thumbnails?'), findsOneWidget);
      await t.tap(find.widgetWithText(FilledButton, 'Load'));
      // Each photo takes a second.
      await pass(t, 8);
      expect(find.text('Thumbnails 0 of 30'), findsOneWidget);
      await pass(t, 17);
      expect(find.textContaining(' of 30'), findsOneWidget);
      expect(find.text('Thumbnails 0 of 30'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      await t.tap(find.text('Stop'));
      await pass(t);
      final n = cloud.files.fetched.length;
      expect(n, inExclusiveRange(3, 30));
      expect(find.textContaining(' of 30'), findsNothing);
      await pass(t, 30);
      expect(cloud.files.fetched, hasLength(n));
      expect(cloud.files.now, 0);
    });
  }, variant: shellPlatform);

  testWidgets('the Explorer status bar has room for it, or makes it', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    for (final width in [1100.0, 700.0, 480.0]) {
      t.view.physicalSize = Size(width, 200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          overrides: [thumbnailLoadProvider.overrideWith(_Loading.new)],
          child: MaterialApp(
            theme: AppTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(.5)),
              child: child!,
            ),
            home: const Scaffold(body: ExplorerStatusBar()),
          ),
        ),
      );
      await t.pump();
      expect(t.takeException(), isNull, reason: '$width');
      expect(find.text('Thumbnails 214 of 1,912'), findsOneWidget);
      await t.tap(find.byTooltip('Stop loading thumbnails'));
      await t.pump();
      expect(find.byType(ThumbnailLoadStatus), findsOneWidget);
      expect(find.text('Stop'), findsNothing);
      await t.pumpWidget(const SizedBox());
    }
  }, variant: shellPlatform);

  group('Settings', () {
    Future<ProviderContainer> pump(WidgetTester t, Widget child) async {
      SharedPreferences.setMockInitialValues({});
      useTempCacheDir();
      await t.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(body: SingleChildScrollView(child: child)),
          ),
        ),
      );
      await pass(t);
      return ProviderScope.containerOf(t.element(find.byWidget(child)));
    }

    testWidgets('has the five rows, and they work', (t) async {
      final c = await pump(
        t,
        const ThumbnailSettingsSection(asksMobileData: true),
      );
      ThumbnailPrefs now() => c.read(thumbnailPrefsProvider);
      const nothing = '0 B of 1.0 GB. Encrypted, and the oldest go first.';
      await appears(t, nothing);
      expect(find.text('Keep in memory only'), findsOneWidget);

      Finder switchOf(String title) => find.descendant(
        of: find
            .ancestor(of: find.text(title), matching: find.byType(Row))
            .first,
        matching: find.byType(Switch),
      );
      await t.tap(switchOf('Save mobile data'));
      await pass(t);
      expect(now().saveMobileData, isFalse);
      await t.tap(find.text('On this computer'));
      await pass(t);
      await t.tap(find.text('Everywhere').last);
      await pass(t);
      expect(now().folders, FolderPictures.everywhere);
      await t.tap(switchOf('Always show icons, never thumbnails'));
      await pass(t);
      expect(now().never, isTrue);
      await t.tap(find.text('Clear'));
      await t.pump();
      expect(find.text('Clearing…'), findsOneWidget);
      await appears(t, 'Clear');
      await appears(t, nothing);
    }, variant: shellPlatform);

    testWidgets('Clear is finished though Settings is closed meanwhile', (
      t,
    ) async {
      SharedPreferences.setMockInitialValues({});
      useTempCacheDir();
      late _Files files;
      final c = ProviderContainer(
        overrides: [
          thumbnailServiceProvider.overrideWith((ref) => files = _Files(ref)),
        ],
      );
      addTearDown(c.dispose);
      Widget app(Widget child) => UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: child),
        ),
      );
      await t.pumpWidget(app(const ThumbnailSettingsSection()));
      await t.tap(find.text('Clear'));
      await t.pumpWidget(app(const SizedBox()));
      await untilReally(
        t,
        'waiting for the pictures in memory to go',
        () => files.cleared,
      );
    }, variant: shellPlatform);

    testWidgets('is a group of its own, after Appearance', (t) async {
      useTempCacheDir();
      await pumpShell(t);
      unawaited(
        showDialog<void>(
          context: t.element(find.byType(HomeScreen)),
          builder: (_) => const SettingsDialog(),
        ),
      );
      await pass(t);
      double top(String text) => t.getTopLeft(find.text(text)).dy;
      expect(top('THUMBNAILS AND PREVIEWS'), greaterThan(top('APPEARANCE')));
      expect(top('THUMBNAILS AND PREVIEWS'), lessThan(top('TRAY')));
      expect(find.text('Save mobile data'), findsNothing, reason: 'a desktop');
      expect(find.text('Keep cache in memory only'), findsNothing);
    }, variant: shellPlatform);
  });
}

/// Notices when the pictures in memory go.
class _Files extends ThumbnailService {
  _Files(super.ref);
  bool cleared = false;

  @override
  void clearMemoryCache() {
    cleared = true;
    super.clearMemoryCache();
  }
}

class _Mobile extends MobileData {
  @override
  bool build() => true;
}

class _Loading extends ThumbnailLoader {
  @override
  ThumbLoadProgress? build() => const ThumbLoadProgress(214, 1912);
  @override
  void stop() => state = null;
}

/// A shell's engine with a folder of pictures, whose files come from [files].
class _Cloud extends ShellClient {
  _Cloud() {
    files.photos(30);
    folders = {
      '': [
        ...files.folders['']!,
        files.entry('film.mp4', size: 900 * SlowCloud.mb),
        files.entry('large.jpg', size: 38 * SlowCloud.mb),
        files.entry('huge.png', size: 200 * SlowCloud.mb),
        files.entry('unknown.jpg', size: -1),
        files.entry('drawing.svg'),
        files.entry('notes.txt'),
      ],
    };
  }
  final files = SlowCloud();

  @override
  ObjectRef objectRef(String fs, String remote) => files.objectRef(fs, remote);
}
