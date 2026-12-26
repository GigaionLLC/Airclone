import '../../rclone/models/remote.dart';
import '../../state/display_name.dart';
import '../layout_kit/address.dart';
import '../layout_kit/service_name.dart';

/// What to call a folder beside [other], which may have the same name: then it
/// also says which remote it is on, or in the same one, where; and a remote, what
/// it is. Each is a remote and a path, and [home] is what the start page is
/// called.
String explorerNameBeside(
  (Remote?, String) folder,
  (Remote?, String) other, {
  required String home,
}) {
  String nameOf((Remote?, String) f) => f.$1 == null
      ? home
      : f.$2.isEmpty
      ? f.$1!.name
      : f.$2.split('/').last;
  final name = nameOf(folder);
  final (remote, path) = folder;
  final (otherRemote, otherPath) = other;
  if (remote == null ||
      otherRemote == null ||
      folder == other ||
      nameOf(other).toLowerCase() != name.toLowerCase()) {
    return name;
  }
  String above(String path) =>
      path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';
  if (path.isEmpty) {
    if (remote == otherRemote) return name;
    if (!remote.isLocal) {
      return '${displayName(name)} (${serviceName(remote.type)})';
    }
    // The user's own folders, such as Music, are places of their own.
    if (!otherRemote.isLocal) return '${displayName(name)} ($home)';
    final where = above(remote.fs.replaceFirst(RegExp(r'/+$'), ''));
    return where.isEmpty
        ? name
        : '${displayName(name)} (${displayName(where)})';
  }
  if (remote != otherRemote && remote.name != otherRemote.name) {
    return '${displayName(name)} (${displayName(remote.name)})';
  }
  final here = above(path);
  final leaf = here.split('/').last;
  // The folder above may have the same name too.
  final said = leaf == above(otherPath).split('/').last ? here : leaf;
  return '${displayName(name)} (${displayName(said.isEmpty ? remote.name : said)})';
}

/// The address is larger than the rest of the bars.
const double explorerAddressText = 14;

/// [addressOf], or [home] when there is no [remote].
String explorerAddress(Remote? remote, String path, {required String home}) =>
    remote == null ? home : addressOf(remote, path);
