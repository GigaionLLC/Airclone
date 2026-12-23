/// The bin in a browser: that of the computer which runs Airclone.
library;

import '../state/recycle_bin.dart';
import '../webui/webui_bin_client.dart';

RecycleBin systemBin() => WebBin();
