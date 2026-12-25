/// A folder that macOS keeps closed to the app, told from one that is empty.
///
/// rclone's local backend leaves out what it may not open: it answers with an
/// empty list and no error, and with "directory not found" where it may not even
/// ask about the folder. In the sandbox of the Mac App Store that is every folder
/// whose access was lost, and "Empty folder" would read as if the files were gone.
/// So there, and only there, the app looks for itself. The engine runs inside the
/// app and may open what the app may open.
library;

import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/remote.dart';
import 'listing_error.dart';
import 'local_locations.dart' show foldersNeedGrantProvider;

/// Asks the system for one entry of [folder]. Returns why it refuses, or null
/// where it does not, or where it is about something else.
typedef FolderProbe = Future<String?> Function(String folder);

/// In place of a listing: the system did not let the app read the folder.
class ClosedFolder implements Exception {
  const ClosedFolder(this.why);
  final String why;
  @override
  String toString() => why;
}

/// What the engine would have said if it did not leave it out: rclone words it
/// `open /Users/me/Work: operation not permitted`.
Future<String?> probeFolder(String folder) async {
  try {
    await Directory(folder).list(followLinks: false).isEmpty;
    return null;
  } on FileSystemException catch (e) {
    return refusalOf(folder, e);
  }
}

/// The two refusals of a Mac. The sandbox and the privacy settings say EPERM (1),
/// which adding the folder again repairs; the rights of the folder itself say
/// EACCES (13), which it does not.
String? refusalOf(String folder, FileSystemException e) =>
    switch (e.osError?.errorCode) {
      1 => 'open $folder: operation not permitted',
      13 => 'open $folder: permission denied',
      _ => null,
    };

/// The path in a listing's `fs` when that is a folder of this Mac: `/Users/me/`
/// or `:local,copy_links=true:/Users/me/`. Null for a remote.
String? localPathOf(String fs) {
  if (fs.startsWith('/')) return fs;
  if (!fs.startsWith(':local')) return null;
  final at = fs.indexOf(':/');
  return at < 0 ? null : fs.substring(at + 1);
}

/// Whether [error] is a refusal that adding the folder again repairs.
bool looksNotPermitted(String error) =>
    error.toLowerCase().contains('operation not permitted');

/// Looks at the listings of folders on this computer.
class ClosedFolderCheck {
  const ClosedFolderCheck({required this.on, this.probe = probeFolder});

  /// Whether folders have to be added first. Where not, every listing goes
  /// through untouched.
  final bool on;
  final FolderProbe probe;

  /// [listing] of [path] on [remote], or a [ClosedFolder] in its place.
  Future<List<RcloneFile>> listing(
    Remote remote,
    String path,
    Future<List<RcloneFile>> listing,
  ) => on && remote.isLocal
      ? check(remote.fs, path, listing, (list) => list.isEmpty)
      : listing;

  /// The same for any answer: [isEmpty] says whether it lists nothing.
  Future<T> check<T>(
    String fs,
    String path,
    Future<T> answer,
    bool Function(T answer) isEmpty,
  ) async {
    final root = on ? localPathOf(fs) : null;
    if (root == null) return answer;
    final folder = path.isEmpty
        ? root
        : root.endsWith('/')
        ? '$root$path'
        : '$root/$path';
    final T got;
    try {
      got = await answer;
    } catch (e) {
      if (looksLikeMissingFolder('$e')) {
        if (await probe(folder) case final why?) throw ClosedFolder(why);
      }
      rethrow;
    }
    if (isEmpty(got)) {
      if (await probe(folder) case final why?) throw ClosedFolder(why);
    }
    return got;
  }
}

final closedFolderCheckProvider = Provider<ClosedFolderCheck>(
  (ref) => ClosedFolderCheck(on: ref.watch(foldersNeedGrantProvider)),
);
