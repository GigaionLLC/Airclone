/// Which mark each lane of GitHub gives to what it builds
/// (`lib/src/state/build_flavor.dart`). A missing one gives a store a version
/// that is not meant for it, and nothing else would say so.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _play = 'AIRCLONE_PLAY';
const _mac = 'AIRCLONE_MAS';

/// With [_mac] a browser would look for the config where only the app has it.
const _macWeb = 'AIRCLONE_MAS_WEB';
const _ios = 'AIRCLONE_IOS_STORE';

/// The mark that the build in [command] has to have, or null for none.
String? _markOf(String lane, String command) {
  final forMac = lane.startsWith('mas-');
  return switch (command) {
    _ when command.contains('flutter build appbundle') => _play,
    _ when command.contains('flutter build ios --release') => _ios,
    _ when forMac && command.contains('flutter build macos') => _mac,
    _ when forMac && command.contains('flutter build web') => _macWeb,
    _ => null,
  };
}

void main() {
  /// Each command of each lane, on one line however the file breaks it.
  final commands = <(String lane, String text)>[
    for (final f in Directory('../.github/workflows').listSync())
      if (f is File && f.path.endsWith('.yml'))
        for (final line
            in f
                .readAsStringSync()
                .replaceAll('\r\n', '\n')
                .split('\n')
                .where((l) => !l.trim().startsWith('#'))
                .join('\n')
                .replaceAll(RegExp(r'\\\n\s*'), ' ')
                .replaceAll(RegExp(r'run: >-?\n\s*'), 'run: ')
                .split('\n'))
          (f.uri.pathSegments.last, line.trim()),
  ];
  final flag = RegExp(r'--dart-define=(AIRCLONE_\w+)=(\w+)');

  test('every build for a store carries its mark, and no other build does', () {
    final found = <String, List<String>>{};
    for (final (lane, text) in commands) {
      if (!text.contains('flutter build ')) {
        // A test run with a mark builds nothing.
        if (!text.contains('flutter test ') &&
            !text.startsWith('--dart-define')) {
          expect(flag.hasMatch(text), isFalse, reason: '$lane: $text');
        }
        continue;
      }
      final mark = _markOf(lane, text);
      expect(
        [for (final m in flag.allMatches(text)) (m[1], m[2])],
        [if (mark != null) (mark, 'true')],
        reason: '$lane: $text',
      );
      if (mark != null) (found[mark] ??= []).add(lane);
    }
    for (final lanes in found.values) {
      lanes.sort();
    }
    expect(found, {
      _play: ['release.yml'],
      _ios: ['ios-release.yml', 'release.yml'],
      _mac: ['mas-release.yml', 'mas-screenshots.yml', 'mas-verify.yml'],
      _macWeb: ['mas-release.yml'],
    });
  });

  test('these are all the marks that the app knows', () {
    final known = {
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart'))
          for (final m in RegExp(
            r"bool\.fromEnvironment\(\s*'(AIRCLONE_\w+)'",
          ).allMatches(f.readAsStringSync()))
            m[1],
    };
    expect(known, {_play, _mac, _macWeb, _ios});
  });
}
