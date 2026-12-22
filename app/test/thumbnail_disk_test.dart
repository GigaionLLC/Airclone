import 'dart:io';
import 'dart:typed_data';

import 'package:airclone/src/state/cache_crypto.dart';
import 'package:airclone/src/state/thumbnail_disk.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/thumb_harness.dart' show useTempCacheDir;

/// Where thumbnails are stored, and how much room they may take.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const folder = thumbCacheDirName;
  const limit = 20000;
  late Directory dir;
  late ThumbDisk disk;
  late ProviderContainer c;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = useTempCacheDir();
    c = ProviderContainer(
      overrides: [
        thumbDiskProvider.overrideWith((ref) => ThumbDisk(ref, limit: limit)),
      ],
    );
    addTearDown(c.dispose);
    disk = c.read(thumbDiskProvider);
  });

  File file(String name) => File('${dir.path}/$folder/$name.bin');

  test('stays under its limit, and the oldest go first', () async {
    for (var i = 0; i < 40; i++) {
      await disk.write(folder, 'f$i', 's', Uint8List(1000));
      // Told apart by age, which a fast disk does not do by itself.
      await file('f$i').setLastModified(DateTime(2026, 1, 1, 0, i));
      expect(await thumbCacheSize(), lessThanOrEqualTo(limit));
    }
    expect(await disk.names(folder), isNot(contains('f0')));
    expect(await disk.names(folder), contains('f39'));
  });

  test('what was there before counts too', () async {
    await file('old').create(recursive: true);
    await file('old').writeAsBytes(Uint8List(limit));
    await file('old').setLastModified(DateTime(2026));
    await disk.write(folder, 'new', 's', Uint8List(1000));
    expect(await disk.names(folder), isNot(contains('old')));
    expect(await disk.names(folder), contains('new'));
  });

  test('looking at one makes it new again', () async {
    await disk.write(folder, 'x', 's', Uint8List(10));
    await file('x').setLastModified(DateTime(2026));
    expect(await disk.read(folder, 'x', 's'), hasLength(10));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final age = DateTime.now().difference(await file('x').lastModified());
    expect(age.inHours, 0);
  });

  test('can be read while it is still being written', () async {
    final written = disk.write(folder, 'x', 's', Uint8List(10));
    expect(await disk.names(folder), contains('x'));
    expect(await disk.read(folder, 'x', 's'), hasLength(10));
    await written;
    expect(file('x').existsSync(), isTrue);
  });

  test('memory only writes and reads nothing', () async {
    await disk.write(folder, 'x', 's', Uint8List(10));
    await c.read(cacheMemoryOnlyProvider.notifier).set(true);
    expect(await disk.names(folder), isNot(contains('x')));
    expect(await disk.read(folder, 'x', 's'), isNull);
    await disk.write(folder, 'y', 's', Uint8List(10));
    expect(file('y').existsSync(), isFalse);
  });
}
