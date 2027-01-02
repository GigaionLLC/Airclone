import 'dart:io';
import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart';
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

bool _here(String fs) => fs.startsWith('/');

/// What a one-way run from [from] to [to] adds to `_config` for the times of
/// this device's files. [byTimes]: the user chose no other comparison.
Map<String, Object> timesConfig(
  String from,
  String to,
  FileTimes? times, {
  required bool byTimes,
}) => switch (times) {
  null => const {},
  // A file that once came here has the time of that copy. Where the contents
  // are the same, that time must not be written over the right one.
  FileTimes.kept =>
    _here(from) && !_here(to) ? const {'NoUpdateModTime': true} : const {},
  // By size alone a changed file of the same size would never be copied.
  _ =>
    byTimes && (_here(from) || _here(to)) ? const {'CheckSum': true} : const {},
};

/// Whether a run between [a] and [b] can compare by nothing but size, when its
/// times cannot be set and nothing else was chosen.
bool sizeMayBeAll(String a, String b, FileTimes? times) =>
    times != null && times != FileTimes.kept && (_here(a) || _here(b));

/// Whether both have a checksum of the same kind. Unknown counts as not.
Future<bool> haveCommonHash(RcloneClient client, String a, String b) async {
  try {
    Future<Set<Object?>> of(String fs) async => {
      ...(await client.rpc('operations/fsinfo', {'fs': fs}))['Hashes']
          as List<Object?>,
    };
    return (await of(a)).intersection(await of(b)).isNotEmpty;
  } catch (_) {
    return false;
  }
}

/// [kSizeOnlyHere] where it is so for a run between [a] and [b], else null.
Future<String?> sizeOnlyNote(
  RcloneClient? client,
  String a,
  String b,
  FileTimes? times,
) async =>
    client != null &&
        sizeMayBeAll(a, b, times) &&
        !await haveCommonHash(client, a, b)
    ? kSizeOnlyHere
    : null;

/// Said before and after a run that could compare sizes only.
const String kSizeOnlyHere =
    'This phone does not let apps set the date of a file, and the two sides '
    'have no other way to compare contents, so only file sizes are compared. '
    'A file that was changed but kept the same size is not copied.';

/// The same for a two-way task that was set up to compare by size.
const String kSizeOnlyTask =
    'This phone does not let apps set the date of a file, so this task '
    'compares file sizes only. A file that was changed but kept the same size '
    'is not copied.';

/// Said at "Skip newer" when the source is this phone's storage. The true time
/// of such a file is not known any more.
const String kCopiedTimesNote =
    'Older versions of Airclone gave files they copied to this phone the date '
    'of the copy, so such a file can look newer than it is.';

/// Why "Keep file details" is not there for a folder of this phone, and said
/// of a run that left it out. A storage that refuses a time refuses the other
/// details too, and every file would fail.
const String kNoFileDetails =
    'This phone does not allow file details to be set.';

/// Whether file details cannot be written to [to].
bool refusesDetails(String to, FileTimes? times) =>
    times == FileTimes.refused && _here(to);

/// What the console adds to the command [verb] with [args], and says about it,
/// so that it compares like the app does.
({List<String> add, String? note}) consoleTimes(
  String verb,
  List<String> args,
  FileTimes? times,
) {
  const none = (add: <String>[], note: null);
  const oneWay = {'copy', 'copyto', 'move', 'moveto', 'sync'};
  if (times == null || (verb != 'bisync' && !oneWay.contains(verb))) {
    return none;
  }
  final paths = args.where((a) => !a.startsWith('-')).toList();
  if (times == FileTimes.kept) {
    final up =
        verb != 'bisync' &&
        paths.length > 1 &&
        _here(paths[0]) &&
        !_here(paths[1]);
    return up ? (add: const ['--no-update-modtime'], note: null) : none;
  }
  final chosen = args.any(
    (a) =>
        a == '-c' ||
        a.startsWith('--checksum') ||
        a.startsWith('--size-only') ||
        a.startsWith('--compare'),
  );
  if (chosen || !paths.any(_here)) return none;
  const why = 'This phone does not allow file times to be set';
  // Its listings are made with a comparison and cannot change it.
  return verb == 'bisync'
      ? (
          add: const [],
          note:
              '$why: files are compared by size only. A first run with '
              '--checksum compares contents.',
        )
      : (add: const ['--checksum'], note: '$why: added --checksum.');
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
