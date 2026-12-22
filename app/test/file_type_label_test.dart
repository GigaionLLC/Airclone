import 'package:airclone/src/state/file_type_label.dart';
import 'package:airclone/src/state/media_formats.dart';
import 'package:airclone/src/ui/file_icon.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

RcloneFile _f(String name, {bool isDir = false, String mime = ''}) =>
    RcloneFile(name: name, path: name, isDir: isDir, mimeType: mime);

void main() {
  test('folders, whatever their name looks like', () {
    expect(fileTypeLabel(_f('Photos', isDir: true)), 'File folder');
    expect(fileTypeLabel(_f('site.pdf', isDir: true)), 'File folder');
  });

  test('known extensions in any case', () {
    expect(fileTypeLabel(_f('a.pdf')), 'PDF document');
    expect(fileTypeLabel(_f('a.JPG')), 'JPEG image');
    expect(fileTypeLabel(_f('a.tar.gz')), 'Gzip archive');
  });

  test('unknown extensions keep their letters', () {
    expect(fileTypeLabel(_f('a.xyz')), 'XYZ file');
    // The name decides, even when the remote reports a type.
    expect(fileTypeLabel(_f('a.xyz', mime: 'image/png')), 'XYZ file');
  });

  test('no extension: the reported type, else just "File"', () {
    for (final name in [
      'README',
      '.profile',
      'end.',
      'Notes v1. final draft',
    ]) {
      expect(fileTypeLabel(_f(name)), 'File', reason: name);
    }
    expect(fileTypeLabel(_f('x.${'q' * 40}')), 'File');
    expect(
      fileTypeLabel(_f('scan', mime: 'Application/PDF; charset=x')),
      'PDF document',
    );
    expect(fileTypeLabel(_f('scan', mime: 'image/x-odd')), 'Image');
    expect(fileTypeLabel(_f('scan', mime: 'video/x-odd')), 'Video');
    expect(fileTypeLabel(_f('scan', mime: 'audio/x-odd')), 'Audio file');
    expect(fileTypeLabel(_f('scan', mime: 'application/octet-stream')), 'File');
  });

  test('every media format the app plays has a real name', () {
    for (final ext in {...kVideoExts, ...kAudioExts, ...kPlaylistExts}) {
      expect(
        fileTypeLabel(_f('a.$ext')),
        isNot('${ext.toUpperCase()} file'),
        reason: ext,
      );
    }
  });

  test('labels agree with the icons', () {
    const words = {
      'image': FileKind.image,
      'video': FileKind.video,
      'audio': FileKind.audio,
      'archive': FileKind.archive,
    };
    for (final ext in [
      'png',
      'heic',
      'mkv',
      'mp3',
      'flac',
      'zip',
      '7z',
      'zst',
    ]) {
      final word = fileTypeLabel(_f('a.$ext')).split(' ').last;
      expect(kindOf(_f('a.$ext')), words[word], reason: ext);
    }
  });
}
