/// Human-readable formatting shared by CLI text outputs.
library;

import 'json_safe.dart';

String humanBytes(num? bytes) {
  if (bytes == null) return '-';
  if (bytes < 0) return '-';
  const units = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1000 && unit < units.length - 1) {
    value /= 1000;
    unit++;
  }
  if (unit == 0) return '${value.round()} B';
  final text = value.toStringAsFixed(1);
  return '$text ${units[unit]}';
}

String formatDate(Object? value) {
  if (value is! String || value.isEmpty) return '-';
  final match = RegExp(
    r'^(\d{4}-\d{2}-\d{2})[T ](\d{2}:\d{2})',
  ).firstMatch(value);
  if (match != null) return '${match.group(1)} ${match.group(2)}';
  return value;
}

String _safeText(Object? value) => value is String ? value : '$value';

String displayField(String exact, {Object? shown}) =>
    displayName(exact, shown: shown);

String safePlain(Object? value) =>
    value == null ? '' : displayName(_safeText(value));

String plural(int count, String singular, [String? pluralWord]) =>
    count == 1 ? '1 $singular' : '$count ${pluralWord ?? '${singular}s'}';
