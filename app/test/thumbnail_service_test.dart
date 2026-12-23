import 'dart:async';
import 'dart:io';

import 'package:airclone/src/state/cache_crypto.dart';
import 'package:airclone/src/state/thumbnail_disk.dart';
import 'package:airclone/src/state/thumbnail_rule.dart';
import 'package:airclone/src/state/thumbnail_service.dart';
import 'package:airclone/src/ui/thumbnail_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/thumb_harness.dart';

/// File thumbnails through the tile that shows them.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  ThumbRequest request(String name, {String? place}) => ThumbRequest(
    url: 'http://127.0.0.1:1/$name',
    headers: const {},
    cacheKey: name,
    cacheSecret: 'cloud',
    source: place == null ? null : ThumbSource(place: place),
  );

  Widget tile(ThumbRequest req) => Center(
    child: SizedBox.square(
      dimension: 100,
      child: ThumbnailImage(request: req, placeholder: const Text('icon')),
    ),
  );

  testWidgets('a tile reused for another file drops the old picture at once', (
    tester,
  ) async {
    final cloud = FakeCloud();
    await http.runWithClient(() async {
      useTempCacheDir();
      final c = cloudContainer(cloud);
      await tester.pumpWidget(thumbApp(c, tile(request('a'))));
      await settle(tester);
      expect(find.byType(Image), findsOneWidget);
      await tester.pumpWidget(thumbApp(c, tile(request('b'))));
      expect(find.byType(Image), findsNothing);
      await settle(tester);
      expect(find.byType(Image), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, () => cloud.web);
  });

  testWidgets('a failed download is tried again', (tester) async {
    final cloud = FakeCloud();
    final ok = cloud.serve;
    cloud.serve = (path) =>
        cloud.fetched.length < 3 ? http.Response('', 500) : ok(path);
    await http.runWithClient(() async {
      useTempCacheDir();
      await tester.pumpWidget(
        thumbApp(cloudContainer(cloud), tile(request('a'))),
      );
      await settle(tester, frames: 60);
      expect(cloud.fetched, hasLength(3));
      expect(find.byType(Image), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, () => cloud.web);
  });

  for (final large in [false, true]) {
    testWidgets('a file that arrives while another tile looks on disk is not '
        'downloaded again${large ? ', nor for its larger size' : ''}', (
      tester,
    ) async {
      final cloud = FakeCloud();
      await http.runWithClient(() async {
        useTempCacheDir();
        late HeldDisk disk;
        final c = cloudContainer(
          cloud,
          overrides: [
            thumbDiskProvider.overrideWith((ref) => disk = HeldDisk(ref)),
          ],
        );
        c.read(thumbDiskProvider);
        final service = c.read(thumbnailServiceProvider);
        ThumbRequest of(bool large) => ThumbRequest(
          url: 'http://127.0.0.1:1/a',
          headers: const {},
          cacheKey: large ? 'a512' : 'a256',
          twinKey: large ? 'a256' : 'a512',
          size: large ? kLargeThumbPx : kThumbPx,
        );
        await tester.runAsync(() async {
          final sent = Completer<void>();
          final answer = Completer<void>();
          cloud.beforeFile = () {
            sent.complete();
            return answer.future;
          };
          final first = service.load(of(false));
          await sent.future;
          disk.hold();
          final second = service.load(of(large));
          answer.complete();
          expect(await first, isNotNull);
          disk.release();
          expect(await second, isNotNull);
        });
        expect(cloud.fetched, hasLength(1));
      }, () => cloud.web);
    });
  }

  testWidgets('a remote with thumbnails off is not read at startup', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'thumb_disabled': '["cloud:"]'});
    final cloud = FakeCloud();
    await http.runWithClient(() async {
      useTempCacheDir();
      final c = cloudContainer(cloud);
      final service = c.read(thumbnailServiceProvider);
      await tester.runAsync(() async {
        expect(await service.load(request('a', place: 'cloud:')), isNull);
        expect(cloud.fetched, isEmpty);
        expect(await service.load(request('a', place: 'other:')), isNotNull);
      });
    }, () => cloud.web);
  });

  testWidgets('thumbnails are saved again after Clear cache', (tester) async {
    final cloud = FakeCloud();
    await http.runWithClient(() async {
      final dir = useTempCacheDir();
      final c = cloudContainer(cloud);
      final service = c.read(thumbnailServiceProvider);
      Future<bool> saved(String name) async {
        final file = File('${dir.path}/airclone_thumbs/$name.bin');
        for (var i = 0; i < 100 && !file.existsSync(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        return file.existsSync();
      }

      await tester.runAsync(() async {
        await service.load(request('a'));
        expect(await saved('a'), isTrue);
        await clearThumbCache();
        await service.load(request('b'));
        expect(await saved('b'), isTrue);
      });
    }, () => cloud.web);
  });
}
