/// What every command has to pass. There is no other way to an action: those
/// take an [AllowedCall], and only the gate can make one.
library;

import 'dart:collection';

import 'package:airclone_rc/airclone_rc.dart';

import '../state/display_name.dart';
import '../state/name_conflict.dart' show isWithin, placeOf;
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
    this.trace,
    this.at,
    this.resolve,
    this.othersSee,
    this.again,
  );

  final Caller caller;
  final String command;
  final Args args;
  final RcloneClient client;

  /// Those that the caller may know of, with what is allowed there.
  final List<(SavedPlace, Set<Permission>)> places;

  /// What `place` and `path` lead to, for a command that has them.
  final ResolvedPath? target;
  final CallTrace trace;

  /// The place that an argument names, with what is allowed there.
  final (SavedPlace, Set<Permission>) Function(String arg) at;

  /// The only way to a path in one of them.
  final Future<ResolvedPath> Function(SavedPlace place, String raw) resolve;

  /// Whether what is called [name] in a folder is in a place of which the user
  /// has said that others see it. Without a name it is the folder, and then also
  /// whether there is such a place in it.
  final Future<bool> Function(ResolvedPath folder, [String? name]) othersSee;

  /// The same call with everything checked anew, for what is done later. Throws
  /// when it is not allowed any more.
  final Future<AllowedCall> Function() again;
}

/// What the list of what was done says beside the answer. The label of a place is
/// in it only once the caller may know it too.
class CallTrace {
  String place = '';
  String toPlace = '';

  /// Where the arguments do not say it.
  String? path;
  String? toPath;
  bool allowed = false;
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

  /// Of all assistants together, and of all terminals. Apart, because a command
  /// asks once a second how far a copy is, and that must not lock the others out.
  static const callsPerMinute = 60;
  static const cliCallsPerMinute = 600;
  final _assistantCalls = Queue<DateTime>();
  final _cliCalls = Queue<DateTime>();

  /// Counted here and not in the program that asks, which can be started anew.
  void _count(Caller caller) {
    final now = _now();
    final calls = caller.cli ? _cliCalls : _assistantCalls;
    while (calls.isNotEmpty &&
        now.difference(calls.first).abs() >= const Duration(minutes: 1)) {
      calls.removeFirst();
    }
    if (calls.length >= (caller.cli ? cliCallsPerMinute : callsPerMinute)) {
      throw const AssistantError(AssistantCode.tooMany);
    }
    calls.add(now);
  }

  /// Every path argument with `/` alone made the top of the place.
  static Args _withTopPaths(Args args) {
    final out = Map<String, Object?>.from(args);
    for (final key in const ['path', 'srcPath', 'dstPath', 'parent']) {
      if (out[key] case final String value) out[key] = topPath(value);
    }
    if (out['paths'] case final List paths) {
      out['paths'] = [for (final p in paths) p is String ? topPath(p) : p];
    }
    return out;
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
    if (!again) _count(caller);
    final fixed = _withTopPaths(args);
    checkArgs(command, fixed);

    final now = await settings.load();
    if (now.damaged) throw const AssistantError(AssistantCode.settingsDamaged);
    if (!(caller.cli ? now.cliEnabled : now.enabled)) {
      if (command == 'console') {
        if (!caller.cli) {
          throw const AssistantError(AssistantCode.consoleForbidden);
        }
        throw const AssistantError(AssistantCode.consoleOff);
      }
      throw AssistantError(
        caller.cli ? AssistantCode.cliOff : AssistantCode.off,
      );
    }
    if (command == 'console') {
      if (!caller.cli) {
        throw const AssistantError(AssistantCode.consoleForbidden);
      }
      if (!now.consoleEnabled) {
        throw const AssistantError(AssistantCode.consoleOff);
      }
    }

    final client = await engine();
    final catalog = await places(client);
    final open = await _open(caller, now, catalog);

    // The place is resolved once and put in as its id, so every later check
    // (rights, paths, questions, audit and a queued job's second look) uses
    // the same place even when it was given by its name.
    (SavedPlace, Set<Permission>) at(String arg) {
      final (place, allow) = _find(caller, open, fixed[arg] as String);
      fixed[arg] = place.id;
      return (place, allow);
    }

    final src = fixed.containsKey('srcPlace') ? at('srcPlace') : null;
    final dst = fixed.containsKey('dstPlace') ? at('dstPlace') : null;
    final one = fixed.containsKey('place') ? at('place') : null;
    trace.place = (one ?? src)?.$1.label ?? '';
    trace.toPlace = dst?.$1.label ?? '';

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

    final path = fixed['path'];
    final follows = followsLinks();
    Future<ResolvedPath> resolve(SavedPlace place, String raw) =>
        resolveInPlace(client, catalog, place, raw, followsLinks: follows);
    return AllowedCall._(
      caller,
      command,
      fixed,
      client,
      open,
      one == null || path is! String ? null : await resolve(one.$1, path),
      trace,
      at,
      resolve,
      (folder, [name]) => _othersSee(now, catalog, folder, name),
      () => check(caller, command, fixed, trace, again: true),
    );
  }

  /// Asked of every place that is marked so, not of the one the caller names: it
  /// can be a folder in that one.
  static Future<bool> _othersSee(
    AssistantSettings now,
    PlaceCatalog catalog,
    ResolvedPath folder,
    String? name,
  ) async {
    Future<List<List<String>>> ways(List<String> named, String? disk) async => [
      named,
      if (disk != null)
        if (await catalog.realPath(disk) case final real?) placeOf(real),
    ];
    final remote = folder.place.remote;
    final to = await ways(
      placeOf(remote.fs, folder.path),
      folder.onDisk ?? (remote.isLocal ? '${remote.fs}${folder.path}' : null),
    );
    for (final grant in now.places) {
      if (!grant.shared) continue;
      final disk = grant.disk;
      for (final marked in await ways(
        placeOf(disk ?? '${grant.remote}:', grant.root),
        disk == null ? null : '$disk${grant.root}',
      )) {
        for (final way in to) {
          Future<bool> within(List<String> a, List<String> b) =>
              isWithin(a, b, () async => true);
          if (await within([...way, ?name], marked) ||
              name == null && await within(marked, way)) {
            return true;
          }
        }
      }
    }
    return false;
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
    final named = [
      for (final p in open)
        if (p.$1.label == asked) p,
    ];
    if (caller.cli) {
      return switch (named.length) {
        0 => throw const AssistantError(AssistantCode.notFound),
        1 => named.single,
        _ => throw const AssistantError(AssistantCode.placeUnclear),
      };
    }
    return switch (named.length) {
      0 => throw AssistantError(
        AssistantCode.notAllowedPlace,
        'No place shared with assistants is called '
        '"${displayName(asked)}". Use the list of places.',
      ),
      1 => named.single,
      _ => throw const AssistantError(AssistantCode.placeUnclear),
    };
  }
}
