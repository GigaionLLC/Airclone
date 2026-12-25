import 'dart:convert';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/bookmarks_controller.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

const _b = Bookmark(
  name: 'gdrive',
  type: 'drive',
  fs: 'gdrive:',
  path: 'Work/Q1',
);

Future<void> _tick() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('JSON round-trips every field', () {
    final j = _b.toJson();
    final back = Bookmark.fromJson(j);
    expect(back.name, _b.name);
    expect(back.type, _b.type);
    expect(back.fs, _b.fs);
    expect(back.path, _b.path);
    expect(back.isLocal, _b.isLocal);
    expect(back.key, _b.key);
  });

  test('label/remote derive correctly (root vs subfolder)', () {
    expect(_b.label, 'gdrive/Work/Q1');
    expect(_b.remote.fs, 'gdrive:');
    const root = Bookmark(name: 's3', type: 's3', fs: 's3:', path: '');
    expect(root.label, 's3');
  });

  test('add pins once; isPinned reflects it; remove unpins', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final ctrl = c.read(bookmarksProvider.notifier);

    expect(ctrl.isPinned(_b.fs, _b.path), isFalse);
    ctrl.add(_b);
    expect(c.read(bookmarksProvider).length, 1);
    expect(ctrl.isPinned(_b.fs, _b.path), isTrue);

    // Pinning the same folder again is a no-op.
    ctrl.add(_b);
    expect(c.read(bookmarksProvider).length, 1);

    ctrl.remove(_b.fs, _b.path);
    expect(c.read(bookmarksProvider), isEmpty);
    expect(ctrl.isPinned(_b.fs, _b.path), isFalse);
  });

  test('newest pin is last', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final ctrl = c.read(bookmarksProvider.notifier);
    ctrl.add(_b);
    ctrl.add(const Bookmark(name: 's3', type: 's3', fs: 's3:', path: 'backup'));
    expect(c.read(bookmarksProvider).last.name, 's3');
  });

  test('a change of another window is not lost', () async {
    Future<void> elsewhere(List<Bookmark> all) =>
        SharedPreferencesStorePlatform.instance.setValue(
          'String',
          'flutter.bookmarks',
          jsonEncode([for (final b in all) b.toJson()]),
        );
    Bookmark pin(String path) =>
        Bookmark(name: 'work', type: 'drive', fs: 'work:', path: path);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final ctrl = c.read(bookmarksProvider.notifier);
    ctrl.add(pin('a'));
    await pumpEventQueue();
    await elsewhere([pin('a'), pin('b')]);
    ctrl
      ..add(pin('c'))
      ..remove('work:', 'a');
    await pumpEventQueue();
    expect(c.read(bookmarksProvider).map((b) => b.path), ['b', 'c']);
    final again = ProviderContainer();
    addTearDown(again.dispose);
    again.read(bookmarksProvider);
    await pumpEventQueue();
    expect(again.read(bookmarksProvider).map((b) => b.path), ['b', 'c']);
  });

  test('a pin made while the stored ones are read adds to them', () async {
    SharedPreferences.setMockInitialValues({
      'bookmarks': jsonEncode([_b.toJson()]),
    });
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c
        .read(bookmarksProvider.notifier)
        .add(const Bookmark(name: 's3', type: 's3', fs: 's3:', path: 'x'));
    await pumpEventQueue();
    expect(c.read(bookmarksProvider).map((b) => b.name), ['gdrive', 's3']);
  });

  test('a folder added again while the stored ones are read', () async {
    LocalLocation at(String path, String bookmark) => LocalLocation(
      remote: Remote(name: path, type: 'local', fs: '/$path/', isLocal: true),
      kind: LocalKind.folder,
      bookmark: bookmark,
    );
    SharedPreferences.setMockInitialValues({
      'user_locations': jsonEncode([
        {'name': 5},
        at('Work', 'old').toJson(),
        at('Trips', 'other').toJson(),
      ]),
    });
    Future<List<(String, String?)>> run([
      void Function(UserLocations all)? change,
    ]) async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final all = c.read(userLocationsProvider.notifier);
      change?.call(all);
      // Restored tabs wait for this, and then look at the list.
      await all.ready;
      return [
        for (final l in c.read(userLocationsProvider))
          (l.remote.fs, l.bookmark),
      ];
    }

    // The new grant takes the place of the old one, and nothing else is lost.
    const now = [('/Work/', 'new'), ('/Trips/', 'other')];
    expect(await run((all) => all.addFolder('/Work', bookmark: 'new')), now);
    expect(await run(), now);
    // Without a grant nothing changes.
    expect(await run((all) => all.addFolder('/Work')), now);
  });

  group('a damaged list', () {
    const good = {'name': 'work', 'type': 'drive', 'fs': 'work:', 'path': 'a'};
    final damaged = <Object, List<String>>{
      '{': [],
      '7': [],
      jsonEncode([
        {'name': 5},
        'x',
        good,
      ]): [
        'a',
      ],
      ['not', 'a', 'text']: [],
    };

    /// What is there after a start, once [change] was made and stored.
    Future<T> start<T>(
      NotifierProvider<Notifier<T>, T> of, [
      void Function(ProviderContainer c)? change,
    ]) async {
      final c = ProviderContainer();
      c.read(of);
      await pumpEventQueue();
      change?.call(c);
      await pumpEventQueue();
      final now = c.read(of);
      c.dispose();
      return now;
    }

    for (final MapEntry(key: raw, value: left) in damaged.entries) {
      test('keeps the good pins and takes new ones: $raw', () async {
        SharedPreferences.setMockInitialValues({'bookmarks': raw});
        expect((await start(bookmarksProvider)).map((b) => b.path), left);
        await start(
          bookmarksProvider,
          (c) => c
              .read(bookmarksProvider.notifier)
              .add(
                const Bookmark(
                  name: 'work',
                  type: 'drive',
                  fs: 'work:',
                  path: 'new',
                ),
              ),
        );
        expect((await start(bookmarksProvider)).map((b) => b.path), [
          ...left,
          'new',
        ]);
      });

      test('the same for the folders of this computer: $raw', () async {
        SharedPreferences.setMockInitialValues({'user_locations': raw});
        await start(
          userLocationsProvider,
          (c) => c
              .read(userLocationsProvider.notifier)
              .addFolder('/new', bookmark: 'b'),
        );
        final all = await start(userLocationsProvider);
        expect(all.last.remote.fs, '/new/');
        if (left.isNotEmpty) expect(all.first.remote.fs, 'work:');
      });
    }
  });

  test('survives across containers (persisted)', () async {
    final c1 = ProviderContainer();
    c1.read(bookmarksProvider.notifier).add(_b);
    await _tick(); // let _persist flush to SharedPreferences
    c1.dispose();

    final c2 = ProviderContainer();
    addTearDown(c2.dispose);
    c2.read(bookmarksProvider); // triggers build() → _load()
    await _tick(); // let _load complete
    expect(c2.read(bookmarksProvider).map((b) => b.key), contains(_b.key));
  });
}
