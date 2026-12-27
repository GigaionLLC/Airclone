import 'dart:io';

/// Replaces [file] with [text], in one step and readable for nobody else. Throws
/// when that is not possible, and [file] is as it was.
Future<void> writeOwnerOnly(File file, String text) async {
  final folder = await file.parent.create(recursive: true);
  final next = File('${file.path}.new');
  if (await FileSystemEntity.type(next.path, followLinks: false) !=
      FileSystemEntityType.notFound) {
    await next.delete();
  }
  await next.create(exclusive: true);
  if (!Platform.isWindows) {
    // On Windows the folder belongs to the user alone. dart:io has no chmod.
    // Before anything is in the file.
    for (final (mode, path) in [('700', folder.path), ('600', next.path)]) {
      final done = await Process.run('chmod', [mode, path]);
      if (done.exitCode != 0) {
        throw FileSystemException('Could not be made private', path);
      }
    }
  }
  await next.writeAsString(text, flush: true);
  await next.rename(file.path);
}

/// Whether somebody else could have written [file].
bool othersMayWrite(FileStat file) =>
    !Platform.isWindows && file.mode & 0x12 != 0;
