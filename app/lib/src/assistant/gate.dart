/// What every command has to pass. There is no other way to an action: those
/// take an [AllowedCall], and only the gate can make one.
library;

import 'dart:collection';

import 'package:airclone_rc/airclone_rc.dart';

import '../state/places.dart';
import 'commands.dart';
import 'errors.dart';
import 'place_path.dart';
import 'settings.dart';

/// Who asks. Nothing in here is proven: whoever may connect is the user, or a
/// program that runs as the user.
class Caller {
  const Caller({required this.name, required this.cli, this.only});

  final String name;

  /// A command in a terminal, not an assistant.
  final bool cli;

  /// Narrows what the settings allow; null when it does not.
  final Set<Permission>? only;
}

class AllowedCall {
  const AllowedCall._(
    this.caller,
    this.command,
    this.args,
    this.client,
    this.places,
    this.target,
  );

  final Caller caller;
  final String command;
  final Args args;
  final RcloneClient client;

  /// Those that the caller may know of, with what is allowed there.
  final List<(SavedPlace, Set<Permission>)> places;

  /// What `place` and `path` lead to, for a command that has them.
  final ResolvedPath? target;
}

/// The label of the place a command is about, for the list of what was done.
/// Known only once the caller may know it too.
class CallTrace {
  String place = '';
}

class AssistantGate {
  AssistantGate({
    required this.settings,
    required this.engine,
    required this.places,
    required this.followsLinks,
    required this.actions,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final AssistantSettingsFile settings;

  /// The running engine, or an [AssistantError] that says why there is none.
  final Future<RcloneClient> Function() engine;
  final Future<PlaceCatalog> Function(RcloneClient client) places;

  /// Whether the engine was told to go into links on a disk.
  final bool Function() followsLinks;

  /// The commands that can be done. The others are refused here.
  final Set<String> actions;
  final DateTime Function() _now;

  static const callsPerMinute = 60;
  final _calls = Queue<DateTime>();

  /// Counted here and not in the program that asks, which can be started anew.
  void _count() {
    final now = _now();
    while (_calls.isNotEmpty &&
        now.difference(_calls.first).abs() >= const Duration(minutes: 1)) {
      _calls.removeFirst();
    }
    if (_calls.length >= callsPerMinute) {
      throw const AssistantError(AssistantCode.tooMany);
    }
    _calls.add(now);
  }

  /// Throws an [AssistantError] unless [caller] may do this now. The order
  /// matters: each check may say only what the ones before it allow to know.
  ///
  /// With [again] it is the same call as before, which counts once.
  Future<AllowedCall> check(
    Caller caller,
    String command,
    Args args,
    CallTrace trace, {
    bool again = false,
  }) async {
    if (!again) _count();
    checkArgs(command, args);

    final now = await settings.load();
    if (now.damaged) throw const AssistantError(AssistantCode.settingsDamaged);
    if (!(caller.cli ? now.cliEnabled : now.enabled)) {
      throw AssistantError(
        caller.cli ? AssistantCode.cliOff : AssistantCode.off,
      );
    }

    final client = await engine();
    final catalog = await places(client);
    final open = await _open(caller, now, catalog);

    (SavedPlace, Set<Permission>) at(String arg) =>
        _find(caller, open, args[arg] as String);
    final src = args.containsKey('srcPlace') ? at('srcPlace') : null;
    final dst = args.containsKey('dstPlace') ? at('dstPlace') : null;
    final one = args.containsKey('place') ? at('place') : null;
    trace.place = (one ?? src)?.$1.label ?? '';

    for (final (arg, needed) in needsOf(
      command,
      samePlace: src?.$1.id == dst?.$1.id,
    )) {
      if (at(arg).$2.contains(needed)) continue;
      throw AssistantError(
        AssistantCode.notAllowedPermission,
        'Not allowed: this assistant is not allowed to ${needed.words} here. '
        'Change this in Airclone Settings → Assistant access.',
      );
    }
    if (!actions.contains(command)) {
      throw const AssistantError(AssistantCode.notAvailable);
    }

    final path = args['path'];
    return AllowedCall._(
      caller,
      command,
      args,
      client,
      open,
      one == null || path is! String
          ? null
          : await resolveInPlace(
              client,
              catalog,
              one.$1,
              path,
              followsLinks: followsLinks(),
            ),
    );
  }

  /// The places that [caller] may know of.
  Future<List<(SavedPlace, Set<Permission>)>> _open(
    Caller caller,
    AssistantSettings now,
    PlaceCatalog catalog,
  ) async {
    Set<Permission> narrowed(Set<Permission> allow) =>
        caller.only == null ? allow : allow.intersection(caller.only!);
    if (caller.cli) {
      final all = narrowed({...Permission.values});
      return [for (final p in catalog.all) (p, all)];
    }
    return [
      for (final grant in now.places)
        if (narrowed(now.allowed(grant)) case final allow when allow.isNotEmpty)
          if (await grant.placeIn(catalog) case final place?) (place, allow),
    ];
  }

  (SavedPlace, Set<Permission>) _find(
    Caller caller,
    List<(SavedPlace, Set<Permission>)> open,
    String asked,
  ) {
    for (final p in open) {
      if (p.$1.id == asked) return p;
    }
    // One answer for a place that is not there and one that is not shared, so
    // that nobody finds out which places there are.
    if (!caller.cli) throw const AssistantError(AssistantCode.notAllowedPlace);
    final named = [
      for (final p in open)
        if (p.$1.label == asked) p,
    ];
    return switch (named.length) {
      0 => throw const AssistantError(AssistantCode.notFound),
      1 => named.single,
      _ => throw const AssistantError(AssistantCode.placeUnclear),
    };
  }
}
