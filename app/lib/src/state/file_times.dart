import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the engine can give a file on this device's storage the time it had
/// where it came from. It decides how Android compares two files: with times
/// where they can be set, else never by a time that is only when it was copied.
enum FileTimes {
  /// Every storage here that can be written to takes them.
  kept,

  /// One refuses them. Seen on Android 8's shared storage.
  refused,

  /// Nothing could be tried: no permission yet, or no storage. The careful way.
  unknown,
}

/// What the engine that runs was started with. Null off Android, and before the
/// first start, when nobody may decide anything from it.
final fileTimesProvider = StateProvider<FileTimes?>((ref) => null);

/// Tries it on [primary] and on every memory card or stick beside it under
/// [storage]. By trying, not by the Android version: it is the storage that
/// refuses, and a card can be another kind than the phone.
///
/// Runs before the engine is started, so no run of this app can see the file.
Future<FileTimes> probeFileTimes(
  String primary, {
  String storage = '/storage',
  Future<void> Function(File file, DateTime time)? setTime,
}) async {
  final first = await _takesTimes(primary, setTime);
  if (first == null) return FileTimes.unknown;
  if (!first) return FileTimes.refused;
  final cards = RegExp(r'^[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}$');
  try {
    await for (final entry in Directory(storage).list(followLinks: false)) {
      if (!cards.hasMatch(entry.path.split('/').last)) continue;
      // One that cannot be written to (null) cannot be copied to either.
      if (await _takesTimes(entry.path, setTime) == false) {
        return FileTimes.refused;
      }
    }
  } on FileSystemException {
    // Some phones do not let the folder of all storages be listed.
  }
  return FileTimes.kept;
}

/// Null when no file can be made in [folder].
Future<bool?> _takesTimes(
  String folder,
  Future<void> Function(File file, DateTime time)? setTime,
) async {
  final file = File(
    '$folder/.airclone-time-test-${Random().nextInt(1 << 32)}.tmp',
  );
  try {
    await file.writeAsString('1', flush: true);
  } on FileSystemException {
    return null;
  }
  try {
    final old = DateTime.utc(2001, 2, 3, 4, 5, 6);
    await (setTime ?? (f, t) => f.setLastModified(t))(file, old);
    // FAT keeps two seconds.
    final got = (await file.lastModified()).toUtc();
    return got.difference(old).abs() <= const Duration(seconds: 2);
  } on FileSystemException {
    return false;
  } finally {
    try {
      await file.delete();
    } on FileSystemException {
      // Gone already.
    }
  }
}
