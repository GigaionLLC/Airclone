/// What assistants and commands in a terminal may do, as the user has set it.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../rclone/models/remote.dart';
import '../state/places.dart';
import 'errors.dart';
import 'owner_file.dart';
import 'place_path.dart' show isPlainPath;

/// Stored by [name]. [words] go after "not allowed to".
enum Permission {
  look('see names and details'),
  read('read files'),
  add('add files or folders'),
  move('move or rename'),
  delete('delete or replace'),
  tasks('run saved tasks');

  const Permission(this.words);
  final String words;
}

/// The ready-made choices. Stored by [name].
enum AssistantSet {
  lookOnly({Permission.look}),
  lookAndRead({Permission.look, Permission.read}),
  organize({Permission.look, Permission.add, Permission.move}),
  everything({...Permission.values}),

  /// Each place has its own.
  custom(null);

  const AssistantSet(this.allow);
  final Set<Permission>? allow;
}

/// A place that the user has ticked.
@immutable
class PlaceGrant {
  const PlaceGrant({
    required this.label,
    this.remote,
    this.disk,
    this.root = '',
    required this.binding,
    this.allow = const {},
    this.shared = false,
    this.dryRunOnly = false,
  }) : assert((remote == null) != (disk == null));

  /// The grant for [place] as it is now.
  PlaceGrant.of(
    SavedPlace place, {
    required this.binding,
    this.allow = const {},
    this.shared = false,
    this.dryRunOnly = false,
  }) : label = place.label,
       remote = place.remote.isLocal ? null : place.remote.name,
       disk = place.remote.isLocal ? place.remote.fs : null,
       root = place.root;

  final String label;

  /// The name of the saved remote, or null when it is a folder of this computer:
  /// then [disk] is its path.
  final String? remote;
  final String? disk;

  /// The folder in it; empty for all of it.
  final String root;

  /// Where it led when the user ticked it ([PlaceCatalog.binding]).
  final String binding;

  /// Counts with [AssistantSet.custom] only.
  final Set<Permission> allow;

  /// Others can add files or see them.
  final bool shared;

  /// The assistant may plan changes here, but Airclone does not make them.
  final bool dryRunOnly;

  String get id => _asPlace(Remote(name: remote ?? '', type: '', fs: '')).id;

  SavedPlace _asPlace(Remote cloud) => SavedPlace(
    label: label,
    root: root,
    remote: disk == null
        ? cloud
        : Remote(name: label, type: 'local', fs: disk!, isLocal: true),
  );

  /// The place, or null while the grant is paused: it is gone, or leads
  /// elsewhere than when the user ticked it.
  Future<SavedPlace?> placeIn(PlaceCatalog now) async {
    final place = remote == null
        ? _asPlace(const Remote(name: '', type: '', fs: ''))
        : now.cloud(remote!, root: root, label: label);
    return place != null && await now.binding(place) == binding ? place : null;
  }

  PlaceGrant allowing(Set<Permission> allow) => PlaceGrant(
    label: label,
    remote: remote,
    disk: disk,
    root: root,
    binding: binding,
    allow: allow,
    shared: shared,
    dryRunOnly: dryRunOnly,
  );

  Map<String, Object?> toJson() => {
    'label': label,
    'remote': ?remote,
    'disk': ?disk,
    'root': root,
    'binding': binding,
    'allow': [for (final p in allow) p.name],
    'shared': shared,
    'dryRunOnly': dryRunOnly,
  };
}

@immutable
class AssistantSettings {
  const AssistantSettings({
    this.enabled = false,
    this.cliEnabled = false,
    this.consoleEnabled = false,
    this.set = AssistantSet.lookOnly,
    this.places = const [],
    this.damaged = false,
  });

  /// Assistant access.
  final bool enabled;

  /// Commands in a terminal.
  final bool cliEnabled;

  /// rclone commands in the terminal (needs [cliEnabled] too).
  final bool consoleEnabled;
  final AssistantSet set;
  final List<PlaceGrant> places;

  /// They are there and cannot be read, or a newer Airclone wrote them. Then
  /// everything is off.
  final bool damaged;

  static const schema = 1;

  Set<Permission> allowed(PlaceGrant grant) => set.allow ?? grant.allow;

  AssistantSettings copyWith({
    bool? enabled,
    bool? cliEnabled,
    bool? consoleEnabled,
    AssistantSet? set,
    List<PlaceGrant>? places,
  }) => AssistantSettings(
    enabled: enabled ?? this.enabled,
    cliEnabled: cliEnabled ?? this.cliEnabled,
    consoleEnabled: consoleEnabled ?? this.consoleEnabled,
    set: set ?? this.set,
    places: places ?? this.places,
  );

  /// The same, with what each place allows written down for that place.
  AssistantSettings get asCustom => copyWith(
    set: AssistantSet.custom,
    places: [for (final g in places) g.allowing(allowed(g))],
  );

  Map<String, Object?> toJson() => {
    'schema': schema,
    'enabled': enabled,
    'cliEnabled': cliEnabled,
    'consoleEnabled': consoleEnabled,
    'set': set.name,
    'places': [for (final g in places) g.toJson()],
  };

  /// Throws on anything that [toJson] would not have written: half of a
  /// permission is not to be guessed.
  static AssistantSettings fromJson(Object? json) {
    final all = _Fields(json);
    if (all.take<int>('schema') != schema) throw const FormatException();
    final settings = AssistantSettings(
      enabled: all.take('enabled'),
      cliEnabled: all.take('cliEnabled'),
      consoleEnabled: all.takeOptional<bool>('consoleEnabled') ?? false,
      set: AssistantSet.values.byName(all.take('set')),
      places: [for (final g in all.take<List>('places')) _grant(g)],
    );
    all.end();
    final ids = {for (final g in settings.places) g.id};
    if (ids.length != settings.places.length) throw const FormatException();
    return settings;
  }

  static PlaceGrant _grant(Object? json) {
    final one = _Fields(json);
    final remote = one.take<String?>('remote');
    final disk = one.take<String?>('disk');
    final root = one.take<String>('root');
    if ((remote == null) == (disk == null) || !isPlainPath(root)) {
      throw const FormatException();
    }
    final grant = PlaceGrant(
      label: one.take('label'),
      remote: remote,
      disk: disk,
      root: root,
      binding: one.take('binding'),
      allow: {
        for (final p in one.take<List>('allow'))
          Permission.values.byName(p as String),
      },
      shared: one.take('shared'),
      dryRunOnly: one.takeOptional<bool>('dryRunOnly') ?? false,
    );
    one.end();
    return grant;
  }
}

/// Every field has to be there and nothing else.
class _Fields {
  _Fields(Object? json) : _left = {...json as Map<String, dynamic>};
  final Map<String, dynamic> _left;

  T take<T>(String key) => _left.remove(key) as T;
  T? takeOptional<T>(String key) =>
      _left.containsKey(key) ? _left.remove(key) as T : null;

  void end() {
    if (_left.isNotEmpty) throw const FormatException();
  }
}

/// `assistant.json`. Only the Airclone that has the engine writes it.
class AssistantSettingsFile {
  AssistantSettingsFile(this.file);

  final File file;
  Future<void> _last = Future.value();

  /// Read anew for each command, so a switch that was turned off counts at once.
  Future<AssistantSettings> load() async {
    const damaged = AssistantSettings(damaged: true);
    try {
      final stat = await file.stat();
      if (stat.type == FileSystemEntityType.notFound) {
        // A link that leads nowhere is not a new installation.
        return await FileSystemEntity.isLink(file.path)
            ? damaged
            : const AssistantSettings();
      }
      if (stat.type != FileSystemEntityType.file ||
          stat.size > 1024 * 1024 ||
          othersMayWrite(stat)) {
        return damaged;
      }
      return AssistantSettings.fromJson(jsonDecode(await file.readAsString()));
    } catch (_) {
      // Also a TypeError, from a field of another kind.
      return damaged;
    }
  }

  /// Changes them, one change after the other. Damaged ones are left as they
  /// are: only the user can say that they are to be made anew ([startAnew]).
  Future<AssistantSettings> change(
    Future<AssistantSettings> Function(AssistantSettings now) how,
  ) => _inTurn(() async {
    final now = await load();
    if (now.damaged) throw const AssistantError(AssistantCode.settingsDamaged);
    return _write(await how(now));
  });

  /// Puts damaged settings aside and starts with everything off.
  Future<AssistantSettings> startAnew() => _inTurn(() async {
    if ((await load()).damaged) await file.rename('${file.path}.damaged');
    return _write(const AssistantSettings());
  });

  Future<AssistantSettings> _write(AssistantSettings next) async {
    await writeOwnerOnly(file, jsonEncode(next.toJson()));
    return next;
  }

  Future<T> _inTurn<T>(Future<T> Function() work) {
    final done = _last.then((_) => work());
    _last = done.then<void>((_) {}, onError: (_) {});
    return done;
  }
}
