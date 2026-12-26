import 'display_name.dart';

/// Why a file or folder cannot be called [name], whatever is there already, or
/// null when it can.
String? newNameProblem(String name, {required bool windowsDisk}) {
  if (name.isEmpty) return 'A name is needed.';
  if (name == '.' || name == '..') {
    return '"${displayName(name)}" cannot be used as a name.';
  }
  if (name.contains('/')) return 'A name cannot contain "/".';
  if (windowsDisk) {
    final bad = _windowsSigns.firstMatch(name)?.group(0);
    if (bad != null) {
      return bad.codeUnitAt(0) < 32
          ? 'A name cannot contain that sign here.'
          : 'A name cannot contain "$bad" here.';
    }
    if (name.endsWith('.') || name.endsWith(' ')) {
      return 'A name cannot end with a dot or a space here.';
    }
    if (_windowsNames.hasMatch(name)) {
      return 'Windows keeps "${displayName(name)}" for itself.';
    }
  }
  return null;
}

final _windowsSigns = RegExp(r'[\\:*?"<>|\x00-\x1f]');
final _windowsNames = RegExp(
  r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\..*)?$',
  caseSensitive: false,
);
