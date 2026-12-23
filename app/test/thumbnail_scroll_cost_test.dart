import 'package:airclone/src/state/thumbnail_service.dart';
import 'package:airclone/src/ui/folder_thumbnail.dart';
import 'package:airclone/src/ui/thumbnail_image.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/real_work.dart' show startCacheCrypto;
import 'support/thumb_harness.dart';

/// What a big folder on a cloud remote costs in network calls.
///
/// 200 tiles, 8 to a row, on an 800x600 screen: about 7 rows show, plus the
/// list's look-ahead. Each remote call takes 100 ms and the scroll to the end
/// takes 400 ms, so most tiles leave the screen before their turn comes.
void main() {
  setUpAll(startCacheCrypto);
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'thumb_folder_pictures': 'everywhere',
    }),
  );

  const count = 200;

  Widget grid(ScrollController scroll, Widget Function(int) tile) =>
      GridView.builder(
        controller: scroll,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 8,
        ),
        itemCount: count,
        itemBuilder: (_, i) => tile(i),
      );

  Widget folderTile(int i) => FolderThumbnail(
    remote: kCloud,
    parentPath: '',
    folder: RcloneFile(
      name: 'f$i',
      path: 'f$i',
      isDir: true,
      modTime: DateTime.utc(2026),
    ),
    placeholder: const SizedBox.expand(),
  );

  Widget fileTile(int i) => ThumbnailImage(
    request: ThumbRequest(
      url: 'http://127.0.0.1:1/p$i.jpg',
      headers: const {},
      cacheKey: 'p$i',
      cacheSecret: 'cloud',
    ),
    placeholder: const SizedBox.expand(),
  );

  Future<void> flingToEnd(WidgetTester tester, ScrollController scroll) async {
    await tester.pump(const Duration(milliseconds: 16));
    for (var step = 1; step <= 25; step++) {
      scroll.jumpTo(scroll.position.maxScrollExtent * step / 25);
      // Disk lookups and decrypts get real time too, so work starts mid-scroll.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 16)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('200 folders: scroll to the end, then come back', (tester) async {
    final cloud = FakeCloud();
    await http.runWithClient(() async {
      useTempCacheDir();
      final container = cloudContainer(cloud);

      final first = ScrollController();
      await tester.pumpWidget(thumbApp(container, grid(first, folderTile)));
      await flingToEnd(tester, first);
      await settleIdle(tester, cloud);
      final lists = cloud.listed.length;
      final gets = cloud.fetched.length;
      final peak = cloud.listingPeak;
      debugPrint(
        'COST folders open+scroll: $lists listings, $gets downloads, '
        'listing peak $peak',
      );
      expect(find.byType(Image), findsWidgets);

      // Leave the folder and open it again, at the part already seen.
      await tester.pumpWidget(thumbApp(container, const SizedBox()));
      cloud.resetCounts();
      final again = ScrollController(initialScrollOffset: 1900);
      await tester.pumpWidget(thumbApp(container, grid(again, folderTile)));
      await settleIdle(tester, cloud);
      debugPrint(
        'COST folders revisit: ${cloud.listed.length} listings, '
        '${cloud.fetched.length} downloads',
      );
      expect(find.byType(Image), findsWidgets);

      expect(cloud.listed, isEmpty, reason: 'the covers were just made');
      expect(cloud.fetched, isEmpty);
      expect(peak, lessThanOrEqualTo(3));
      expect(lists, lessThan(count ~/ 2));
      await tester.pumpWidget(const SizedBox());
    }, () => cloud.web);
  });

  testWidgets('200 pictures: scroll to the end, then come back', (
    tester,
  ) async {
    final cloud = FakeCloud();
    await http.runWithClient(() async {
      useTempCacheDir();
      final container = cloudContainer(cloud);

      final scroll = ScrollController();
      await tester.pumpWidget(thumbApp(container, grid(scroll, fileTile)));
      await flingToEnd(tester, scroll);
      await settleIdle(tester, cloud);
      expect(find.byType(Image), findsWidgets);
      final gets = cloud.fetched.length;
      debugPrint(
        'COST files open+scroll: $gets downloads; the last row came '
        '${cloud.fetched.indexOf('p199.jpg') + 1} of $gets',
      );

      cloud.resetCounts();
      await tester.pumpWidget(thumbApp(container, const SizedBox()));
      final again = ScrollController(initialScrollOffset: 1900);
      await tester.pumpWidget(thumbApp(container, grid(again, fileTile)));
      await settleIdle(tester, cloud);
      debugPrint('COST files revisit: ${cloud.fetched.length} downloads');
      expect(cloud.fetched, isEmpty);

      expect(gets, lessThan(count ~/ 2));
      await tester.pumpWidget(const SizedBox());
    }, () => cloud.web);
  });
}
