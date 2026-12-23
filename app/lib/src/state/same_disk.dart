/// Whether folders of this computer are on one disk, so that a drop between them
/// moves files and does not copy them, as in the file manager of the system.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'host_platform.dart';

/// Where the system says that something is.
@immutable
class OnDisk {
  const OnDisk(this.disk, {this.isLink = false});

  /// The device and where it is mounted: between two mounts of one device
  /// nothing can be moved without a copy.
  final String disk;

  /// Whether it is a link itself, which is not followed here.
  final bool isLink;
}

/// Asks the system where [paths] are, in their order. Null when any of them
/// cannot be told. With [follow] a link stands for what it leads to.
typedef AskDisk =
    Future<List<OnDisk>?> Function(List<String> paths, {required bool follow});

/// Null where nothing is asked: on Windows the path tells it.
final askDiskProvider = Provider<AskDisk?>(
  (_) => HostPlatform.isLinux || HostPlatform.isMacOS ? _stat : null,
);

final sameDiskProvider = ChangeNotifierProvider<SameDisk>(
  (ref) => SameDisk(ref.watch(askDiskProvider)),
);

/// The drive or the share that a Windows path begins with, or null when it does
/// not begin with one.
String? diskInPath(String path, {bool? windows}) {
  final p = path.replaceAll(r'\', '/').toLowerCase();
  final drive = RegExp('^[a-z]:(?=/|\$)').stringMatch(p);
  if (drive != null || !(windows ?? HostPlatform.isWindows)) return drive;
  // Not `//?/` and `//./`, which are other ways to write a path.
  return RegExp(r'^//[^/?.][^/]*/[^/]+').stringMatch(p);
}

/// Answers at once, because it is asked while files are held over something.
/// What it does not know yet it finds out meanwhile, and then says so to its
/// listeners. Until then the answer is no: a copy leaves everything in place.
class SameDisk extends ChangeNotifier {
  SameDisk(this._ask, [this._now = DateTime.now]);
  final AskDisk? _ask;
  final DateTime Function() _now;

  final _folders = <String, ({String? disk, DateTime at})>{};
  final _asking = <String>{};
  final _dragged = Expando<_Dragged>();

  /// Another disk can come to the same folder. An older answer still counts until
  /// the new one is there.
  static const _fresh = Duration(seconds: 5);

  /// Whether everything in [drag] is on the disk that [folder] is on. [drag] is
  /// asked about once, so it has to be another object for the next drag: from
  /// [from] come the paths of the folders things are dragged from, and of the
  /// folders among those things, which can be other disks themselves.
  bool isOne(
    Object drag,
    ({Iterable<String> folders, Iterable<String> dragged}) Function() from,
    String folder,
  ) {
    final to = diskOf(folder);
    final own = (_dragged[drag] ??= _find(from())).disk;
    return to != null && own == to;
  }

  /// The disk of [folder] as far as it is known now.
  String? diskOf(String folder) {
    final ask = _ask;
    if (diskInPath(folder) case final disk?) return disk;
    if (ask == null) return null;
    final known = _folders[folder];
    if ((known == null || _now().difference(known.at) > _fresh) &&
        _asking.add(folder)) {
      ask([folder], follow: true).then((said) {
        _asking.remove(folder);
        final disk = said?.single.disk;
        _folders[folder] = (disk: disk, at: _now());
        if (disk != known?.disk) _tell();
      });
    }
    return known?.disk;
  }

  _Dragged _find(({Iterable<String> folders, Iterable<String> dragged}) from) {
    final found = _Dragged();
    final folders = from.folders.toSet().toList();
    final named = {for (final f in folders) diskInPath(f)};
    final ask = _ask;
    if (!named.contains(null)) {
      if (named.length == 1) found.disk = named.single;
    } else if (ask != null) {
      () async {
        final all = <OnDisk>[];
        for (final (paths, follow) in [
          (folders, true),
          (from.dragged.toList(), false),
        ]) {
          // A command line has a limit.
          for (var i = 0; i < paths.length; i += 200) {
            final some = paths.skip(i).take(200).toList();
            final said = await ask(some, follow: follow);
            if (said == null) return;
            all.addAll(said);
          }
        }
        if (all.any((d) => d.isLink || d.disk != all.first.disk)) return;
        found.disk = all.firstOrNull?.disk;
        _tell();
      }();
    }
    return found;
  }

  var _gone = false;
  void _tell() {
    if (!_gone) notifyListeners();
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}

class _Dragged {
  String? disk;
}

Future<List<OnDisk>?> _stat(List<String> paths, {required bool follow}) async {
  if (paths.isEmpty) return const [];
  final mac = HostPlatform.isMacOS;
  try {
    final said = await Process.run('stat', [
      if (follow) '-L',
      // The mount point comes last: it can have any sign in it.
      ...mac ? const ['-f', '%d %p'] : const ['--printf', r'%d %f %m\0'],
      '--',
      ...paths,
    ]);
    if (said.exitCode != 0) return null;
    final lines = '${said.stdout}'.split(mac ? '\n' : '\x00')..removeLast();
    if (lines.length != paths.length) return null;
    return [
      for (final line in lines)
        if (RegExp(r'^(\d+) ([0-9a-f]+) ?', dotAll: true).firstMatch(line)
            case final m?)
          OnDisk(
            '${m[1]} ${line.substring(m.end)}',
            isLink: int.parse(m[2]!, radix: mac ? 8 : 16) & 0xF000 == 0xA000,
          )
        else
          throw FormatException(line),
    ];
  } catch (_) {
    return null;
  }
}
