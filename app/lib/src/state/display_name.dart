// Includes bidi controls, line and paragraph separators, and marks that can
// make an otherwise ordinary-looking name different from the one it resembles.
final _hiddenNameCharacter = RegExp(
  r'[\u0000-\u001F\u007F-\u009F\u00AD\u034F\u061C\u180E'
  r'\u200B-\u200F\u2028-\u202E\u2060-\u206F\uFEFF]',
);
final _shapingLetter = RegExp(
  r'^[\u0600-\u08FF\u0900-\u0DFF\u1000-\u109F\u1780-\u17FF'
  r'\uA8E0-\uA8FF\uA9E0-\uA9FF\uAA60-\uAA7F]$',
);
final _letter = RegExp(r'^\p{Letter}$', unicode: true);
// The analyzer does not know these Unicode property names; Dart does.
final _markOrModifier = RegExp(
  // ignore: valid_regexps
  r'^[\p{Mark}\p{Emoji_Modifier}]$',
  unicode: true,
);
final _pictograph = RegExp(
  // ignore: valid_regexps
  r'^\p{Extended_Pictographic}$',
  unicode: true,
);

/// Shows invisible controls in a name or path as visible code points.
/// Use the original string for operations, matching, sorting and clipboard.
String displayName(String name) {
  if (!_hiddenNameCharacter.hasMatch(name)) return name;
  return name.replaceAllMapped(_hiddenNameCharacter, (match) {
    final sign = match[0]!.codeUnitAt(0);
    if (sign == 0x200C || sign == 0x200D) {
      final before = _neighbor(
        name.substring(0, match.start).runes.toList().reversed,
      );
      final after = _neighbor(name.substring(match.end).runes);
      if (before != null &&
          after != null &&
          (_shapes(before) && _shapes(after) ||
              sign == 0x200D &&
                  _pictograph.hasMatch(before) &&
                  _pictograph.hasMatch(after))) {
        return match[0]!;
      }
    }
    final hex = sign.toRadixString(16).toUpperCase().padLeft(4, '0');
    return '\u27E6U+$hex\u27E7';
  });
}

String? _neighbor(Iterable<int> runes) {
  for (final rune in runes) {
    final character = String.fromCharCode(rune);
    if (!_markOrModifier.hasMatch(character)) return character;
  }
  return null;
}

bool _shapes(String character) =>
    _shapingLetter.hasMatch(character) && _letter.hasMatch(character);

/// [displayName] for a whole message, which may name files: line breaks and
/// tabs of the message itself stay.
String displayText(String text) =>
    text.splitMapJoin(RegExp(r'\r?\n|\t'), onNonMatch: displayName);
