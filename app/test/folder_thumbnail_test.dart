import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/cache_crypto.dart';
import 'package:airclone/src/state/folder_preview.dart';
import 'package:airclone/src/state/thumbnail_disk.dart';
import 'package:airclone/src/state/thumbnail_prefs.dart';
import 'package:airclone/src/state/thumbnail_reload.dart';
import 'package:airclone/src/ui/folder_thumbnail.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/thumb_harness.dart';

/// Folder covers: what is asked of the remote and when, how an old cover is
/// replaced, and that a tile never shows another folder's picture.
void main() {
  // Covers of a remote are off unless somebody asks for them.
  const everywhere = {'thumb_folder_pictures': 'everywhere'};
  setUp(() => SharedPreferences.setMockInitialValues(everywhere));

  final day1 = DateTime.utc(2026, 1, 1);

  Widget tile(
    String name, {
    DateTime? modTime,
    Remote remote = kCloud,
    Widget placeholder = const Text('icon'),
  }) => Center(
    child: SizedBox.square(
      dimension: 100,
      child: FolderThumbnail(
        remote: remote,
        parentPath: 'p',
        folder: RcloneFile(
          name: name,
          path: 'p/$name',
          isDir: true,
          modTime: modTime ?? day1,
        ),
        placeholder: placeholder,
      ),
    ),
  );

  void withCloud(
    String name,
    Future<void> Function(WidgetTester tester, FakeCloud cloud) body,
  ) => testWidgets(name, (tester) async {
    final cloud = FakeCloud()..latency = const Duration(milliseconds: 10);
    await http.runWithClient(() async {
      useTempCacheDir();
      await body(tester, cloud);
      await tester.pumpWidget(const SizedBox());
      await settle(tester, frames: 5);
    }, () => cloud.web);
  });

  Future<void> leave(WidgetTester tester, ProviderContainer c) =>
      tester.pumpWidget(thumbApp(c, const SizedBox()));

  withCloud('a tile reused for another folder drops the old picture at once', (
    tester,
    cloud,
  ) async {
    cloud.folders['p/empty'] = [];
    final c = cloudContainer(cloud);
    await tester.pumpWidget(thumbApp(c, tile('photos')));
    await settle(tester);
    expect(find.byType(Image), findsOneWidget);

    await tester.pumpWidget(thumbApp(c, tile('empty')));
    expect(find.byType(Image), findsNothing, reason: 'not even fading out');
    expect(find.text('icon'), findsOneWidget);
    await settle(tester);
    expect(find.byType(Image), findsNothing);

    // And the other way round: the tile picks up the new folder's picture.
    await tester.pumpWidget(thumbApp(c, tile('more')));
    await settle(tester);
    expect(cloud.listed, contains('p/more'));
    expect(find.byType(Image), findsOneWidget);
  });

  withCloud('a late answer for the old folder is ignored', (
    tester,
    cloud,
  ) async {
    cloud.latency = const Duration(milliseconds: 300);
    cloud.folders['p/empty'] = [];
    final c = cloudContainer(cloud);
    await tester.pumpWidget(thumbApp(c, tile('photos')));
    await settle(tester, frames: 3);
    await tester.pumpWidget(thumbApp(c, tile('empty')));
    await settle(tester, frames: 80);
    expect(find.byType(Image), findsNothing);
  });

  withCloud('a remote with thumbnails off is never asked, even at startup', (
    tester,
    cloud,
  ) async {
    // The saved choice loads a moment after the first tiles are built.
    SharedPreferences.setMockInitialValues({
      ...everywhere,
      'thumb_disabled': '["cloud:"]',
    });
    final c = cloudContainer(cloud);
    await tester.pumpWidget(thumbApp(c, tile('photos')));
    await settle(tester);
    expect(c.read(thumbnailPrefsProvider).off, {'cloud:'});
    expect(cloud.listed, isEmpty);
    expect(cloud.fetched, isEmpty);
  });

  withCloud('a folder without images is remembered, also after a restart', (
    tester,
    cloud,
  ) async {
    cloud.images = ['notes.txt'];
    final c = cloudContainer(cloud);
    await tester.pumpWidget(thumbApp(c, tile('docs')));
    await settle(tester);
    expect(cloud.listed, hasLength(1));

    await leave(tester, c);
    await tester.pumpWidget(thumbApp(c, tile('docs')));
    await settle(tester);
    expect(cloud.listed, hasLength(1), reason: 'from memory');

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(thumbApp(cloudContainer(cloud), tile('docs')));
    await settle(tester);
    expect(cloud.listed, hasLength(1), reason: 'from disk');
  });

  withCloud('a check that ends while another tile looks on disk is enough', (
    tester,
    cloud,
  ) async {
    late HeldDisk disk;
    final c = cloudContainer(
      cloud,
      overrides: [
        thumbDiskProvider.overrideWith((ref) => disk = HeldDisk(ref)),
      ],
    );
    c.read(thumbDiskProvider);
    final covers = c.read(folderPreviewServiceProvider);
    const photos = FolderCoverRequest(remote: kCloud, path: 'p/photos');
    await tester.runAsync(() async {
      disk.hold();
      final looking = covers.cached(photos);
      final made = await covers.refresh(photos);
      expect(made?.png, isNotNull);
      disk.release();
      expect(await looking, same(made));
    });
    expect(cloud.listed, hasLength(1));
  });

  withCloud('a failed listing is not remembered', (tester, cloud) async {
    cloud.failListings = true;
    final c = cloudContainer(cloud);
    await tester.pumpWidget(thumbApp(c, tile('photos')));
    await settle(tester);
    expect(find.byType(Image), findsNothing);

    cloud.failListings = false;
    c.read(thumbnailReloadProvider.notifier).reload();
    await settle(tester);
    expect(find.byType(Image), findsOneWidget);
  });

  withCloud('a changed folder keeps its cover while the new one is made', (
    tester,
    cloud,
  ) async {
    final c = cloudContainer(cloud);
    await tester.pumpWidget(thumbApp(c, tile('photos')));
    await settle(tester);
    cloud.resetCounts();

    // Newer folder time, same images: one listing, no downloads.
    final day2 = DateTime.utc(2026, 1, 2);
    await tester.pumpWidget(thumbApp(c, tile('photos', modTime: day2)));
    expect(find.byType(Image), findsOneWidget);
    await settle(tester);
    expect(cloud.listed, hasLength(1));
    expect(cloud.fetched, isEmpty);

    // Images replaced: they are downloaded again.
    cloud.fileModTime = '2026-01-03T00:00:00Z';
    final day3 = DateTime.utc(2026, 1, 3);
    await tester.pumpWidget(thumbApp(c, tile('photos', modTime: day3)));
    expect(find.byType(Image), findsOneWidget);
    await settle(tester);
    expect(cloud.fetched, hasLength(1));
    cloud.resetCounts();

    // All images gone: back to the folder icon.
    cloud.images = [];
    final day4 = DateTime.utc(2026, 1, 4);
    await tester.pumpWidget(thumbApp(c, tile('photos', modTime: day4)));
    await settle(tester);
    expect(find.byType(Image), findsNothing);
  });

  withCloud('a cover is checked again once it is old', (tester, cloud) async {
    // Most cloud backends keep a folder's time when a file is added to it.
    var clock = DateTime(2026, 6, 1, 12);
    final c = ProviderContainer(
      parent: cloudContainer(cloud),
      overrides: [
        folderPreviewServiceProvider.overrideWith(
          (ref) => FolderPreviewService(ref, now: () => clock),
        ),
      ],
    );
    addTearDown(c.dispose);
    Future<void> visit() async {
      await leave(tester, c);
      cloud.resetCounts();
      await tester.pumpWidget(thumbApp(c, tile('photos')));
      await settle(tester);
      expect(find.byType(Image), findsOneWidget);
    }

    await visit();
    expect(cloud.listed, hasLength(1));
    cloud.images = ['0new.jpg', ...cloud.images];

    clock = clock.add(const Duration(minutes: 14));
    await visit();
    expect(cloud.listed, isEmpty);

    clock = clock.add(const Duration(minutes: 2));
    await visit();
    expect(cloud.listed, hasLength(1));
    expect(cloud.fetched, contains('p/photos/0new.jpg'));

    clock = clock.add(const Duration(minutes: 1));
    await visit();
    expect(cloud.listed, isEmpty, reason: 'the check restarts the clock');
  });

  withCloud('rebuild draws covers from scratch', (tester, cloud) async {
    final c = cloudContainer(cloud);
    await tester.pumpWidget(thumbApp(c, tile('photos')));
    await settle(tester);
    cloud.resetCounts();

    c.read(thumbnailReloadProvider.notifier).reload();
    await settle(tester);
    expect(cloud.listed, isEmpty, reason: 'a reload leaves pictures alone');

    c.read(thumbnailReloadProvider.notifier).rebuild();
    await settle(tester);
    expect(cloud.listed, hasLength(1));
    expect(cloud.fetched, hasLength(1));
    expect(find.byType(Image), findsOneWidget);
  });

  withCloud('a local folder is checked every time its tile appears', (
    tester,
    cloud,
  ) async {
    const disk = Remote(name: 'C', type: 'local', fs: 'Q:/', isLocal: true);
    final c = cloudContainer(cloud);
    await tester.pumpWidget(thumbApp(c, tile('photos', remote: disk)));
    await settle(tester);
    expect(cloud.fetched, hasLength(1));
    await leave(tester, c);
    cloud.resetCounts();

    cloud.images = ['0new.jpg', ...cloud.images];
    await tester.pumpWidget(thumbApp(c, tile('photos', remote: disk)));
    await settle(tester);
    expect(cloud.listed, hasLength(1));
    expect(cloud.fetched, contains('p/photos/0new.jpg'));
  });

  withCloud('a cover that failed to load is made at the next check', (
    tester,
    cloud,
  ) async {
    final ok = cloud.serve;
    cloud.serve = (_) => http.Response('', 503);
    final c = cloudContainer(cloud);
    await tester.pumpWidget(thumbApp(c, tile('photos')));
    await settle(tester);
    expect(find.byType(Image), findsNothing);

    cloud.serve = ok;
    await tester.pumpWidget(
      thumbApp(c, tile('photos', modTime: DateTime.utc(2026, 1, 2))),
    );
    await settle(tester);
    expect(find.byType(Image), findsOneWidget);
  });

  withCloud('names never appear in the cache folder', (tester, cloud) async {
    final c = cloudContainer(cloud);
    await tester.pumpWidget(thumbApp(c, tile('photos')));
    final dir = Directory(
      '${(await tester.runAsync(tempCachePath))!}/airclone_folderthumbs',
    );
    await settle(tester);
    final files = dir.listSync().whereType<File>().toList();
    expect(files, hasLength(1));
    expect(files.single.uri.pathSegments.last, isNot(contains('photos')));
    expect(
      String.fromCharCodes(files.single.readAsBytesSync()),
      isNot(contains('checked')),
      reason: 'the header is sealed together with the picture',
    );
  });

  withCloud('reload looks again at a folder that had no images', (
    tester,
    cloud,
  ) async {
    cloud.images = [];
    final c = cloudContainer(cloud);
    await tester.pumpWidget(thumbApp(c, tile('photos')));
    await settle(tester);
    expect(find.byType(Image), findsNothing);

    cloud.images = ['a.jpg'];
    c.read(thumbnailReloadProvider.notifier).reload();
    await settle(tester);
    expect(find.byType(Image), findsOneWidget);
  });

  withCloud('rebuild does not settle for a check already running', (
    tester,
    cloud,
  ) async {
    final c = cloudContainer(cloud);
    await tester.pumpWidget(thumbApp(c, tile('photos')));
    await settle(tester);
    cloud.resetCounts();

    // A newer folder time starts a check that would keep the old picture.
    cloud.latency = const Duration(milliseconds: 500);
    await tester.pumpWidget(
      thumbApp(c, tile('photos', modTime: DateTime.utc(2026, 1, 2))),
    );
    await settle(tester, frames: 4);
    expect(cloud.listingNow, 1);

    c.read(thumbnailReloadProvider.notifier).rebuild();
    await settle(tester, frames: 80);
    expect(cloud.fetched, hasLength(1));
    expect(find.byType(Image), findsOneWidget);
  });

  withCloud('a folder that changes during its check is checked again', (
    tester,
    cloud,
  ) async {
    cloud.latency = const Duration(milliseconds: 500);
    cloud.images = [];
    final c = cloudContainer(cloud);
    await tester.pumpWidget(thumbApp(c, tile('photos')));
    await settle(tester, frames: 4);
    expect(cloud.listingNow, 1);

    // The listing under way already has its answer: no images.
    cloud.folders['p/photos'] = ['a.jpg'];
    await tester.pumpWidget(
      thumbApp(c, tile('photos', modTime: DateTime.utc(2026, 1, 2))),
    );
    await settle(tester, frames: 80);
    expect(find.byType(Image), findsOneWidget);
  });

  withCloud('a cover is checked after its folder was opened and changed', (
    tester,
    cloud,
  ) async {
    final c = cloudContainer(cloud);
    final pane = c.read(browserAProvider.notifier);
    Future<void> openFolder() async {
      await tester.pumpWidget(thumbApp(c, const SizedBox()));
      unawaited(pane.open(kCloud).then((_) => pane.navigateTo('p/photos')));
      await settle(tester, frames: 10);
      expect(c.read(browserAProvider).path, 'p/photos');
      expect(c.read(browserAProvider).loading, isFalse);
    }

    await tester.pumpWidget(thumbApp(c, tile('photos')));
    await settle(tester);

    // Opened, nothing changed: going back up costs nothing.
    await openFolder();
    cloud.resetCounts();
    await tester.pumpWidget(thumbApp(c, tile('photos')));
    await settle(tester);
    expect(cloud.listed, isEmpty);

    // Every picture deleted from inside the folder, whose time stays the same.
    await openFolder();
    cloud.images = ['notes.txt'];
    unawaited(pane.refresh());
    await settle(tester, frames: 10);
    await tester.pumpWidget(thumbApp(c, tile('photos')));
    await settle(tester);
    expect(find.byType(Image), findsNothing);
  });

  withCloud('a tile that is gone has no cover decrypted for it', (
    tester,
    cloud,
  ) async {
    final c = cloudContainer(cloud);
    await tester.pumpWidget(thumbApp(c, tile('photos')));
    await settle(tester);

    // After a restart, the tile scrolls past before its file is read.
    late _CountingCrypto crypto;
    final restarted = cloudContainer(
      cloud,
      overrides: [
        cacheCryptoProvider.overrideWith(
          (ref) => crypto = _CountingCrypto(ref),
        ),
      ],
    );
    restarted.read(cacheCryptoProvider);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(thumbApp(restarted, tile('photos')));
    await leave(tester, restarted);
    await settle(tester);
    expect(crypto.opened, 0);

    await tester.pumpWidget(thumbApp(restarted, tile('photos')));
    await settle(tester);
    expect(crypto.opened, 1);
  });
}

class _CountingCrypto extends CacheCrypto {
  _CountingCrypto(super.ref);
  int opened = 0;

  @override
  Future<Uint8List?> open(Uint8List blob, String remoteSecret) {
    opened++;
    return super.open(blob, remoteSecret);
  }
}
