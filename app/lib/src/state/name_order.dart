/// The order people expect file names in: "Photo 2" before "Photo 10", case and
/// accents ignored.
library;

import 'dart:typed_data';

import 'text_fold.dart';

/// A name prepared for sorting. Build one per entry and sort those: comparing
/// two is then a plain string comparison, which is what keeps a folder of
/// 100,000 files quick.
///
/// The order, in short: punctuation, then numbers, then letters. A run of
/// digits counts as one number of any length (it is never parsed, so a name
/// that is nothing but digits is safe). Names that are equal by those rules,
/// such as "a", "A" and "á", or "7" and "007", fall back to comparing the exact
/// names, so only identical names compare as equal and the result never depends
/// on the order the entries arrived in.
class NameKey implements Comparable<NameKey> {
  NameKey(this.name) : _key = _sortKey(name);

  final String name;
  final String _key;

  @override
  int compareTo(NameKey other) {
    final byKey = _key.compareTo(other._key);
    return byKey != 0 ? byKey : name.compareTo(other.name);
  }

  @override
  bool operator ==(Object other) => other is NameKey && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => name;
}

/// Compares two names once. To sort a list, use [sortedByName] or keep
/// [NameKey]s, which do the preparation once per name and not per comparison.
int compareNames(String a, String b) => NameKey(a).compareTo(NameKey(b));

/// [items] in name order. Entries with the very same name, which some remotes
/// allow, keep the order they came in.
List<T> sortedByName<T>(Iterable<T> items, String Function(T item) nameOf) {
  final list = items.toList();
  final keys = [for (final item in list) NameKey(nameOf(item))];
  final order = List<int>.generate(list.length, (i) => i)
    ..sort((a, b) {
      final byName = keys[a].compareTo(keys[b]);
      return byName != 0 ? byName : a.compareTo(b);
    });
  return [for (final i in order) list[i]];
}

// The key is a string whose code units compare in the order wanted:
//
//   0x00-0x41  ASCII punctuation and control characters, closed up
//   0x42       other punctuation, followed by the character itself
//   0x50       a number: its length without leading zeros, then those digits
//   0x61-      letters and everything else, as they are
//
// A longer number is a bigger one, so putting the length first compares numbers
// by value. Two keys that agree up to a 0x50 both have a length next, so the
// length is only ever compared with another length.
const int _otherPunctuation = 0x42;
const int _number = 0x50;

/// Lengths from here on take three units, which keeps every unit below the
/// surrogate range.
const int _longNumber = 0x7FFF;

String _sortKey(String name) {
  final text = foldName(name);
  // The most a character can need is three units (a lone digit); a very long
  // number adds two more, but saves far more than that.
  final units = Uint16List(text.length * 3 + 1);
  var n = 0;
  var i = 0;
  while (i < text.length) {
    final unit = text.codeUnitAt(i);
    if (!_isDigit(unit)) {
      if (unit < 0x80) {
        units[n++] = _asciiRank(unit);
      } else {
        if (_isPunctuation(unit)) units[n++] = _otherPunctuation;
        units[n++] = unit;
      }
      i++;
      continue;
    }
    while (i < text.length && text.codeUnitAt(i) == 0x30) {
      i++;
    }
    final start = i;
    while (i < text.length && _isDigit(text.codeUnitAt(i))) {
      i++;
    }
    final length = i - start;
    units[n++] = _number;
    if (length < _longNumber) {
      units[n++] = length;
    } else {
      units[n++] = _longNumber;
      units[n++] = length >> 15;
      units[n++] = length & 0x7FFF;
    }
    for (var d = start; d < i; d++) {
      units[n++] = text.codeUnitAt(d);
    }
  }
  return String.fromCharCodes(units, 0, n);
}

bool _isDigit(int unit) => unit >= 0x30 && unit <= 0x39;

/// Closes the gaps digits and letters leave in ASCII, so that all of its
/// punctuation comes before [_number]. The text is lower case by now.
int _asciiRank(int unit) {
  if (unit < 0x30) return unit;
  if (unit <= 0x40) return unit - 0x0A; // : ; < = > ? @
  if (unit < 0x61) return unit - 0x24; // [ \ ] ^ _ `
  if (unit <= 0x7A) return unit; // a-z
  return unit - 0x3E; // { | } ~ DEL
}

/// Punctuation outside ASCII that turns up in names: Latin-1 signs, dashes and
/// curly quotes, and the East Asian brackets and full stops.
bool _isPunctuation(int unit) {
  if (unit <= 0xBF) return unit != 0xAA && unit != 0xB5 && unit != 0xBA;
  if (unit == 0xD7 || unit == 0xF7) return true;
  if (unit >= 0x2000 && unit <= 0x206F) return true;
  return unit >= 0x3000 && unit <= 0x3004 || unit >= 0x3008 && unit <= 0x3020;
}
