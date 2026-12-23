/// Typing in a file list to jump to a name.
library;

import 'text_fold.dart';

/// What one key did: the text typed so far, and the row to go to.
class TypeToFindResult {
  const TypeToFindResult(this.prefix, this.index);

  /// Everything typed so far, as typed.
  final String prefix;

  /// The row that matches, or null when no name starts with [prefix]. The
  /// selection should then stay where it is.
  final int? index;
}

/// Collects typed characters into a prefix and finds the row it means.
///
/// It only moves, it never filters. Rules:
///
/// - The first character looks from the row AFTER the current one, so typing a
///   letter again later goes on to the next match. More characters look from
///   the current row, so a match that still fits stays put. Both wrap around.
/// - The same letter over and over steps through the names starting with it.
/// - After [timeout] without a key the next one starts a new prefix.
/// - Case and accents do not matter.
///
/// The caller moves its current row to each match, and calls [reset] on
/// anything that breaks off typing: a click, an arrow key, another folder.
class TypeToFind {
  /// [clock] is any steadily growing time, for tests. The default does not
  /// notice the computer's clock being changed.
  TypeToFind({
    this.timeout = const Duration(seconds: 1),
    Duration Function()? clock,
  }) : _clock = clock ?? _steadyClock();

  final Duration timeout;
  final Duration Function() _clock;

  /// More than any name needs. A key that is held down must not grow the prefix
  /// forever.
  static const int maxCharacters = 256;

  /// What was typed, one entry per [type] call, so [backspace] takes back one
  /// whole character however many code units it has.
  final List<String> _typed = [];
  Duration _lastKey = Duration.zero;

  static Duration Function() _steadyClock() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  /// Whether a prefix is being typed right now. While it is, Space and
  /// Backspace belong to the prefix and not to the list.
  bool get isActive => _typed.isNotEmpty && _clock() - _lastKey < timeout;

  /// The current prefix, or an empty string once it has timed out.
  String get prefix => isActive ? _typed.join() : '';

  void reset() => _typed.clear();

  /// Adds [character] and looks for a match among [count] rows.
  ///
  /// [nameAt] gives a row's name, or null for a row that is not a file, such as
  /// a heading. [current] is the row the keyboard is on.
  ///
  /// Returns null when the key is not for type-to-find, and so is free for
  /// something else: a control character, a Space with nothing typed yet, or
  /// any key in an empty list.
  TypeToFindResult? type(
    String character, {
    required int count,
    required String? Function(int index) nameAt,
    int? current,
  }) {
    if (!isActive) reset();
    if (count <= 0 || character.isEmpty || _isControl(character)) return null;
    final starting = _typed.isEmpty;
    // Also refuses a lone accent, which would fold to nothing and match all.
    if (starting && foldName(character).trim().isEmpty) return null;

    if (_typed.length < maxCharacters) _typed.add(character);
    _lastKey = _clock();
    return _find(
      count,
      nameAt,
      current,
      afterCurrent: starting || _repeatedLetter != null,
    );
  }

  /// Takes back the last character and looks again from the current row.
  /// Returns null when nothing is being typed, so the key is free.
  TypeToFindResult? backspace({
    required int count,
    required String? Function(int index) nameAt,
    int? current,
  }) {
    if (!isActive) {
      reset();
      return null;
    }
    _typed.removeLast();
    _lastKey = _clock();
    if (_typed.isEmpty) return const TypeToFindResult('', null);
    return _find(count, nameAt, current, afterCurrent: false);
  }

  TypeToFindResult _find(
    int count,
    String? Function(int index) nameAt,
    int? current, {
    required bool afterCurrent,
  }) {
    final prefix = _typed.join();
    final wanted = _repeatedLetter ?? foldName(prefix);
    final hasCurrent = current != null && current >= 0 && current < count;
    final start = hasCurrent ? current + (afterCurrent ? 1 : 0) : 0;
    for (var step = 0; step < count; step++) {
      final index = (start + step) % count;
      final name = nameAt(index);
      if (name != null && foldedStartsWith(name, wanted)) {
        return TypeToFindResult(prefix, index);
      }
    }
    return TypeToFindResult(prefix, null);
  }

  /// The letter, folded, when the prefix is that same letter two or more times.
  String? get _repeatedLetter {
    if (_typed.length < 2) return null;
    final first = foldName(_typed.first);
    return _typed.every((c) => foldName(c) == first) ? first : null;
  }

  static bool _isControl(String character) {
    final unit = character.codeUnitAt(0);
    return unit < 0x20 || unit >= 0x7F && unit < 0xA0;
  }
}
