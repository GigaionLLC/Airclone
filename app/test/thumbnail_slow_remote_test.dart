import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/cache_crypto.dart';
import 'package:airclone/src/state/cloud_placeholder.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/state/folder_preview.dart';
import 'package:airclone/src/state/thumbnail_disk.dart';
import 'package:airclone/src/state/thumbnail_load.dart';
import 'package:airclone/src/state/thumbnail_prefs.dart';
import 'package:airclone/src/state/thumbnail_queue.dart';
import 'package:airclone/src/state/thumbnail_reload.dart';
import 'package:airclone/src/state/thumbnail_rule.dart';
import 'package:airclone/src/state/thumbnail_service.dart';
import 'package:airclone/src/ui/browser_pane.dart' show buildThumbRequest;
import 'package:airclone/src/ui/commands/command.dart';
import 'package:airclone/src/ui/commands/thumbnail_commands.dart';
import 'package:airclone/src/ui/explorer/explorer_details_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_form.dart';
import 'package:airclone/src/ui/explorer/explorer_icons.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone/src/ui/thumbnail_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/explorer_shot.dart';
import 'support/slow_cloud.dart';
import 'support/thumb_harness.dart' show FakeEngine, useTempCacheDir;

/// What the thumbnails of the Explorer layout ask of a remote: how often, how
/// much at once, and for what. The size of every file is what its remote says;
/// "MB" printed here is downloads times that.
void main() {
  const mb = SlowCloud.mb;
  late Map<String, Object> saved;
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadExplorerFonts();
    saved = {};
  });

  Future<ProviderContainer> show(
    WidgetTester t,
    SlowCloud cloud, {
    ExplorerView view = ExplorerView.large,
    Remote remote = _cloud,
    double scale = 1,
    bool details = false,
    bool phone = false,
    List<Override> overrides = const [],
  }) async {
    SharedPreferences.setMockInitialValues(saved);
    final size = phone ? const Size(412, 760) : const Size(1280, 720);
    t.view.physicalSize = size * scale;
    t.view.devicePixelRatio = scale;
    addTearDown(t.view.reset);
    final k = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => FakeEngine(cloud)),
        ...overrides,
      ],
    );
    addTearDown(k.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: k,
        child: RepaintBoundary(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.build(Skin.windows, Brightness.light),
            home: ExplorerFormScope(
              fit: ExplorerFit.of(
                device: phone ? DeviceForm.phone : DeviceForm.desktop,
                window: size,
                touch: phone,
              ),
              child: Scaffold(
                body: Row(
                  children: [
                    Expanded(
                      child: ExplorerFileArea(
                        pane: 0,
                        onItemMenu: (_, _) {},
                        onFolderMenu: (_) {},
                      ),
                    ),
                    if (details)
                      const SizedBox(
                        width: 300,
                        child: ExplorerDetailsPane(width: 300),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    k.read(explorerViewProvider.notifier);
    unawaited(k.read(paneProvider(0).notifier).open(remote));
    await t.pump();
    await t.pump();
    k.read(explorerViewProvider.notifier).choose(0, view);
    await t.pump();
    return k;
  }

  /// Runs until nothing happens for four seconds of app time.
  Future<void> idle(WidgetTester t, SlowCloud cloud) async {
    var quiet = 0;
    var last = -1;
    for (var i = 0; i < 6000 && quiet < 40; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await t.pump(const Duration(milliseconds: 100));
      final n = cloud.fetched.length + cloud.listed.length;
      quiet = n == last && cloud.now == 0 ? quiet + 1 : 0;
      last = n;
    }
  }

  void withCloud(
    String name,
    Future<void> Function(WidgetTester t, SlowCloud cloud) body,
  ) => testWidgets(name, (t) async {
    final cloud = SlowCloud();
    await http.runWithClient(() async {
      useTempCacheDir();
      await body(t, cloud);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 3));
    }, () => cloud.web);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  int pictures() => find.byType(RawImage).evaluate().length;
  RawImage raw(WidgetTester t, int i) =>
      t.widget<RawImage>(find.byType(RawImage).at(i));

  Map<String, int> perFile(SlowCloud cloud) {
    final out = <String, int>{};
    for (final f in cloud.fetched) {
      out[f] = (out[f] ?? 0) + 1;
    }
    return out;
  }

  Future<void> seconds(WidgetTester t, int n) async {
    for (var i = 0; i < n * 2; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
      await t.pump(const Duration(milliseconds: 500));
    }
  }

  withCloud('90 seconds for each photo: one request, 4 at once, pictures', (
    t,
    cloud,
  ) async {
    cloud
      ..photos(8)
      ..takes = (_) => const Duration(seconds: 90);
    await show(t, cloud);
    await idle(t, cloud);
    debugPrint(
      'SLOW: ${cloud.fetched.length} requests for 8 photos, '
      '${cloud.peak} at once, ${pictures()} pictures',
    );
    expect(perFile(cloud).values, everyElement(1));
    expect(cloud.fetched, hasLength(8));
    expect(cloud.peak, 4);
    expect(cloud.stopped, isEmpty);
    expect(pictures(), 8);
  });

  withCloud('a remote that goes silent is asked once, until a refresh', (
    t,
    cloud,
  ) async {
    cloud
      ..photos(6)
      ..takes = (_) => null;
    final k = await show(t, cloud);
    await seconds(t, 19);
    expect(cloud.now, 4);
    await seconds(t, 40);
    expect(cloud.now, 0, reason: 'really stopped');
    expect(cloud.stopped, hasLength(6));
    expect(perFile(cloud).values, everyElement(1));
    expect(cloud.peak, 4);

    // Leaving and coming back does not ask again either.
    k.read(explorerViewProvider.notifier).choose(0, ExplorerView.details);
    await seconds(t, 2);
    k.read(explorerViewProvider.notifier).choose(0, ExplorerView.large);
    await seconds(t, 5);
    expect(cloud.fetched, hasLength(6));

    cloud.takes = (_) => const Duration(seconds: 1);
    k.read(thumbnailReloadProvider.notifier).refreshed();
    await idle(t, cloud);
    expect(cloud.fetched, hasLength(12));
    expect(pictures(), 6);
  });

  withCloud('scrolled away early, a download stops', (t, cloud) async {
    cloud
      ..photos(400)
      ..takes = (_) => const Duration(seconds: 60);
    await show(t, cloud);
    await seconds(t, 10);
    expect(cloud.now, 4);
    final first = [...cloud.fetched];
    final at = t.state<ScrollableState>(find.byType(Scrollable).first).position;
    at.jumpTo(at.maxScrollExtent);
    await seconds(t, 2);
    expect(cloud.stopped, unorderedEquals(first));
    expect(cloud.now, 4, reason: 'their places went to what is on screen');
  });

  withCloud('a remote that hangs holds up only itself', (t, cloud) async {
    cloud.takes = (path) =>
        path.startsWith('hung') ? null : const Duration(milliseconds: 20);
    final k = await show(t, cloud);
    final service = k.read(thumbnailServiceProvider);
    final queue = k.read(thumbQueueProvider);
    ThumbRequest ask(String name, String place) => ThumbRequest(
      url: 'http://127.0.0.1:1/$name',
      headers: const {},
      cacheKey: name,
      source: ThumbSource(place: place, local: place == kThisComputer),
    );
    for (var i = 0; i < 9; i++) {
      unawaited(service.load(ask('hung$i', 'cloud:'), want: queue.want()));
    }
    await seconds(t, 1);
    expect(cloud.now, 4);
    var here = false;
    var other = false;
    unawaited(
      service
          .load(ask('here', kThisComputer), want: queue.want())
          .then((b) => here = b != null),
    );
    unawaited(
      service
          .load(ask('other', 'other:'), want: queue.want())
          .then((b) => other = b != null),
    );
    await seconds(t, 2);
    expect((here, other), (true, true));
    await seconds(t, 70);
  });

  withCloud('folders of a remote: nothing by default, one picture if asked', (
    t,
    cloud,
  ) async {
    cloud.folders[''] = [
      for (var i = 0; i < 300; i++) cloud.entry('Album $i', dir: true),
    ];
    for (var i = 0; i < 300; i++) {
      cloud.photos(9, folder: 'Album $i');
    }
    final k = await show(t, cloud);
    cloud.reset();
    await idle(t, cloud);
    expect((cloud.listed.length, cloud.fetched.length), (0, 0));
    debugPrint('ALBUMS by default: 0 listings, 0 downloads');

    await k
        .read(thumbnailPrefsProvider.notifier)
        .setFolders(FolderPictures.everywhere);
    await idle(t, cloud);
    debugPrint(
      'ALBUMS everywhere: ${cloud.listed.length} listings, '
      '${cloud.fetched.length} downloads = ${cloud.fetched.length * 4} MB',
    );
    expect(cloud.fetched, hasLength(cloud.listed.length));
    expect(cloud.fetched, everyElement(endsWith('/p0.jpg')));
    expect(find.byType(FolderPicture), findsWidgets);
  });

  withCloud('nothing is downloaded that cannot be shown', (t, cloud) async {
    cloud.folders[''] = [
      cloud.entry('drawing.svg'),
      cloud.entry('camera.cr2'),
      cloud.entry('page.avif'),
      cloud.entry('large.jpg', size: 38 * mb),
      cloud.entry('unknown.jpg', size: -1),
      cloud.entry('fine.jpg'),
    ];
    final k = await show(
      t,
      cloud,
      overrides: [decodableKindsProvider.overrideWith(_NoKinds.new)],
    );
    await idle(t, cloud);
    expect(cloud.fetched, ['fine.jpg']);
    expect(
      find.byTooltip('Too large for an automatic thumbnail (38 MB)'),
      findsOneWidget,
    );

    // Asked for by name it comes, and only it.
    k.read(thumbnailOptInProvider.notifier).allow('cloud:', 'large.jpg');
    await idle(t, cloud);
    expect(cloud.fetched, ['fine.jpg', 'large.jpg']);
    expect(pictures(), 2);
  });

  withCloud('on mobile data small pictures load, and stored ones show', (
    t,
    cloud,
  ) async {
    cloud.folders[''] = [
      cloud.entry('large.jpg'),
      cloud.entry('small.jpg', size: mb ~/ 2),
      cloud.entry('film.mp4', size: 900 * mb),
    ];
    final k = await show(
      t,
      cloud,
      overrides: [mobileDataProvider.overrideWith(_Mobile.new)],
    );
    await idle(t, cloud);
    expect(cloud.fetched, ['small.jpg']);

    // Back on Wi-Fi the rest follows by itself, and stays.
    final network = k.read(mobileDataProvider.notifier) as _Mobile;
    await k
        .read(thumbnailPrefsProvider.notifier)
        .choose('cloud:', ThumbChoice.pictures);
    network.on = false;
    await network.check();
    await idle(t, cloud);
    expect(cloud.fetched, ['small.jpg', 'large.jpg']);
    network.on = true;
    await network.check();
    k.read(thumbnailServiceProvider).clearMemoryCache();
    k.read(explorerViewProvider.notifier).choose(0, ExplorerView.details);
    await idle(t, cloud);
    k.read(explorerViewProvider.notifier).choose(0, ExplorerView.medium);
    await idle(t, cloud);
    expect(cloud.fetched, hasLength(2));
    expect(pictures(), 2);
  });

  withCloud('nobody downloads before it is known whether this is mobile data', (
    t,
    cloud,
  ) async {
    cloud.photos(6);
    await show(
      t,
      cloud,
      overrides: [mobileDataProvider.overrideWith(_SlowToTell.new)],
    );
    await idle(t, cloud);
    expect(cloud.fetched, isEmpty);
  });

  withCloud('a folder keeps its picture on mobile data', (t, cloud) async {
    cloud.photos(3, folder: 'Album');
    saved = {'thumb_folder_pictures': 'everywhere'};
    final k = await show(
      t,
      cloud,
      overrides: [mobileDataProvider.overrideWith(_Mobile.new)],
    );
    final network = k.read(mobileDataProvider.notifier) as _Mobile;
    final covers = k.read(folderPreviewServiceProvider);
    const album = FolderCoverRequest(remote: _cloud, path: 'Album');
    Future<FolderCover?> look({bool force = false}) async {
      FolderCover? found;
      unawaited(() async {
        final known = await covers.cached(album);
        found = await covers.refresh(album, known: known, force: force);
      }());
      await idle(t, cloud);
      return found;
    }

    int listings() => cloud.listed.where((p) => p == 'Album').length;

    // Nothing is known about it yet: no picture, and no answer to keep either.
    expect(await look(), isNull);
    expect(await look(), isNull);
    expect(listings(), 1, reason: 'one listing is enough to know that');
    expect(cloud.fetched, isEmpty);

    network.on = false;
    expect((await look())?.png, isNotNull);
    expect(cloud.fetched, ['Album/p0.jpg']);

    network.on = true;
    expect((await look())?.png, isNotNull);
    expect((await look(force: true))?.png, isNotNull);
    expect(cloud.fetched, hasLength(1));
  });

  withCloud('"Pictures only" takes the pictures of videos away at once', (
    t,
    cloud,
  ) async {
    cloud.folders[''] = [cloud.entry('film.mp4'), cloud.entry('p0.jpg')];
    final k = await show(t, cloud, view: ExplorerView.details);
    final s = k.read(paneProvider(0));
    await t.runAsync(() async {
      final disk = k.read(thumbDiskProvider);
      for (final f in s.entries) {
        await disk.write(
          thumbCacheDirName,
          buildThumbRequest(s, cloud, f)!.cacheKey,
          'cloud',
          await _draw(64, 64),
        );
      }
      await disk.settled;
    });
    k.read(explorerViewProvider.notifier).choose(0, ExplorerView.large);
    await idle(t, cloud);
    expect(pictures(), 2);
    final prefs = k.read(thumbnailPrefsProvider.notifier);
    await prefs.choose('cloud:', ThumbChoice.pictures);
    await idle(t, cloud);
    expect(pictures(), 1);
    await prefs.choose('cloud:', ThumbChoice.all);
    await idle(t, cloud);
    expect(pictures(), 2);
    expect(cloud.fetched, isEmpty);
  });

  withCloud('pulling the files down also asks a silent remote again', (
    t,
    cloud,
  ) async {
    cloud
      ..photos(4)
      ..takes = (_) => null;
    await show(t, cloud, phone: true);
    await seconds(t, 30);
    expect(cloud.stopped, hasLength(4));
    cloud.takes = (_) => const Duration(seconds: 1);
    await t.fling(find.text('p0.jpg'), const Offset(0, 400), 1500);
    await idle(t, cloud);
    expect(perFile(cloud).values, everyElement(2));
    expect(pictures(), 4);
  });

  withCloud('"Make thumbnails again" of one place leaves the others alone', (
    t,
    cloud,
  ) async {
    cloud.photos(4);
    await show(t, cloud);
    await idle(t, cloud);
    expect(cloud.fetched, hasLength(4));
    final at = t.element(find.byType(ExplorerFileArea));
    Future<void> again(CommandPlace? place) async {
      await ThumbnailCommands.makeAgain.call(
        CommandScope(at, at as WidgetRef, place: place),
      );
      await idle(t, cloud);
    }

    await again(
      const CommandPlace(
        PlaceKind.cloud,
        Remote(name: 'other', type: 'drive', fs: 'other:'),
      ),
    );
    expect(cloud.fetched, hasLength(4));
    await again(const CommandPlace(PlaceKind.cloud, _cloud));
    expect(cloud.fetched, hasLength(8));
    await again(null);
    expect(cloud.fetched, hasLength(12));
  });

  withCloud('off: no request, and stored pictures go too', (t, cloud) async {
    cloud.photos(3);
    final k = await show(t, cloud);
    await idle(t, cloud);
    expect(pictures(), 3);
    await k.read(thumbnailPrefsProvider.notifier).setNever(true);
    await idle(t, cloud);
    expect(pictures(), 0);
    expect(cloud.fetched, hasLength(3));
  });

  withCloud('the details pane costs nothing extra', (t, cloud) async {
    cloud.photos(10);
    final photo = await t.runAsync(() => _draw(1600, 1200));
    cloud.serve = (_) => photo!;
    final k = await show(t, cloud, details: true);
    await idle(t, cloud);
    expect(cloud.fetched, hasLength(10));
    for (var i = 0; i < 5; i++) {
      k.read(paneProvider(0).notifier).selectOnly('p$i.jpg');
      await idle(t, cloud);
      final shown = t.widget<RawImage>(
        find.descendant(
          of: find.byType(ExplorerDetailsPane),
          matching: find.byType(RawImage),
        ),
      );
      expect(shown.image!.width, kLargeThumbPx);
    }
    expect(cloud.fetched, hasLength(10));
  });

  for (final (scale, view, want) in [
    (1.0, ExplorerView.extraLarge, kThumbPx),
    (2.0, ExplorerView.extraLarge, kLargeThumbPx),
    (2.0, ExplorerView.large, kThumbPx),
  ]) {
    withCloud('${view.name} at $scale: whole and sharp', (t, cloud) async {
      final made = (await t.runAsync(
        () async => {
          'panorama.png': await _draw(2400, 400),
          'portrait.png': await _draw(600, 1200),
          'tiny.png': await _draw(16, 16),
        },
      ))!;
      cloud
        ..serve = ((path) => made[path]!)
        ..folders[''] = [for (final n in made.keys) cloud.entry(n)];
      await show(t, cloud, view: view, scale: scale);
      await idle(t, cloud);
      expect(cloud.fetched, hasLength(3));
      ui.Size size(int i) {
        final image = raw(t, i).image!;
        return ui.Size(image.width.toDouble(), image.height.toDouble());
      }

      final sizes = {for (var i = 0; i < 3; i++) size(i)};
      expect(sizes, {
        ui.Size(want.toDouble(), (want / 6).roundToDouble()),
        ui.Size(want / 2, want.toDouble()),
        const ui.Size(16, 16),
      });
      expect(raw(t, 0).fit, BoxFit.scaleDown);
      expect(
        find.descendant(
          of: find.byType(ThumbnailImage),
          matching: find.byType(ColoredBox),
        ),
        findsNothing,
        reason: 'nothing behind a transparent picture',
      );
    });
  }

  withCloud('a thumbnail stored by an older version is used as it is', (
    t,
    cloud,
  ) async {
    cloud.photos(1);
    final k = await show(t, cloud, view: ExplorerView.details);
    final s = k.read(paneProvider(0));
    final request = buildThumbRequest(s, cloud, s.entries.single)!;
    await t.runAsync(() async {
      final disk = k.read(thumbDiskProvider);
      await disk.write(
        thumbCacheDirName,
        request.cacheKey,
        'cloud',
        await _draw(256, 192),
      );
      await disk.settled;
    });
    k.read(explorerViewProvider.notifier).choose(0, ExplorerView.extraLarge);
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = const Size(2560, 1440);
    await idle(t, cloud);
    expect(pictures(), 1);
    expect(cloud.fetched, isEmpty);
  });

  withCloud('"Load all" goes on behind the screen, and stops', (
    t,
    cloud,
  ) async {
    cloud
      ..photos(400)
      ..folders['']!.add(cloud.entry('sub', dir: true))
      ..takes = (_) => const Duration(milliseconds: 100);
    final k = await show(t, cloud);
    await idle(t, cloud);
    List<ThumbRequest> all() {
      final s = k.read(paneProvider(0));
      return [
        for (final f in s.visibleEntries) ?buildThumbRequest(s, cloud, f),
      ];
    }

    final loader = k.read(thumbnailLoadProvider.notifier);
    cloud.reset();
    unawaited(loader.start(0, all()));
    await seconds(t, 2);
    final at = k.read(thumbnailLoadProvider)!;
    expect(at.total, 400);
    expect(at.done, inExclusiveRange(0, 400));
    loader.stop();
    final n = cloud.fetched.length;
    await seconds(t, 5);
    expect(k.read(thumbnailLoadProvider), isNull);
    expect(cloud.fetched.length, n, reason: 'Stop stops');

    unawaited(loader.start(0, all()));
    await seconds(t, 1);
    expect(k.read(thumbnailLoadProvider), isNotNull);
    final s = k.read(paneProvider(0));
    unawaited(
      k
          .read(paneProvider(0).notifier)
          .enterDir(s.entries.firstWhere((f) => f.isDir)),
    );
    await seconds(t, 1);
    final m = cloud.fetched.length;
    await seconds(t, 5);
    expect(k.read(thumbnailLoadProvider), isNull);
    expect(cloud.fetched.length, m, reason: 'so does leaving the folder');
    debugPrint('LOAD ALL of 400, left after a second: $m downloads');
  });

  for (final (name, view, phone) in [
    ('medium', ExplorerView.medium, false),
    ('large', ExplorerView.large, false),
    ('extra large', ExplorerView.extraLarge, false),
    ('tiles', ExplorerView.tiles, false),
    ('phone rows', ExplorerView.details, true),
  ]) {
    withCloud('opening 2,000 photos: $name', (t, cloud) async {
      cloud.photos(2000);
      await show(t, cloud, view: view, phone: phone, scale: phone ? 2.6 : 1);
      await idle(t, cloud);
      debugPrint(
        'OPEN 2000 $name: ${cloud.fetched.length} downloads = '
        '${cloud.fetched.length * 4} MB, ${cloud.peak} at once',
      );
      expect(perFile(cloud).values, everyElement(1));
      expect(cloud.peak, 4);
    });
  }

  if (Platform.environment['SHOTS'] != null) {
    for (final (view, scale) in [
      (ExplorerView.extraLarge, 1.0),
      (ExplorerView.large, 2.0),
      (ExplorerView.medium, 1.0),
      (ExplorerView.tiles, 1.0),
    ]) {
      withCloud('picture ${view.name}', (t, cloud) async {
        final made = (await t.runAsync(
          () async => {
            'wide.png': await _draw(1600, 1000),
            'portrait.png': await _draw(600, 1200),
            'panorama.png': await _draw(2400, 400),
            'icon16.png': await _draw(16, 16),
          },
        ))!;
        cloud
          ..serve = ((path) => made[path.split('/').last] ?? made['wide.png']!)
          ..folders[''] = [
            cloud.entry('Holiday', dir: true),
            cloud.entry('Tall', dir: true),
            cloud.entry('Papers', dir: true),
            for (final n in made.keys) cloud.entry(n),
            cloud.entry('large.jpg', size: 38 * mb),
          ]
          ..folders['Holiday'] = [cloud.entry('Holiday/wide.png')]
          ..folders['Tall'] = [cloud.entry('Tall/portrait.png')];
        saved = {'thumb_folder_pictures': 'everywhere'};
        await show(t, cloud, view: view, scale: scale);
        await idle(t, cloud);
        await explorerShot(t, 'gap-thumbs-${view.name}');
      });
    }
  }
}

const _cloud = Remote(name: 'cloud', type: 'drive', fs: 'cloud:');

class _NoKinds extends DecodableKinds {
  @override
  Set<String> build() => const {};
  @override
  Future<Set<String>> get known => Future.value(const {});
}

class _Mobile extends MobileData {
  bool on = true;
  @override
  bool build() => on;
  @override
  Future<void> check() async {
    if (state != on) state = on;
  }
}

/// Mobile data, but the phone needs a moment to say so.
class _SlowToTell extends MobileData {
  @override
  Future<bool> ask() =>
      Future.delayed(const Duration(milliseconds: 500), () => true);
}

/// A drawing with marked ends, so that a cut is visible.
Future<Uint8List> _draw(int w, int h) async {
  final recorder = ui.PictureRecorder();
  final end = (w > h ? w : h) / 12;
  Canvas(recorder)
    ..drawRect(
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint()..color = const Color(0xFF80B0E0),
    )
    ..drawRect(
      w > h
          ? Rect.fromLTWH(0, 0, end, h.toDouble())
          : Rect.fromLTWH(0, 0, w.toDouble(), end),
      Paint()..color = const Color(0xFFD02020),
    )
    ..drawRect(
      w > h
          ? Rect.fromLTWH(w - end, 0, end, h.toDouble())
          : Rect.fromLTWH(0, h - end, w.toDouble(), end),
      Paint()..color = const Color(0xFF208020),
    );
  final image = await recorder.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
