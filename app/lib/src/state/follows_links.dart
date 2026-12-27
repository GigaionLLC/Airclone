import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/web_rclone_client.dart';
import 'engine_controller.dart';
import 'engine_flags.dart';
import 'host_platform.dart';
import 'quick/quick_client.dart' show engineBehind;

/// The process environment, injectable in tests.
final hostEnvironmentProvider = Provider<Map<String, String>>(
  (_) => HostPlatform.environment,
);

/// Whether the flags or the environment tell the engine to go into links, or
/// null when this place cannot know: the Web UI in a browser, or an engine
/// Airclone did not start. Callers that must be safe when it is unknown keep
/// looking for links in that case.
bool? followsLinks(Ref ref) {
  if (HostPlatform.isWeb) return null;
  final client = ref.read(engineControllerProvider).client;
  if (client != null) {
    final engine = engineBehind(client);
    if (engine is WebRcloneClient || engine is RemoteRcloneClient) return null;
  }
  return parseEngineFlags(ref.read(engineFlagsProvider)).any(
        (f) => f == '-L' || f.replaceAll('_', '-').contains('copy-links'),
      ) ||
      ref
          .read(hostEnvironmentProvider)
          .keys
          .any((k) => k.toUpperCase().endsWith('COPY_LINKS'));
}
