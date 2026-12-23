/// Dates and times the way the system writes them: on Windows as its region
/// settings say, elsewhere as is usual in the language of the system.
library;

import 'dart:ui' show Locale;

import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import 'system_dates_io.dart'
    if (dart.library.js_interop) 'system_dates_web.dart';

typedef SystemFormats = ({String date, String time, String am, String pm});

final SystemFormats? _formats = readSystemFormats();

/// [time], which is local, as a short date and time such as `1/5/2026 2:20 PM`.
/// [use24] is the switch for hours up to 24 that some systems have; without it
/// the language decides.
String systemDateTime(
  DateTime time, {
  required Locale locale,
  bool use24 = false,
}) {
  final set = _formats;
  if (set == null) return languageDateTime(time, locale: locale, use24: use24);
  String part(String format) => windowsDate(
    format,
    time,
    am: set.am,
    pm: set.pm,
    name: (pattern) => _of(locale, pattern).format(time),
  );
  return '${part(set.date)} ${part(set.time)}';
}

/// [systemDateTime] where only the language is known.
String languageDateTime(
  DateTime time, {
  required Locale locale,
  bool use24 = false,
}) {
  final date = _of(locale, 'yMd').format(time);
  final clock = _of(locale, use24 ? 'Hm' : 'jm').format(time);
  // The narrow space some languages have before AM is not in every font.
  return '$date $clock'.replaceAll(RegExp('[\u202f\u00a0]'), ' ');
}

/// Whether what `intl` knows of every language was loaded, which is needed once.
bool _loaded = false;
final _made = <(Locale, String), DateFormat>{};

DateFormat _of(Locale locale, String pattern) {
  if (!_loaded) {
    // Done when it returns: this one has everything at hand.
    initializeDateFormatting();
    _loaded = true;
  }
  return _made[(locale, pattern)] ??= DateFormat(
    pattern,
    Intl.verifiedLocale(
      locale.toString(),
      DateFormat.localeExists,
      onFailure: (_) => 'en_US',
    ),
  );
}

/// [time] in a [format] of the Windows region settings, such as `dd.MM.yyyy` or
/// `h:mm tt`. [name] gives the names of days and months, by the same letters.
String windowsDate(
  String format,
  DateTime time, {
  required String am,
  required String pm,
  required String Function(String letters) name,
}) {
  final out = StringBuffer();
  for (final m in _letters.allMatches(format)) {
    final part = m[0]!;
    String number(int value) => '$value'.padLeft(part.length > 1 ? 2 : 1, '0');
    out.write(switch (part[0]) {
      "'" =>
        part.length > 2
            ? part.substring(1, part.length - 1).replaceAll("''", "'")
            : '',
      'd' when part.length > 2 => name(part.length == 3 ? 'EEE' : 'EEEE'),
      'd' => number(time.day),
      'M' when part.length > 2 => name(part.length == 3 ? 'MMM' : 'MMMM'),
      'M' => number(time.month),
      'y' when part.length < 3 => number(time.year % 100),
      'y' => '${time.year}'.padLeft(4, '0'),
      // An era, which the years above do not count.
      'g' => '',
      'H' => number(time.hour),
      'h' => number(time.hour % 12 == 0 ? 12 : time.hour % 12),
      'm' => number(time.minute),
      's' => number(time.second),
      't' => switch (time.hour < 12 ? am : pm) {
        final word when part.length == 1 && word.isNotEmpty => word[0],
        final word => word,
      },
      _ => part,
    });
  }
  return out.toString().trim();
}

final _letters = RegExp("'(?:[^']|'')*'|d+|M+|y+|g+|H+|h+|m+|s+|t+|.");
