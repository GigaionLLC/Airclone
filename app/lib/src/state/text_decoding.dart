import 'dart:convert';
import 'dart:typed_data';

/// The text in [bytes], whatever program wrote it: UTF-8, UTF-16 with its mark
/// at the start, or the one-byte letters of older Windows programs. With [cut]
/// the end is missing, and a letter can be cut in half there. Never throws.
String decodeText(List<int> bytes, {bool cut = false}) {
  if (bytes.length >= 2) {
    final (a, b) = (bytes[0], bytes[1]);
    if (a == 0xFF && b == 0xFE) return _utf16(bytes, Endian.little);
    if (a == 0xFE && b == 0xFF) return _utf16(bytes, Endian.big);
  }
  final text = const Utf8Decoder(allowMalformed: true).convert(bytes);
  var broken = 0, whole = 0;
  final units = text.codeUnits;
  final end = cut ? units.length - 3 : units.length;
  for (var i = 0; i < end; i++) {
    if (units[i] == 0xFFFD) {
      broken++;
    } else if (units[i] > 0x7F) {
      whole++;
    }
  }
  // A stray byte in a file that is UTF-8 otherwise does not make it another one.
  if (broken <= whole) return text;
  return String.fromCharCodes([
    for (final b in bytes)
      b >= 0x80 && b < 0xA0 ? _windows1252.codeUnitAt(b - 0x80) : b,
  ]);
}

String _utf16(List<int> bytes, Endian endian) {
  final data = ByteData.sublistView(Uint8List.fromList(bytes));
  return String.fromCharCodes([
    for (var i = 2; i + 1 < bytes.length; i += 2) data.getUint16(i, endian),
  ]);
}

/// What 0x80 to 0x9F are; five of them are nothing.
const _windows1252 =
    '\u20AC\uFFFD\u201A\u0192\u201E\u2026\u2020\u2021'
    '\u02C6\u2030\u0160\u2039\u0152\uFFFD\u017D\uFFFD'
    '\uFFFD\u2018\u2019\u201C\u201D\u2022\u2013\u2014'
    '\u02DC\u2122\u0161\u203A\u0153\uFFFD\u017E\u0178';
