/// Versions of rclone: their order, and how they are written for people.
library;

/// The release number of [version] without a leading `v`, for a sentence:
/// `1.74.4`.
String shortRcloneVersion(String version) {
  final parsed = RcloneVersion.parse(version);
  return parsed?.release ??
      (version.startsWith('v') ? version.substring(1) : version);
}

/// `v1.76.1`, or a beta such as `v1.77.0-beta.10947.8c7410122`: number 10947 of
/// the way to 1.77.0, made from commit 8c7410122.
class RcloneVersion {
  const RcloneVersion._(
    this.major,
    this.minor,
    this.patch, {
    this.beta,
    this.commit,
  });

  /// Finds the version in what rclone reports, with or without `rclone ` or `v`
  /// before it. Null when there is none.
  static RcloneVersion? parse(String text) {
    final m = RegExp(
      r'(\d{1,9})\.(\d{1,9})\.(\d{1,9})(-beta(?:\.(\d{1,9})(?:\.([0-9a-f]+))?)?)?',
    ).firstMatch(text);
    if (m == null) return null;
    return RcloneVersion._(
      int.parse(m[1]!),
      int.parse(m[2]!),
      int.parse(m[3]!),
      // A beta that does not say which one is older than all that do.
      beta: m[4] == null ? null : int.parse(m[5] ?? '0'),
      commit: m[6],
    );
  }

  final int major;
  final int minor;
  final int patch;

  /// The number of the beta; null for a stable version.
  final int? beta;
  final String? commit;

  bool get isBeta => beta != null;

  /// `1.77.0`, also for a beta.
  String get release => '$major.$minor.$patch';

  /// `1.77.0 beta 10947`, or `1.76.1`.
  String get label => isBeta ? '$release beta $beta' : release;

  /// A beta comes before the release it leads to. Any other suffix does not
  /// count: `1.60.1-DEV` is what Linux distributions call their own build of
  /// 1.60.1.
  int compareTo(RcloneVersion other) {
    for (final (a, b) in [
      (major, other.major),
      (minor, other.minor),
      (patch, other.patch),
    ]) {
      if (a != b) return a.compareTo(b);
    }
    if (beta == other.beta) return 0;
    if (beta == null) return 1;
    if (other.beta == null) return -1;
    return beta!.compareTo(other.beta!);
  }
}

/// The name of a beta as it is used in addresses and folder names, from what
/// the user typed or rclone's server said. Null for everything else, so that
/// nothing but digits, dots and one commit gets into either.
String? betaVersionName(String text) {
  final m = RegExp(
    r'^(?:rclone )?v?(\d{1,3}\.\d{1,3}\.\d{1,3}-beta\.\d{1,7}\.[0-9a-f]{7,40})$',
  ).firstMatch(text.trim());
  return m == null ? null : 'v${m[1]}';
}

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// The engine in one line. A beta is named with its number and, when it is
/// known, its date: `rclone 1.77.0 beta 10947, built December 21, 2026`. A
/// stable one is shown as it reports itself.
String engineLabel(String? version, {DateTime? built}) {
  final parsed = version == null ? null : RcloneVersion.parse(version);
  if (parsed == null || !parsed.isBeta) return 'rclone ${version ?? ''}'.trim();
  final on = built == null
      ? ''
      : ', built ${_months[built.month - 1]} ${built.day}, ${built.year}';
  return 'rclone ${parsed.label}$on';
}

/// [engineLabel] after the exact version, for a report and the command line.
/// Null, or what a stable engine reports, stays as it is.
String? engineLabelInFull(String? version, {DateTime? built}) {
  if (version == null || RcloneVersion.parse(version)?.isBeta != true) {
    return version;
  }
  return '$version (${engineLabel(version, built: built)})';
}

/// The read-only line in Settings → About on every platform: the running
/// engine's version. Only when [builtIn] is true (the engine really came with
/// Airclone) does it add `, built in`; another rclone, a downloaded one, a
/// beta, or the Web UI's host engine shows just the version.
String engineAboutLabel(
  String? version, {
  DateTime? built,
  bool builtIn = false,
}) {
  final parsed = version == null ? null : RcloneVersion.parse(version);
  if (parsed == null) return 'rclone (not running)';
  final label = engineLabel(version, built: built);
  if (!builtIn) return label;
  return parsed.isBeta ? '$label · built in' : '$label, built in';
}
