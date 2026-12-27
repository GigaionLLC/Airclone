/// What a paste has to know before it writes into a folder, without a screen.
library;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/remote.dart';
import 'engine_controller.dart';
import 'file_ops.dart';
import 'name_conflict.dart';
import 'replacement_check.dart';
import 'transfer_service.dart';

/// `read` of a [Ref], a `WidgetRef` or a [ProviderContainer].
typedef Reader = T Function<T>(ProviderListenable<T> provider);

/// Where the files that this browser is uploading will be. No job knows them.
final uploadsProvider = Provider<List<List<String>>>((_) => []);

/// The folder that is about to be written to, and the names taken there.
class Destination {
  Destination._(
    this.place,
    this.taken,
    this.ignoresCase,
    this._client,
    this._fs,
    this._path,
  ) : _canonical = {for (final n in taken) canonicalName(n)},
      _folded = {for (final n in taken) canonicalName(n.toLowerCase())};

  final List<String> place;
  final RcloneClient _client;
  final String _fs;
  final String _path;

  /// The names the person chose to replace, each with what was there, if that
  /// could be seen.
  final approved = <String, ReplacementCheck?>{};

  Future<ReplacementCheck> snapshot(String name) => ReplacementCheck.capture(
    _client,
    (fs: _fs, path: name.isEmpty ? _path : join(_path, name)),
  );

  /// Added to by [take] only.
  final Set<String> taken;
  final Set<String> _canonical;
  final Set<String> _folded;

  void take(String name) {
    taken.add(name);
    _canonical.add(canonicalName(name));
    _folded.add(canonicalName(name.toLowerCase()));
  }

  /// Names that what is being sent now will have there.
  final coming = <String>{};

  void takeForThis(String name) {
    take(name);
    coming.add(name);
  }

  /// Those of [taken] that are known to be folders, and known to be files. A
  /// remote that allows a name twice can have it in both.
  final folders = <String>{};
  final files = <String>{};

  /// Whether `A.txt` and `a.txt` are one file there. Asked at most once, and
  /// only when it matters.
  final Future<bool> Function() ignoresCase;

  /// Asks [remote] what is in [path]. Null when it does not say.
  ///
  /// FAIL CLOSED. An unreadable destination used to become an empty name set,
  /// which reads as "no collisions" and dispatches a plain overwrite — the one
  /// path that could destroy a file without ever asking. If we cannot see what is
  /// there, we do not write over it.
  ///
  /// With [mayBeNew] a folder that is not there is an empty one.
  static Future<Destination?> read(
    Reader ref,
    Remote remote,
    String path, {
    bool mayBeNew = false,
  }) async {
    final place = placeOf(remote.fs, path);
    final ops = ref(fileOpsProvider);
    Future<bool>? answer;
    Future<bool> ignoresCase() => answer ??= ops.ignoresCase(remote);
    final client = ref(engineControllerProvider).client;
    if (client == null) return null;
    try {
      // Taken now: the window can be gone later.
      final transfers = ref(transferServiceProvider);
      final uploads = ref(uploadsProvider);
      // What is still on its way first: a transfer that ends in between is
      // then in one of the two, or in both.
      final taken = await transfers.namesOnTheWay(place, ignoresCase);
      for (final u in [...uploads]) {
        if (u.length > place.length && await isWithin(u, place, ignoresCase)) {
          taken.add(u[place.length]);
        }
      }
      // listOrNull, not list: an answer with NO listing in it must reach the
      // fail-closed path below rather than arriving here as "empty folder".
      List<RcloneFile>? entries;
      try {
        entries = await RcApi(
          client,
        ).operations.listOrNull(remote.listFs, path, opt: Remote.namesOpt);
      } on RcloneException catch (e) {
        if (!mayBeNew || !e.message.contains('directory not found')) rethrow;
        entries = const [];
      }
      if (entries == null) return null;
      taken.addAll(entries.map((f) => f.name));
      return Destination._(place, taken, ignoresCase, client, remote.fs, path)
        ..folders.addAll([
          for (final f in entries)
            if (f.isDir) f.name,
        ])
        ..files.addAll([
          for (final f in entries)
            if (!f.isDir) f.name,
        ]);
    } catch (_) {
      return null;
    }
  }

  /// Whether [name] is taken.
  Future<bool> has(String name) async =>
      _canonical.contains(canonicalName(name)) ||
      (_folded.contains(canonicalName(name.toLowerCase())) &&
          await ignoresCase());

  /// Whether something there has [name] in another Unicode spelling.
  bool differentSpelling(String name, {required bool byCase}) {
    final compare = byCase ? name.toLowerCase() : name;
    final key = canonicalName(compare);
    return taken.any((old) {
      final spelling = byCase ? old.toLowerCase() : old;
      return spelling != compare && canonicalName(spelling) == key;
    });
  }
}
