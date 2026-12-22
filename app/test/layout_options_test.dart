import 'dart:convert';

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/layout_options.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

RcloneFile _file(String name, {bool dir = false}) =>
    RcloneFile.fromJson({'Name': name, 'Path': name, 'IsDir': dir, 'Size': 1});

void main() {
  const off = LayoutOptions(extensions: false);

  test('extensions are left out only when they are off', () {
    expect(shownName(_file('a.txt'), const LayoutOptions()), 'a.txt');
    for (final (name, shown) in [
      ('a.txt', 'a'),
      ('archive.tar.gz', 'archive.tar'),
      ('song.mp3', 'song'),
      ('x.7z', 'x'),
      // Not an extension, so nothing may go.
      ('README', 'README'),
      ('.gitignore', '.gitignore'),
      ('ends with.', 'ends with.'),
      ('Report 3.14', 'Report 3.14'),
      ('v1. Draft', 'v1. Draft'),
    ]) {
      expect(shownName(_file(name), off), shown, reason: name);
      expect(shown + hiddenEnd(_file(name), off), name);
    }
    expect(shownName(_file('photos.2026a', dir: true), off), 'photos.2026a');
  });

  test('what is chosen is there at the next start', () async {
    SharedPreferences.setMockInitialValues({});
    final box = ProviderContainer();
    addTearDown(box.dispose);
    expect(box.read(layoutOptionsProvider), const LayoutOptions());
    // Before the saved choice was read, which must not undo it.
    box
        .read(layoutOptionsProvider.notifier)
        .change((o) => o.copyWith(compact: true, hiddenItems: false));
    await pumpEventQueue();
    const chosen = LayoutOptions(compact: true, hiddenItems: false);
    expect(box.read(layoutOptionsProvider), chosen);

    final later = ProviderContainer();
    addTearDown(later.dispose);
    later.read(layoutOptionsProvider);
    await pumpEventQueue();
    expect(later.read(layoutOptionsProvider), chosen);

    // Known before the first frame in the app.
    final p = await SharedPreferences.getInstance();
    final started = ProviderContainer(
      overrides: [layoutPreferencesProvider.overrideWithValue(p)],
    );
    addTearDown(started.dispose);
    expect(started.read(layoutOptionsProvider), chosen);
  });

  test('a damaged choice is the normal one', () async {
    for (final raw in [
      'no json',
      '[1]',
      jsonEncode({'compact': 'yes'}),
    ]) {
      SharedPreferences.setMockInitialValues({'layout_options_v1': raw});
      final box = ProviderContainer();
      box.read(layoutOptionsProvider);
      await pumpEventQueue();
      expect(box.read(layoutOptionsProvider), const LayoutOptions());
      box.dispose();
    }
  });
}
