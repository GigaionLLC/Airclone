/// The two places of a saved task, as the From and To window shows them.
library;

import 'dart:io';

import '../rclone/models/remote.dart';

/// One place of a saved task.
typedef SavedPlace = ({
  /// The remote or folder of this device it is in, and the path inside that.
  /// Where none is known any more, a stand-in that only holds the stored text.
  ({Remote remote, String path}) ref,

  /// It cannot be opened: the folder or file is gone, or the remote is.
  bool missing,
});

final RegExp _drive = RegExp(r'^[A-Za-z]:[/\\]');

/// Finds [fs], as a task stores it, among [known]: the one whose `fs` is the
/// longest start of it. [label] is the name the task saved for it.
SavedPlace savedPlace(String fs, String label, Iterable<Remote> known) {
  Remote? best;
  for (final r in known) {
    if (fs.startsWith(r.fs) && r.fs.length > (best?.fs.length ?? -1)) {
      best = r;
    }
  }
  final onDisk = fs.startsWith('/') || _drive.hasMatch(fs);
  var missing = !onDisk && best == null;
  if (onDisk) {
    try {
      missing = FileSystemEntity.typeSync(fs) == FileSystemEntityType.notFound;
    } on FileSystemException {
      missing = true;
    }
  }
  return (
    ref: best == null
        ? (
            remote: Remote(name: label, type: 'local', fs: fs, isLocal: onDisk),
            path: '',
          )
        : (remote: best, path: fs.substring(best.fs.length)),
    missing: missing,
  );
}
