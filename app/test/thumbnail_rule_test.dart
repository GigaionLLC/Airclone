import 'dart:convert';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/thumbnail_prefs.dart';
import 'package:airclone/src/state/thumbnail_rule.dart';
import 'package:airclone/src/ui/commands/thumbnail_commands.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which files get a thumbnail unasked, and what the saved choices mean.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const mb = 1024 * 1024;
  const cloud = 'cloud:';

  ThumbSource photo({
    int size = mb ~/ 2,
    String kind = 'jpg',
    bool asked = false,
    bool away = false,
  }) => ThumbSource(
    place: cloud,
    kind: kind,
    size: size,
    asked: asked,
    onlineOnly: away,
  );
  ThumbSource local({int size = 5, String kind = 'jpg', bool away = false}) =>
      ThumbSource(
        place: kThisComputer,
        local: true,
        kind: kind,
        size: size,
        onlineOnly: away,
      );
  const video = ThumbSource(
    place: cloud,
    video: true,
    kind: 'mp4',
    size: 1 << 32,
  );

  group('the rule', () {
    const usual = ThumbRule(decodable: {'heic'});
    const mobile = ThumbRule(onMobileData: true);
    const careless = ThumbRule(
      onMobileData: true,
      prefs: ThumbnailPrefs(saveMobileData: false),
    );
    const never = ThumbRule(prefs: ThumbnailPrefs(never: true));
    const off = ThumbRule(prefs: ThumbnailPrefs(off: {cloud}));
    const pictures = ThumbRule(prefs: ThumbnailPrefs(picturesOnly: {cloud}));
    const localOff = ThumbRule(prefs: ThumbnailPrefs(off: {kThisComputer}));

    for (final (name, rule, file, want) in [
      ('a photo', usual, photo(), null),
      ('10 MB', usual, photo(size: 10 * mb), null),
      ('over 10 MB', usual, photo(size: 10 * mb + 1), ThumbRefusal.tooLarge),
      ('over 10 MB, asked', usual, photo(size: 38 * mb, asked: true), null),
      (
        'over 128 MB, asked',
        usual,
        photo(size: 129 * mb, asked: true),
        ThumbRefusal.tooLarge,
      ),
      ('size unknown', usual, photo(size: -1), ThumbRefusal.unknownSize),
      ('size unknown, asked', usual, photo(size: -1, asked: true), null),
      ('a large video', usual, video, null),
      ('here, 100 MB', usual, local(size: 100 * mb), null),
      ('here, 129 MB', usual, local(size: 129 * mb), ThumbRefusal.tooLarge),
      ('here, online-only', usual, local(away: true), ThumbRefusal.onlineOnly),
      ('online-only, asked', usual, photo(away: true, asked: true), null),
      ('svg', usual, photo(kind: 'svg'), ThumbRefusal.cannotDecode),
      (
        'svg, asked',
        usual,
        photo(kind: 'svg', asked: true),
        ThumbRefusal.cannotDecode,
      ),
      ('svg here', usual, local(kind: 'svg'), ThumbRefusal.cannotDecode),
      ('heic that decodes', usual, photo(kind: 'heic'), null),
      (
        'avif that does not',
        usual,
        photo(kind: 'avif'),
        ThumbRefusal.cannotDecode,
      ),
      ('tiff here', usual, local(kind: 'tiff'), ThumbRefusal.cannotDecode),
      ('camera file', usual, photo(kind: 'cr2'), ThumbRefusal.cannotDecode),
      ('camera file here', usual, local(kind: 'cr2'), null),
      ('mobile, 1 MB', mobile, photo(size: mb), null),
      (
        'mobile, over 1 MB',
        mobile,
        photo(size: mb + 1),
        ThumbRefusal.mobileData,
      ),
      (
        'mobile, over 1 MB, asked',
        mobile,
        photo(size: 4 * mb, asked: true),
        null,
      ),
      ('mobile, video', mobile, video, ThumbRefusal.mobileData),
      ('mobile, here', mobile, local(size: 4 * mb), null),
      ('mobile, not saving', careless, photo(size: 4 * mb), null),
      (
        'mobile, not saving, 11 MB',
        careless,
        photo(size: 11 * mb),
        ThumbRefusal.tooLarge,
      ),
      ('never', never, photo(asked: true), ThumbRefusal.off),
      ('never, here', never, local(), ThumbRefusal.off),
      ('off', off, photo(), ThumbRefusal.off),
      ('off there, here', off, local(), null),
      ('off here', localOff, local(), ThumbRefusal.off),
      ('off here, there', localOff, photo(), null),
      ('pictures only', pictures, photo(), null),
      ('pictures only, video', pictures, video, ThumbRefusal.off),
    ]) {
      test(name, () => expect(rule.refuses(file), want));
    }
  });

  test('a kind goes by its extension, then by its MIME type', () {
    String kind(String name, [String mime = '']) => thumbKindOf(
      RcloneFile(name: name, path: name, isDir: false, mimeType: mime),
    );
    expect(kind('a.JPEG'), 'jpg');
    expect(kind('a.tif'), 'tiff');
    expect(kind('a.heif'), 'heic');
    expect(kind('scan', 'image/jpeg'), 'jpg');
    expect(kind('a.jfif', 'image/pjpeg'), 'jpg');
    expect(kind('drawing', 'image/svg+xml'), 'svg');
    expect(kind('a.psd', 'image/vnd.adobe.photoshop'), 'psd');
  });

  testWidgets('each rare kind is tried once, with a picture of its own', (
    t,
  ) async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final found = (await t.runAsync(
      () => c.read(decodableKindsProvider.notifier).known,
    ))!;
    debugPrint('This computer decodes $found');
    expect(c.read(decodableKindsProvider), found);
    expect(DecodableKinds.samples.keys, {'heic', 'avif', 'tiff'});
    final junk = base64Decode(DecodableKinds.samples['tiff']!).sublist(20);
    expect(await t.runAsync(() => DecodableKinds.canDecode(junk)), isFalse);
  });

  group('the saved choices', () {
    Future<(ProviderContainer, ThumbnailPrefs)> load(
      Map<String, Object> saved,
    ) async {
      SharedPreferences.setMockInitialValues(saved);
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(thumbnailPrefsProvider.notifier).ready;
      return (c, c.read(thumbnailPrefsProvider));
    }

    test('"off" from an older version stays off, the rest stays on', () async {
      final (_, p) = await load({'thumb_disabled': '["cloud:"]'});
      expect(p.choiceFor('cloud:'), ThumbChoice.off);
      expect(p.choiceFor('other:'), ThumbChoice.all);
      expect(p.choiceFor(kThisComputer), ThumbChoice.all);
      expect(p.never, isFalse);
      expect(p.saveMobileData, isTrue);
    });

    test('a choice is still there after a restart, also for an older '
        'version', () async {
      final (c, _) = await load({'thumb_disabled': '["cloud:"]'});
      final change = c.read(thumbnailPrefsProvider.notifier);
      await change.choose('cloud:', ThumbChoice.pictures);
      await change.choose(kThisComputer, ThumbChoice.off);
      await change.setFolders(FolderPictures.never);
      final again = ProviderContainer();
      addTearDown(again.dispose);
      await again.read(thumbnailPrefsProvider.notifier).ready;
      final p = again.read(thumbnailPrefsProvider);
      expect(p.choiceFor('cloud:'), ThumbChoice.pictures);
      expect(p.choiceFor(kThisComputer), ThumbChoice.off);
      expect(p.folders, FolderPictures.never);
      final saved = await SharedPreferences.getInstance();
      expect(jsonDecode(saved.getString('thumb_disabled')!), [kThisComputer]);
    });

    test(
      'a choice made before they are read does not lose the others',
      () async {
        SharedPreferences.setMockInitialValues({
          'thumb_disabled': '["cloud:"]',
        });
        final c = ProviderContainer();
        addTearDown(c.dispose);
        await c
            .read(thumbnailPrefsProvider.notifier)
            .choose('other:', ThumbChoice.off);
        expect(c.read(thumbnailPrefsProvider).off, {'cloud:', 'other:'});
      },
    );

    test('folders show pictures on this computer only, unless asked', () {
      const disk = Remote(name: 'C', type: 'local', fs: 'C:/', isLocal: true);
      const remote = Remote(name: 'cloud', type: 'drive', fs: 'cloud:');
      bool on(FolderPictures f, Remote r) =>
          ThumbnailPrefs(folders: f).showsFolderPictures(r);
      expect(const ThumbnailPrefs().showsFolderPictures(disk), isTrue);
      expect(const ThumbnailPrefs().showsFolderPictures(remote), isFalse);
      expect(on(FolderPictures.everywhere, remote), isTrue);
      expect(on(FolderPictures.never, disk), isFalse);
      expect(
        const ThumbnailPrefs(
          folders: FolderPictures.everywhere,
          off: {'cloud:'},
        ).showsFolderPictures(remote),
        isFalse,
      );
    });
  });

  test('"Load all" says what it costs', () {
    expect(
      loadAllCost(bytes: 7600 * mb, videos: 0, from: 'Google Drive'),
      'This downloads up to 7.4 GB from Google Drive.',
    );
    expect(
      loadAllCost(bytes: 4 * mb, videos: 2, from: 'Google Drive'),
      'This downloads up to 4.0 MB from Google Drive, and parts of 2 videos.',
    );
    expect(
      loadAllCost(bytes: 4 * mb, videos: 2),
      'The files are on this computer, so nothing is downloaded.',
    );
  });
}
