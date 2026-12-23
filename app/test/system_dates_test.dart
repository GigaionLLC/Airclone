import 'dart:io';
import 'dart:ui' show Locale;

import 'package:airclone/src/state/system_dates.dart';
import 'package:airclone/src/state/system_dates_io.dart';
import 'package:flutter_test/flutter_test.dart';

String _windows(String date, String time, DateTime at) {
  String part(String format) => windowsDate(
    format,
    at,
    am: 'AM',
    pm: 'PM',
    name: (letters) => switch (letters) {
      'EEE' => 'Mon',
      'EEEE' => 'Monday',
      'MMM' => 'Jan',
      _ => 'January',
    },
  );
  return '${part(date)} ${part(time)}';
}

void main() {
  final morning = DateTime(2026, 1, 5, 9, 7);
  final evening = DateTime(2026, 11, 15, 14, 20);
  final midnight = DateTime(2026, 11, 15, 0, 5);

  test('the region of Windows', () {
    for (final (region, date, time, wanted) in [
      ('US', 'M/d/yyyy', 'h:mm tt', ['1/5/2026 9:07 AM', '11/15/2026 2:20 PM']),
      ('GB', 'dd/MM/yyyy', 'HH:mm', ['05/01/2026 09:07', '15/11/2026 14:20']),
      ('DE', 'dd.MM.yyyy', 'HH:mm', ['05.01.2026 09:07', '15.11.2026 14:20']),
      ('JP', 'yyyy/MM/dd', 'H:mm', ['2026/01/05 9:07', '2026/11/15 14:20']),
      (
        'BG',
        "d.M.yyyy 'г.'",
        'H:mm',
        [
          ...['5.1.2026 г. 9:07', '15.11.2026 г. 14:20'],
        ],
      ),
      (
        'own',
        'ddd, d MMM yy',
        'hh:mm:ss t',
        [
          ...['Mon, 5 Jan 26 09:07:00 A', 'Mon, 15 Jan 26 02:20:00 P'],
        ],
      ),
    ]) {
      expect(
        [_windows(date, time, morning), _windows(date, time, evening)],
        wanted,
        reason: region,
      );
    }
    expect(_windows('d', 'h:mm tt', midnight), '15 12:05 AM');
  });

  test('the language elsewhere', () {
    String at(Locale l, {bool use24 = false}) =>
        languageDateTime(evening, locale: l, use24: use24);
    expect(at(const Locale('en', 'US')), '11/15/2026 2:20 PM');
    expect(at(const Locale('en', 'US'), use24: true), '11/15/2026 14:20');
    expect(at(const Locale('en', 'GB')), '15/11/2026 14:20');
    expect(at(const Locale('de', 'DE')), '15.11.2026 14:20');
    expect(at(const Locale('ja', 'JP')), '2026/11/15 14:20');
    expect(
      at(
        const Locale.fromSubtags(
          languageCode: 'zh',
          scriptCode: 'Hans',
          countryCode: 'CN',
        ),
      ),
      '2026/11/15 14:20',
    );
    // A language nobody has heard of.
    expect(at(const Locale('qq')), '11/15/2026 2:20 PM');
  });

  test('a test does not read the settings of the computer', () {
    expect(readSystemFormats(), isNull);
  });

  test('what Windows itself answers', () {
    final formats = readWindowsFormats()!;
    expect(formats.date, contains('y'));
    expect(formats.date, contains('d'));
    expect(formats.time.toLowerCase(), contains('h'));
  }, skip: Platform.isWindows ? false : 'Windows only');
}
