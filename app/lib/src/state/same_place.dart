import 'dart:convert';

import 'package:airclone_rc/airclone_rc.dart';

import '../rclone/models/remote.dart';
import 'disk_identity.dart';
import 'name_conflict.dart';
import 'places_apart.dart';
import 'remote_nature.dart';

/// Something at [path] on [fs]; an empty path is the top of it.
typedef Place = ({String fs, String path});

Place _in(Place folder, String inside) => (
  fs: folder.fs,
  path: [folder.path, inside].where((p) => p.isNotEmpty).join('/'),
);

/// The folder [place] is in, and its own name there.
({Place folder, String name}) splitOff(Place place) {
  if (place.path.isEmpty) {
    final (:folder, :name) = splitPlace(place.fs);
    return (folder: (fs: folder, path: ''), name: name);
  }
  final at = place.path.lastIndexOf('/');
  return (
    folder: (fs: place.fs, path: at < 0 ? '' : place.path.substring(0, at)),
    name: place.path.substring(at + 1),
  );
}

/// Two places as far as their names tell, and what they are on.
typedef _Question = ({Place x, Place y, Nature m, Nature n, String key});

/// Finds out whether two names lead to one and the same place, as a disk and a
/// WebDAV server on it do, or a remote and a drive it is mounted as.
///
/// The engine takes them for two remotes. It would send a file over itself and
/// then delete it as the source of the move.
///
/// Nothing in a listing proves it. So when the two look alike, an empty folder
/// with a new name is made on one side and looked for on the other, for a
/// moment. A server or a mount may show for minutes what it has read before, but
/// always passes on what is made through it, so one way may not be enough.
///
/// Many online services keep such a folder in their trash, and may tell others
/// about it. So it is made on a disk first, and online only when that leaves the
/// question open (see [_ask]).
class SamePlace {
  SamePlace(this.client, {this.identity = diskIdentity})
    : _natures = Natures(client);

  final RcloneClient client;
  final DiskIdentity identity;
  final Natures _natures;

  /// Whether [fs] may show for minutes what it has read before.
  Future<bool> mayBeBehind(String fs) async =>
      (await _natures.of(fs)).mayBeBehind;

  /// Where [place] is on a disk of this computer, as the system writes it. The
  /// path is null when that is not known.
  Future<({bool onDisk, String? path})> diskPath(Place place) async {
    final nature = await _natures.of(place.fs);
    return (onDisk: nature.onDisk, path: _below(nature.disk, place.path));
  }

  static String? _below(String? disk, String path) => disk == null
      ? null
      : [disk.endsWith('/') || path.isEmpty ? disk : '$disk/', path].join();

  /// What was found, for as long as pasting many files into one folder takes.
  final _found = <String, ({DateTime at, Future<bool?> one})>{};
  final _seeming = <(Place, Place, int), ({DateTime at, Future<bool> one})>{};
  static const _keep = Duration(minutes: 1);
  static int _count = 0;

  RcOperations get _ops => RcApi(client).operations;

  /// Whether [from] and [to] are the same file.
  ///
  /// With [compare] the two are looked at: what differs in size is not one. When
  /// it cannot be found out, two that are alike in name, size and time are.
  /// With [trusts] false, what a server says about [to] is not taken for the
  /// truth, not even that there is nothing: it may be minutes old.
  Future<bool> isOneFile(
    Place from,
    Place to, {
    bool compare = true,
    bool trusts = true,
  }) async {
    final (a, b) = (splitOff(from), splitOff(to));
    if (_isTold(from, to) || !_alike(a.name, b.name)) return false;
    Future<bool> sameName() async =>
        a.name == b.name || await _ignoresCase(to.fs);
    if (compare) {
      RcloneFile? one, other;
      try {
        one = await _ops.stat(from.fs, from.path);
        other = await _ops.stat(to.fs, to.path);
      } catch (_) {
        // The engine will not get at it either.
      }
      if (one != null && other != null && _sizesFit(one.size, other.size)) {
        return switch (await _isOne(a.folder, b.folder)) {
          false => false,
          true => await sameName(),
          null =>
            one.size == other.size && _timesFit(one.modTime, other.modTime),
        };
      }
    }
    return !trusts && await areOne(a.folder, b.folder) && await sameName();
  }

  /// Whether [a] and [b] are the same folder. An empty one is nobody's loss, and
  /// is not asked about. For [trusts] see [isOneFile].
  Future<bool> isOneFolder(Place a, Place b, {bool trusts = true}) async {
    if (_isTold(a, b)) return false;
    final one = await _share(a, b) ? await _isOne(a, b) : null;
    // When they are two, the folders around them are two as well.
    if (one != null || trusts) return one ?? false;
    final (x, y) = (splitOff(a), splitOff(b));
    return x.name.isNotEmpty &&
        _alike(x.name, y.name) &&
        await areOne(x.folder, y.folder) &&
        (x.name == y.name || await _ignoresCase(b.fs));
  }

  /// Whether two folders, which may be empty or not be listed yet, are one. They
  /// are not asked about when nothing suggests it, neither their names nor what
  /// is in them.
  Future<bool> areOne(Place a, Place b) async {
    if (_isTold(a, b)) return false;
    final now = DateTime.now();
    _seeming.removeWhere((_, f) => now.difference(f.at) > _keep);
    return await _seeming.putIfAbsent((a, b, PlacesApart.forgotten), () {
          final (x, y) = (_ownName(a), _ownName(b));
          // The top of a remote has no name.
          final seems = x == null || y == null
              ? _share(a, b)
              : Future.value(_alike(x, y));
          return (at: now, one: seems);
        }).one &&
        await _isOne(a, b) == true;
  }

  static String? _ownName(Place p) => placeOf(p.fs, p.path).skip(1).lastOrNull;

  /// Whether [target], which may not be there yet, is somewhere in [folder].
  ///
  /// That is told by the name of [folder], and by what is in the last folder on
  /// the way. With [byName] false, as for what a link leads to, it can have any
  /// name there, and what is on the way can be empty or not there yet. That takes
  /// a listing for each folder on the way.
  Future<bool> isInside(
    Place target,
    Place folder, {
    bool byName = true,
  }) async {
    if (_isTold(target, folder)) return false;
    final parent = splitOff(target).folder;
    final way = placeOf(parent.fs, parent.path).skip(1).toList();
    final own = _ownName(folder);
    final onDisk = _drive.hasMatch(placeOf(parent.fs).first);
    final any = !byName && (await _natures.of(parent.fs)).service == null;
    // The other remote may begin at the folder, or somewhere above it.
    var above = parent;
    for (var i = way.length; i >= 0; i--) {
      final at = above;
      above = splitOff(above).folder;
      if (i == 0
          ? own != null && onDisk
          : !any && (own == null || !_alike(way[i - 1], own))) {
        continue;
      }
      // An empty folder counts here too: the copy would go on in what it has just
      // made.
      if (!byName &&
          await _share(folder, at, orEmpty: true) &&
          await _isOne(folder, at) == true) {
        return true;
      }
      final same = _in(folder, way.skip(i).join('/'));
      if (await isOneFolder(same, parent)) return true;
    }
    return false;
  }

  /// Whether the names themselves tell where the two are. Those of a disk do
  /// not: it can be mounted, shared or linked under another one.
  static bool _isTold(Place a, Place b) {
    final (root, other) = (placeOf(a.fs).first, placeOf(b.fs).first);
    return root == other && root.contains(':') && !_drive.hasMatch(root);
  }

  static final _drive = RegExp(r'^[A-Za-z]:$');

  static bool _alike(String a, String b) => a.toLowerCase() == b.toLowerCase();

  /// Whether one file could have both sizes: a crypt shows less than is stored.
  static bool _sizesFit(int a, int b) {
    int stored(int n) => 32 + n + 16 * ((n + 0xffff) >> 16);
    return a < 0 || b < 0 || a == b || stored(a) == b || stored(b) == a;
  }

  static bool _timesFit(DateTime? a, DateTime? b) =>
      a != null && b != null && a.difference(b).inSeconds.abs() <= 2;

  /// Whether both are there and have something in common; with [orEmpty] two
  /// empty ones have.
  Future<bool> _share(Place a, Place b, {bool orEmpty = false}) async {
    try {
      final one = await _ops.listOrNull(b.fs, b.path, opt: Remote.namesOpt);
      if (one == null || one.isEmpty && !orEmpty) return false;
      final other = await _ops.listOrNull(a.fs, a.path, opt: Remote.namesOpt);
      if (other == null) return false;
      if (one.isEmpty) return other.isEmpty;
      final there = {for (final f in one) f.name: f};
      return other.any((f) {
        final twin = there[f.name];
        return twin != null &&
            twin.isDir == f.isDir &&
            (f.isDir || _sizesFit(f.size, twin.size));
      });
    } catch (_) {
      return false; // Mostly because one is not there.
    }
  }

  /// Whether two folders that are there are one, or null when neither can be
  /// written to.
  Future<bool?> _isOne(Place a, Place b) async {
    final q = await _question(a, b);
    final now = DateTime.now();
    _found.removeWhere((_, f) => now.difference(f.at) > _keep);
    return _found.putIfAbsent(q.key, () => (at: now, one: _ask(q))).one;
  }

  /// What is behind [a] and [b] at this moment. An answer holds only for the
  /// same question: the same remotes with the same settings.
  Future<_Question> _question(Place a, Place b) async {
    final (x, y) = (await _natures.mounted(a), await _natures.mounted(b));
    final (m, n) = (await _natures.of(x.fs), await _natures.of(y.fs));
    final key = jsonEncode([
      ...[a.fs, a.path, x.fs, x.path, m.config],
      ...[b.fs, b.path, y.fs, y.path, n.config],
      PlacesApart.forgotten,
    ]);
    return (x: x, y: y, m: m, n: n, key: key);
  }

  /// What to keep an answer under, or null when it cannot be told whether the
  /// next question is the same one: a disk can be another one under the same
  /// letter, and a link can lead elsewhere.
  Future<List<String>?> _pair(_Question q) async {
    final pair = <String>[];
    for (final (place, nature) in [(q.x, q.m), (q.y, q.n)]) {
      final config = nature.config;
      if (config == null) return null;
      pair.addAll([place.fs, place.path, config]);
      if (!nature.onDisk) continue;
      final path = _below(nature.disk, place.path);
      if (path == null) return null;
      final id = await identity(path);
      if (id == null) return null;
      pair.add(id);
    }
    return pair;
  }

  /// Something is made online only
  /// - on a file server, bucket or remote of an unknown kind, after the disk on
  ///   the other side has not settled it;
  /// - when both are online, on one of them, and on the other one too when
  ///   neither is a service that always shows what it has, or one is of an
  ///   unknown kind;
  /// - on a service, when the disk on the other side cannot be written to.
  ///
  /// Two different services are never asked, and an answer that needed something
  /// online is kept (see [PlacesApart]). A disk is always asked again.
  Future<bool?> _ask(_Question q) async {
    final (:x, :y, :m, :n, key: _) = q;
    if (_isTold(x, y)) {
      final (p, q) = (placeOf(x.fs, x.path), placeOf(y.fs, y.path));
      if (p.join('/') == q.join('/')) return true;
      if (!_alike(p.join('/'), q.join('/'))) return false;
    }
    final (one, other) = (m.service, n.service);
    if (one != null && other != null && one != other) return false;
    // Where it is made first: on a disk, or else not on a service.
    final swap = m.onDisk != n.onDisk ? m.onDisk : one == null && other != null;
    final (first, second) = swap ? (x, y) : (y, x);
    final (made, looked) = swap ? (m, n) : (n, m);

    final onDisks = made.onDisk && looked.onDisk;
    final pair = onDisks ? null : await _pair(q);
    final known = pair != null && await PlacesApart.has(pair);
    if (known && !made.onDisk) return false;
    final passesOn = made.onDisk || made.service != null || made.mayBeBehind;
    final showsAll = looked.service != null;
    final seen = await _shows(second, first, again: !known && showsAll);
    if (seen == true) return true;
    if (known) return false;
    if (seen == false &&
        passesOn &&
        showsAll &&
        !(looked.lags && one == other)) {
      if (pair != null) await PlacesApart.add(pair);
      return false;
    }
    final back = await _shows(first, second);
    if (back == false && pair != null) await PlacesApart.add(pair);
    return back ?? seen;
  }

  /// Whether what is made in [there] can be seen in [here]. With [again] it is
  /// looked for a second time, after a moment.
  Future<bool?> _shows(Place here, Place there, {bool again = false}) async {
    final name =
        'airclone-check-'
        '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_count++}';
    final mark = _in(there, name);
    final seen = _in(here, name);
    final up = client;
    var asFolder = true;
    var made = false;
    try {
      made = await _ops.stat(there.fs, there.path) == null;
      // Some servers have an answer for every name.
      if (await _ops.stat(seen.fs, seen.path) != null) return null;
      final features = (await _ops.fsInfo(there.fs))['Features'];
      // Object storage has no empty folders, and calls making one a success.
      if (features is Map && features['CanHaveEmptyDirectories'] == false) {
        if (up is! ObjectUploader) return null;
        asFolder = false;
        final bytes = List.filled(64, 0x20);
        await (up as ObjectUploader).putObject(
          mark.fs,
          mark.path,
          Stream.value(bytes),
          length: bytes.length,
        );
      } else {
        await _ops.mkdir(mark.fs, mark.path);
      }
      if (await _ops.stat(seen.fs, seen.path) != null) return true;
      if (!again) return false;
      await Future<void>.delayed(const Duration(milliseconds: 500));
      return await _ops.stat(seen.fs, seen.path) != null;
    } catch (_) {
      return null;
    } finally {
      try {
        await (asFolder
            ? _ops.rmdir(mark.fs, mark.path)
            : _ops.deleteFile(mark.fs, mark.path));
        // It may have made the folder around it as well. Removes no full one.
        if (made && asFolder && there.path.isNotEmpty) {
          await _ops.rmdir(there.fs, there.path);
        }
      } catch (_) {
        // It was not made.
      }
    }
  }

  Future<bool> _ignoresCase(String fs) async {
    try {
      final features = (await _ops.fsInfo(fs))['Features'];
      return !(features is Map && features['CaseInsensitive'] == false);
    } catch (_) {
      return true;
    }
  }
}
