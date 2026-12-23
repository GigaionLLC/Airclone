import '../../rclone/models/remote.dart';
import '../layout_kit/address.dart';
import '../layout_kit/service_name.dart';

/// What the Explorer layout calls Home, the page of a tab without a folder.
const String kExplorerHome = 'This PC';

/// What to call a folder beside [other], which may have the same name: then it
/// also says which remote it is on, or in the same one, where; and a remote, what
/// it is. Each is a remote and a path.
String explorerNameBeside((Remote?, String) folder, (Remote?, String) other) {
  String nameOf((Remote?, String) f) => f.$1 == null
      ? kExplorerHome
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
    if (!remote.isLocal) return '$name (${serviceName(remote.type)})';
    // The user's own folders, such as Music, are places of their own.
    if (!otherRemote.isLocal) return '$name ($kExplorerHome)';
    final where = above(remote.fs.replaceFirst(RegExp(r'/+$'), ''));
    return where.isEmpty ? name : '$name ($where)';
  }
  if (remote != otherRemote && remote.name != otherRemote.name) {
    return '$name (${remote.name})';
  }
  final here = above(path);
  final leaf = here.split('/').last;
  // The folder above may have the same name too.
  final said = leaf == above(otherPath).split('/').last ? here : leaf;
  return '$name (${said.isEmpty ? remote.name : said})';
}

/// The address is larger than the rest of the bars.
const double explorerAddressText = 14;

/// [addressOf], or Home when there is no [remote].
String explorerAddress(Remote? remote, String path) =>
    remote == null ? kExplorerHome : addressOf(remote, path);
