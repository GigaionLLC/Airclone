import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';

import 'host_platform.dart';

const _channel = MethodChannel('airclone/native');

/// macOS: waits until the plugins have set up the window of this engine.
/// Nothing elsewhere.
///
/// The plugin under drag and drop notes its view on the main queue, after it was
/// registered. Dart can be faster than that queue, and asking for the view before
/// it is noted ends the app with a segmentation fault. The answer to this
/// question goes through the same queue, so it comes after the note. To be
/// awaited before the first `runApp` of an engine.
Future<void> macPluginsReady({
  Duration limit = const Duration(seconds: 10),
  @visibleForTesting bool? mac,
}) async {
  if (!(mac ?? HostPlatform.isMacOS)) return;
  try {
    await _channel.invokeMethod<void>('pluginsReady').timeout(limit);
  } on MissingPluginException {
    // A test that has no Mac behind it.
  } on PlatformException {
    // It has answered, which is all that counts.
  } on TimeoutException {
    // A window that may crash is better than none.
  }
}
