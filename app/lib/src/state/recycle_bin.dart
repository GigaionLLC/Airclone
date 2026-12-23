/// The bin of the system: the Windows Recycle Bin, or the Trash of macOS and
/// Linux.
///
/// Only for files on a disk of the computer the engine runs on. What a remote
/// deletes is gone as far as Airclone is concerned, and so it is on a phone, a
/// tablet and a television, which have no bin of this kind.
///
/// Two rules hold everywhere here. Nothing is ever deleted for good without a
/// question that says so: a bin that does not take something throws, it does not
/// delete. And a bin gets the exact path that was picked: a name that cannot be
/// matched to one file on the disk is refused.
///
/// The bins themselves are in `native/recycle_bin*.dart`.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../native/recycle_bin.dart';
import '../rclone/models/remote.dart';
import 'host_platform.dart';

/// A file or folder below the root of a local remote. [path] is as the engine
/// lists it, with `/` between the folders.
typedef BinEntry = ({String path, bool isDir});

enum BinVerdict {
  /// The bin takes it.
  yes,

  /// It can only be deleted for good.
  no,

  /// It must not be deleted at all.
  never,
}

/// What a bin would do with one entry.
@immutable
class BinCheck {
  const BinCheck.yes() : verdict = BinVerdict.yes, why = null;
  const BinCheck.no([this.why]) : verdict = BinVerdict.no;
  const BinCheck.never(String this.why) : verdict = BinVerdict.never;

  final BinVerdict verdict;

  /// A whole sentence, or null when there is nothing to explain.
  final String? why;

  Map<String, Object?> toJson() => {
    'verdict': verdict.name,
    if (why != null) 'why': why,
  };

  /// Whatever is not a clear yes is a no.
  factory BinCheck.fromJson(Object? json) {
    final map = json is Map ? json : const <String, Object?>{};
    final why = map['why'] is String ? map['why'] as String : null;
    return switch (map['verdict']) {
      'yes' => const BinCheck.yes(),
      'never' => BinCheck.never(why ?? 'This cannot be deleted.'),
      _ => BinCheck.no(why),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is BinCheck && other.verdict == verdict && other.why == why;

  @override
  int get hashCode => Object.hash(verdict, why);

  @override
  String toString() => 'BinCheck(${verdict.name}, $why)';
}

/// The bin did not take it, and nothing happened to it. It can still be deleted
/// for good, after a question.
class BinRefused implements Exception {
  const BinRefused(this.why);

  /// A whole sentence.
  final String why;

  @override
  String toString() => why;
}

/// It could not be moved, for a reason that also stands in the way of deleting
/// it: another program has it open, it is not there any more.
class BinFailed implements Exception {
  const BinFailed(this.why);

  /// A whole sentence.
  final String why;

  @override
  String toString() => why;
}

abstract interface class RecycleBin {
  /// What the user calls the bin that takes things out of [folder] on the disk
  /// [fs], such as `Trash`. Null when there is none.
  Future<String?> nameFor(String fs, String folder);

  /// What would happen to each of [entries], in their order. Changes nothing.
  Future<List<BinCheck>> check(String fs, List<BinEntry> entries);

  /// Moves [entry] to the bin. Throws [BinRefused] or [BinFailed]; the entry is
  /// still there then.
  Future<void> put(String fs, BinEntry entry);
}

/// For a system without a bin.
class NoBin implements RecycleBin {
  const NoBin();

  @override
  Future<String?> nameFor(String fs, String folder) async => null;

  @override
  Future<List<BinCheck>> check(String fs, List<BinEntry> entries) async => [
    for (final _ in entries) const BinCheck.no(),
  ];

  @override
  Future<void> put(String fs, BinEntry entry) async =>
      throw const BinRefused('There is no bin here.');
}

/// The bin for what is deleted on the local disk. None in a test, which must
/// never touch the files of the computer it runs on.
final recycleBinProvider = Provider<RecycleBin>(
  (_) => HostPlatform.environment.containsKey('FLUTTER_TEST')
      ? const NoBin()
      : systemBin(),
);

/// Whether [remote] is a disk of this computer. Not one that is set up in the
/// engine's own list, such as an alias or a crypt over a folder: what is on
/// screen there need not be what is on the disk.
bool usesBin(Remote remote) => remote.isLocal;

typedef BinFolder = ({String fs, String folder});

/// The name of the bin that a folder's files go to, for the words in a menu.
/// Null while that is not known, so a menu never promises a bin too early.
final binNameProvider = FutureProvider.autoDispose.family<String?, BinFolder>((
  ref,
  at,
) async {
  try {
    return await ref.watch(recycleBinProvider).nameFor(at.fs, at.folder);
  } catch (_) {
    return null;
  }
});
