/// Small display formatters (bytes, relative time). Mirrors the "12-utility-standards"
/// intent — keep precision rules in one place.
String humanSize(int bytes) {
  if (bytes < 0) return '—';
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB', 'PB'];
  double value = bytes / 1024;
  var i = 0;
  while (value >= 1024 && i < units.length - 1) {
    value /= 1024;
    i++;
  }
  return '${value.toStringAsFixed(value >= 10 ? 0 : 1)} ${units[i]}';
}

/// 5000 as "5,000".
String groupedNumber(int n) =>
    '$n'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

/// An rclone rate for people: "1M" as "1 MB/s". One that is not a plain number
/// and a unit stays as it is.
String rateLabel(String rate) {
  final m = RegExp(
    r'^(\d+(?:\.\d+)?)([kmgt])(?:i?b?)?$',
    caseSensitive: false,
  ).firstMatch(rate.trim());
  return m == null ? '$rate/s' : '${m[1]} ${m[2]!.toUpperCase()}B/s';
}

String relativeTime(DateTime? time) {
  if (time == null) return '';
  final diff = DateTime.now().difference(time);
  if (diff.inSeconds < 60) return 'now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m';
  if (diff.inHours < 24) return '${diff.inHours}h';
  if (diff.inDays < 7) return '${diff.inDays}d';
  if (diff.inDays < 365) return '${(diff.inDays / 7).floor()}w';
  return '${(diff.inDays / 365).floor()}y';
}
