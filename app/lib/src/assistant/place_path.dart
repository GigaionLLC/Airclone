/// The one way from a place and a path that somebody typed to what the engine is
/// asked for.
library;

import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';

import '../state/folder_lister.dart';
import '../state/host_platform.dart';
import '../state/places.dart';
import '../state/same_place.dart' show SamePlace;
import '../state/server_links.dart';
import 'errors.dart';

/// A path in a place, checked. The typed text is in [path] and [rel] only, never
/// in an `fs`: the engine reads a path as a path, but an `fs` as a remote with
/// options.
class ResolvedPath {
  const ResolvedPath._({
    required this.place,
    required this.rel,
    required this.path,
    required this.noLinksFs,
    required this.mayHaveLinks,
    required this.followsLinks,
    this.disk,
    this.onDisk,
  });

  final SavedPlace place;

  /// From the top of the place; empty for the place itself.
  final String rel;

  /// From the top of the remote.
  final String path;

  /// Shows a link to a folder as what it leads to.
  String get fs => place.remote.listFs;

  /// The same remote with its links left out. Everything that goes into folders
  /// by itself has to use this one, or it leaves the place.
  final String noLinksFs;

  /// Whether [fs] can show more than [noLinksFs].
  final bool mayHaveLinks;

  /// Whether the engine goes into links here by itself, by its flags or by the
  /// settings of the remote.
  final bool followsLinks;

  /// The folder of this computer that [path] starts from, also where the remote
  /// only leads to a disk. Null when it does not, or that is not known.
  final String? disk;

  /// Where it really is on a disk of this computer, past every link. Null when
  /// it is not on one, or that is not known.
  final String? onDisk;
}

/// Whether a name can be read as the way up. The engine writes `．` and `／` for a
/// dot and a slash that a name may not have, and some remotes are set up so that
/// it makes the real ones of them. For a server with Windows `\\` is a slash too.
bool _leadsAway(String name) =>
    const {'.', '．'}.contains(name) ||
    name
        .split(RegExp(r'[\\／]'))
        .any((part) => const {'..', '．．'}.contains(part.trimRight()));

/// A path of exactly `/` means the top of the place.
String topPath(String path) => path == '/' ? '' : path;

/// Whether [path] is names with `/` between them and stays below where it
/// starts. Odd names are fine: a service or a disk can have them.
bool isPlainPath(String path, {bool onWindowsDisk = false}) {
  if (path.isEmpty) return true;
  final names = path.split('/');
  return path.length <= 4096 &&
      names.length <= 64 &&
      !path.contains('\x00') &&
      names.every(
        (n) =>
            n.isNotEmpty &&
            !_leadsAway(n) &&
            // No file there has these, but Windows reads more into them.
            !(onWindowsDisk && RegExp(r'[\\:]|[. ]$').hasMatch(n)),
      );
}

/// Throws unless [raw] is in [place], also after following every link on the
/// way. [followsLinks] says that the engine was told to go into links.
Future<ResolvedPath> resolveInPlace(
  RcloneClient client,
  PlaceCatalog catalog,
  SavedPlace place,
  String raw, {
  bool followsLinks = false,
}) async {
  raw = topPath(raw);
  final links = catalog.mayHaveLinks(place);
  if (!isPlainPath(raw, onWindowsDisk: links && HostPlatform.isWindows)) {
    throw const AssistantError(AssistantCode.pathOutside);
  }
  final remote = place.remote;
  final path = [place.root, raw].where((p) => p.isNotEmpty).join('/');

  final follows = followsLinks || catalog.followsLinks(place);
  var noLinks = remote.fs;
  // Where the remote is on a disk of this computer, if that is known.
  var disk = remote.isLocal ? remote.fs : null;
  if (links) {
    if (remote.isDisk) {
      noLinks = remote.unlinkedFs;
    } else {
      final at = (await SamePlace(
        client,
      ).diskPath((fs: remote.fs, path: ''))).path;
      if (at != null && RegExp('^(/|[A-Za-z]:/)').hasMatch(at)) {
        disk = at.endsWith('/') ? at : '$at/';
        noLinks = ':local,copy_links=false:$disk';
      } else if (follows) {
        // It cannot be told here to leave the links on the disk behind it out.
        throw const AssistantError(AssistantCode.engine);
      } else {
        noLinks = await ServerLinks(client).without(remote.fs);
      }
    }
  }
  ResolvedPath resolved([String? onDisk]) => ResolvedPath._(
    place: place,
    rel: raw,
    path: path,
    noLinksFs: noLinks,
    mayHaveLinks: links,
    followsLinks: follows,
    disk: disk,
    onDisk: onDisk,
  );
  // The folder that the user has ticked can have become a link since.
  if (!links || path.isEmpty) return resolved();

  if (disk != null && await _exists('$disk$path')) {
    // The remote, the place in it, and the path in that.
    String? outer;
    for (final part in {'', place.root, path}) {
      final real = await catalog.realPath('$disk$part');
      if (real == null) throw const AssistantError(AssistantCode.notFound);
      if (outer != null &&
          real != outer &&
          !real.startsWith(outer.endsWith('/') ? outer : '$outer/')) {
        throw const AssistantError(AssistantCode.linkOutside);
      }
      outer = real;
    }
    return resolved(outer);
  }
  // Nobody can say where a link leads here, so none may be on the way. It is
  // looked for in the folder it is in: asked by its name, the engine follows it.
  final names = path.split('/');
  for (var i = 0; i < names.length; i++) {
    final folder = names.take(i).join('/');
    final own = await listNames(client, noLinks, folder);
    if (own.any((f) => f.name == names[i])) continue;
    final shown = await listNames(client, remote.listFs, folder);
    throw AssistantError(
      shown.any((f) => f.name == names[i])
          ? AssistantCode.linkOutside
          : AssistantCode.notFound,
    );
  }
  return resolved();
}

/// By this very name. For a few odd ones the engine has another than the disk.
Future<bool> _exists(String path) async =>
    await FileSystemEntity.type(path) != FileSystemEntityType.notFound;
