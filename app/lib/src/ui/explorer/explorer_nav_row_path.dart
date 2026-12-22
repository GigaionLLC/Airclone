import '../../rclone/models/remote.dart';
import '../layout_kit/address.dart';

/// What the Explorer layout calls Home, the page of a tab without a folder.
const String kExplorerHome = 'This PC';

/// The address is larger than the rest of the bars.
const double explorerAddressText = 14;

/// [addressOf], or Home when there is no [remote].
String explorerAddress(Remote? remote, String path) =>
    remote == null ? kExplorerHome : addressOf(remote, path);
