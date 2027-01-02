import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'browser_download.dart';
import 'host_platform.dart';

/// Whether this is the Web UI. A provider, so that a test can say yes.
final inBrowserProvider = Provider<bool>((_) => HostPlatform.isWeb);

/// Saves [bytes] as a download named `name`, on the computer the browser runs
/// on: the Web UI's way to give a file to the person using it.
final browserDownloadProvider =
    Provider<Future<void> Function(Uint8List bytes, String name, String mime)>(
      (_) => browserDownload,
    );
