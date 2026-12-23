/// What a preview says and shows when a file is not what its name promises.
library;

import 'dart:convert';

import 'package:airclone/src/state/text_decoding.dart';
import 'package:airclone/src/ui/media_preview.dart';
import 'package:airclone/src/ui/preview_failure.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

void main() {
  test('a failure is told in words for people', () {
    for (final (said, title, detail) in [
      ('Exception: Invalid image data', 'No preview', 'damaged'),
      ('Exception: NetworkImage is an empty file: http://x', 'No', 'empty'),
      ('PdfException: x (FPDF_ERR_FORMAT: 3)', 'No preview', 'damaged'),
      ('PdfException: x (FPDF_ERR_PASSWORD: 4)', 'No preview', 'password'),
      ('Failed to recognize file format.', 'No preview', 'damaged'),
      ('SocketException: Connection refused', 'Could not load', 'connection'),
      ('something new', 'Could not load', 'something new'),
    ]) {
      final it = previewFailure(said);
      expect(it.title, startsWith(title), reason: said);
      expect(it.detail, contains(detail), reason: said);
    }
  });

  group('text', () {
    const words = 'Café naïve Über';

    test('of any program can be read', () {
      expect(decodeText(utf8.encode('$words Привет 你好')), '$words Привет 你好');
      expect(decodeText(latin1.encode(words)), words);
      expect(decodeText([0x80, 0x20, 0x93, 0x61, 0x94]), '€ “a”');
      expect(decodeText([0xFF, 0xFE, 0x48, 0, 0xE9, 0]), 'Hé');
      expect(decodeText([0xFE, 0xFF, 0, 0x48, 0, 0xE9, 9]), 'Hé');
      expect(decodeText([0xEF, 0xBB, 0xBF, 0x61]), 'a');
      expect(decodeText(const []), '');
    });

    test('that is UTF-8 stays so with a stray byte, or cut in a letter', () {
      expect(decodeText([...utf8.encode('Привет'), 0xE9]), 'Привет\uFFFD');
      final cut = [...'abc'.codeUnits, 0xD0];
      expect(decodeText(cut, cut: true), 'abc\uFFFD');
    });
  });

  test('a video has started when there is a picture, or only sound', () {
    const state = PlayerState();
    expect(showsSomething(state), isFalse);
    expect(showsSomething(state.copyWith(width: 640)), isTrue);
    final plays = state.copyWith(position: const Duration(seconds: 1));
    expect(showsSomething(plays), isFalse, reason: 'its tracks are not known');
    Tracks tracks({bool video = false}) => Tracks(
      audio: [AudioTrack.auto(), const AudioTrack('1', null, null)],
      video: [VideoTrack.auto(), if (video) const VideoTrack('1', null, null)],
    );
    expect(showsSomething(plays.copyWith(tracks: tracks())), isTrue);
    expect(
      showsSomething(plays.copyWith(tracks: tracks(video: true))),
      isFalse,
    );
  });
}
