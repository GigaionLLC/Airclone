/// Folders for the clouds in the side bar: `Work/Clients`.
///
/// Which folder a remote is in is kept with the remote itself, as one more line
/// of its section in the rclone config:
///
///     [invoices]
///     type = s3
///     airclone_folder = Work/Clients
///
/// So it goes along with every copy of the config, whoever made it, and with
/// Airclone's own export and import. rclone passes over names it does not know,
/// keeps them when it writes the file, and has them in `config/dump`. A comment
/// would not do: rclone can put it into another section, and no call returns it.
///
/// Only on this device: folders without a remote, which ones are folded, and the
/// order (`side_bar_order.dart`).
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_layout.dart' show layoutPreferencesProvider;
import 'engine_controller.dart';
import 'remotes_provider.dart';
import 'side_bar_order.dart';
import 'stored_change.dart';

/// The name of the line in the rclone config. Never to be changed: it is in the
/// files of users.
const kCloudFolderKey = 'airclone_folder';

/// Deeper than anybody sorts, and an end to what a damaged file can ask for.
const _deepest = 12;

/// The folder written in a config, in one spelling. Empty for none.
String cloudFolderFrom(Object? written) => written is! String
    ? ''
    : [
        for (final n in written.split('/'))
          if (_clean(n) case final name when name.isNotEmpty) name,
      ].take(_deepest).join('/');

String _clean(String name) =>
    name.replaceAll(RegExp(r'[\x00-\x1f\x7f]+'), ' ').trim();

/// [name] in [folder], which is empty for the top.
String cloudFolderIn(String folder, String name) =>
    folder.isEmpty ? name : '$folder/$name';

String cloudFolderName(String folder) => folder.split('/').last;

/// The folder that [folder] is in; empty at the top.
String cloudFolderAbove(String folder) {
  final at = folder.lastIndexOf('/');
  return at < 0 ? '' : folder.substring(0, at);
}

bool cloudFolderWithin(String folder, String other) =>
    other.isEmpty || folder == other || folder.startsWith('$other/');

/// [folder] after [from] has become [to]. With an empty [to] what is in it goes
/// to the top.
String cloudFolderMoved(String folder, String from, String to) =>
    !cloudFolderWithin(folder, from) || from.isEmpty
    ? folder
    : folder == from
    ? to
    : cloudFolderIn(to, folder.substring(from.length + 1));

/// [folder] and all it is in, from the top down.
Iterable<String> cloudFolderPath(String folder) sync* {
  var at = '';
  if (folder.isEmpty) return;
  for (final name in folder.split('/')) {
    yield at = cloudFolderIn(at, name);
  }
}

/// How a folder is called in [SideBarList.clouds], where remotes have addresses
/// that begin with an @.
String cloudFolderKey(String folder) => 'folder:$folder';

@immutable
class CloudFolders {
  const CloudFolders({
    this.made = const {},
    this.folded = const {},
    this.moving = const {},
  });

  /// Folders that are there also without a remote in them.
  final Set<String> made;
  final Set<String> folded;

  /// Remotes by name, for as long as the engine has not written it down.
  final Map<String, String> moving;

  /// Where [remote] is: [written] in the config, or on its way.
  String of(String remote, String written) => moving[remote] ?? written;

  CloudFolders copyWith({
    Set<String>? made,
    Set<String>? folded,
    Map<String, String>? moving,
  }) => CloudFolders(
    made: made ?? this.made,
    folded: folded ?? this.folded,
    moving: moving ?? this.moving,
  );

  String toJson() =>
      jsonEncode({'made': made.toList(), 'folded': folded.toList()});

  /// Something unreadable is the same as nothing.
  static CloudFolders fromJson(String raw) {
    try {
      final all = jsonDecode(raw) as Map<String, dynamic>;
      Set<String> read(String key) => {
        if (all[key] case final List<dynamic> list)
          for (final f in list)
            if (cloudFolderFrom(f) case final folder when folder.isNotEmpty)
              folder,
      };
      return CloudFolders(made: read('made'), folded: read('folded'));
    } catch (_) {
      return const CloudFolders();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is CloudFolders &&
      setEquals(other.made, made) &&
      setEquals(other.folded, folded) &&
      mapEquals(other.moving, moving);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(made),
    Object.hashAllUnordered(folded),
    moving.length,
  );
}

final cloudFoldersProvider =
    NotifierProvider<CloudFoldersController, CloudFolders>(
      CloudFoldersController.new,
    );

/// Folded folders that are shown open for now, because the app went into one of
/// them by itself. The user's own choice in [CloudFolders.folded] stays.
final cloudFoldersOpenForNowProvider = StateProvider<Set<String>>(
  (_) => const {},
);

class CloudFoldersController extends Notifier<CloudFolders> {
  static const key = 'cloud_folders_v1';

  bool _changed = false;
  final _stored = StoredChanges<CloudFolders>(
    key,
    read: CloudFolders.fromJson,
    write: (f) => f.toJson(),
  );

  /// One after the other: two writes of the config at once could lose one.
  Future<void> _last = Future.value();

  @override
  CloudFolders build() {
    // Known before the first frame, or the rows would jump.
    final p = ref.read(layoutPreferencesProvider);
    if (p != null) return _read(p);
    unawaited(_load());
    return const CloudFolders();
  }

  static CloudFolders _read(SharedPreferences p) => switch (p.get(key)) {
    final String raw => CloudFolders.fromJson(raw),
    _ => const CloudFolders(),
  };

  Future<void> _load() async {
    try {
      final saved = _read(await SharedPreferences.getInstance());
      if (!_changed) state = saved;
    } catch (_) {
      // Nothing was made or folded.
    }
  }

  void _change(CloudFolders Function(CloudFolders now) how) {
    _changed = true;
    final here = state;
    state = how(here);
    if (state == here) return;
    unawaited(
      _stored
          .change(how, here: here)
          .then<void>(
            (next) => next == null
                ? null
                : state = next.copyWith(moving: state.moving),
          )
          // Closed meanwhile.
          .catchError((_) {}),
    );
  }

  void fold(String folder, bool folded) => _change(
    (now) => now.copyWith(
      folded: folded
          ? {...now.folded, folder}
          : ({...now.folded}..remove(folder)),
    ),
  );

  /// Makes [folder], unfolded and in sight.
  void make(String folder) => _change(
    (now) => now.copyWith(
      made: {...now.made, folder},
      folded: now.folded.difference({...cloudFolderPath(folder)}),
    ),
  );

  /// Puts remotes, by their names, into folders. Answers with what went wrong,
  /// or null. The rows move at once, and back if it cannot be written.
  Future<String?> put(Map<String, String> to) {
    final was = {
      for (final r in savedOnly(ref.read(remotesProvider).valueOrNull))
        if (!r.isLocal) r.name: state.of(r.name, r.folder),
    };
    to = {
      for (final e in to.entries)
        if (was[e.key] != null && was[e.key] != e.value) e.key: e.value,
    };
    if (to.isEmpty) return Future.value();
    state = state.copyWith(moving: {...state.moving, ...to});
    // A folder stays when the last one leaves it, until the user removes it.
    _change(
      (now) => now.copyWith(
        made: {
          ...now.made,
          for (final name in to.keys)
            if (was[name]!.isNotEmpty) was[name]!,
        },
      ),
    );
    final done = _last.then((_) => _write(to));
    _last = done.then<void>((_) {}, onError: (_) {});
    return done;
  }

  Future<String?> _write(Map<String, String> to) async {
    String? problem;
    for (final MapEntry(key: name, value: folder) in to.entries) {
      try {
        final client = ref.read(engineControllerProvider).client;
        if (client == null) throw StateError('The engine is not running.');
        await client.rpc('config/update', {
          'name': name,
          'parameters': {kCloudFolderKey: folder},
          // "all" makes rclone stop at the first question of its own instead of
          // starting the sign-in of that service, and nothing answers it.
          'opt': {'nonInteractive': true, 'all': true, 'noObscure': true},
        });
      } catch (e) {
        problem ??= '$e';
      }
    }
    try {
      ref.invalidate(remotesProvider);
      await ref.read(remotesProvider.future);
    } catch (_) {
      // The list says so itself.
    }
    state = state.copyWith(
      moving: {
        for (final e in state.moving.entries)
          // It can have been moved again meanwhile.
          if (to[e.key] != e.value) e.key: e.value,
      },
    );
    return problem;
  }

  /// [from] becomes [to]: another name, or another folder around it. What is in
  /// it goes along. An empty [to] is the top, see [remove].
  Future<String?> move(String from, String to) {
    if (from == to || from.isEmpty) return Future.value();
    String moved(String f) => cloudFolderMoved(f, from, to);
    final remotes = <String, String>{
      for (final r in savedOnly(ref.read(remotesProvider).valueOrNull))
        if (!r.isLocal)
          if (state.of(r.name, r.folder) case final f
              when f.isNotEmpty && cloudFolderWithin(f, from))
            r.name: moved(f),
    };
    ref
        .read(sideBarOrderProvider.notifier)
        .rename(
          SideBarList.clouds,
          (k) => k.startsWith('folder:')
              ? cloudFolderKey(moved(k.substring('folder:'.length)))
              : k,
        );
    final above = cloudFolderAbove(from) == cloudFolderAbove(to)
        ? ''
        : cloudFolderAbove(from);
    final done = put(remotes);
    _change(
      (now) => now.copyWith(
        made: {
          for (final f in {
            ...now.made,
            if (to.isNotEmpty) from,
            // Emptied by this, and still there.
            if (above.isNotEmpty) above,
          })
            if (moved(f) case final next when next.isNotEmpty) next,
        },
        folded: {
          for (final f in now.folded)
            if (moved(f) case final next when next.isNotEmpty) next,
        },
      ),
    );
    return done;
  }

  /// Takes [folder] away. What is in it moves one level up.
  Future<String?> remove(String folder) {
    ref
        .read(sideBarOrderProvider.notifier)
        .forget(SideBarList.clouds, cloudFolderKey(folder));
    return move(folder, cloudFolderAbove(folder));
  }
}
