/// What is typed into the path field, as text: how much of it is a folder that
/// is known, and which names it may be the start of. Pure.
library;

import 'package:flutter/foundation.dart';

import '../../rclone/models/remote.dart';
import '../layout_kit/address.dart';

/// Something the typed text may be the start of.
@immutable
class PathSuggestion {
  const PathSuggestion(this.head, this.name, this.tail);

  /// As it was typed, up to the name.
  final String head;
  final String name;

  /// What stands after it, so that the next name can follow.
  final String tail;

  String get text => '$head$name$tail';

  @override
  bool operator ==(Object other) =>
      other is PathSuggestion &&
      other.head == head &&
      other.name == name &&
      other.tail == tail;

  @override
  int get hashCode => Object.hash(head, name, tail);

  @override
  String toString() => text;
}

final _windowsPath = RegExp(r'^([A-Za-z]:|\\\\)');

/// What was typed or pasted, as an address: `~` is the user's own folder [home],
/// and the quotes that Windows puts around a copied path are not part of it.
/// Anything else is left as it is, spaces included: a name may have them.
String cleanTyped(String typed, {Remote? home}) {
  if (typed.length > 2 &&
      typed.startsWith('"') &&
      typed.endsWith('"') &&
      _windowsPath.hasMatch(typed.substring(1))) {
    return typed.substring(1, typed.length - 1);
  }
  if (home != null &&
      (typed == '~' || typed.startsWith('~/') || typed.startsWith(r'~\'))) {
    return addressOf(home, typed.length < 2 ? '' : typed.substring(2));
  }
  return typed;
}

/// [typed] cut before its last name: `work:Photos/Be` is `work:Photos/` and `Be`.
/// A backslash separates only where it cannot be part of a name.
({String head, String part}) cutTyped(
  String typed, {
  required Remote? current,
}) {
  final backslash =
      _windowsPath.hasMatch(typed) ||
      typed.startsWith(r'~\') ||
      !typed.contains(':') &&
          current != null &&
          current.isLocal &&
          _windowsPath.hasMatch(current.fs);
  var at = typed.lastIndexOf('/');
  if (backslash) {
    final other = typed.lastIndexOf(r'\');
    if (other > at) at = other;
  }
  // The remote itself; a colon further on is part of a name.
  if (at < 0) at = typed.indexOf(':');
  return (head: typed.substring(0, at + 1), part: typed.substring(at + 1));
}

/// What [typed] may be the start of. [foldersIn] answers with the folders that
/// are known to be in one, or null: this never asks a remote.
List<PathSuggestion> suggestPaths(
  String typed, {
  required Remote? current,
  required Iterable<Remote> places,
  required List<String>? Function(Remote remote, String path) foldersIn,
  Remote? home,
  int most = 8,
}) {
  final (:head, :part) = cutTyped(typed, current: current);
  final start = part.toLowerCase();
  bool fits(String name) =>
      name.toLowerCase().startsWith(start) &&
      // Hidden ones only when they are asked for.
      (start.startsWith('.') || !name.startsWith('.'));
  final Remote? remote;
  final String path;
  if (head.isEmpty) {
    (remote, path) = (current, '');
  } else {
    final at = readAddress(
      cleanTyped(head, home: home),
      current: current,
      places: places,
    );
    (remote, path) = (at.remote, at.path);
  }
  return [
    if (remote != null)
      for (final name in foldersIn(remote, path) ?? const <String>[])
        if (fits(name)) PathSuggestion(head, name, '/'),
    if (head.isEmpty && part.isNotEmpty)
      for (final r in places)
        if (!r.isLocal && fits(r.name)) PathSuggestion('', r.name, ':'),
  ].take(most).toList();
}

/// Whether Enter takes the first of [all] instead of going to what was [typed]: only while
/// the last name is not a whole one.
bool takesSuggestion(
  String typed,
  List<PathSuggestion> all, {
  required Remote? current,
}) {
  if (all.isEmpty) return false;
  final part = cutTyped(typed, current: current).part;
  return part.isNotEmpty && !all.any((s) => s.name == part);
}

/// [name] in [names]: letter by letter, or on a Windows disk ([remote]) without
/// telling capitals apart when nothing is spelled exactly so.
String? findName(Remote remote, Iterable<String> names, String name) {
  if (names.contains(name)) return name;
  if (!remote.isLocal ||
      !_windowsPath.hasMatch(remote.fs.replaceAll('/', r'\'))) {
    return null;
  }
  final small = name.toLowerCase();
  return names.where((n) => n.toLowerCase() == small).firstOrNull;
}
