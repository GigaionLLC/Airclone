import 'dart:io';

import 'bridge_contract.dart';
import 'unix_bridge_endpoint.dart';

/// The production endpoint. Swap this when `packages/airclone_ipc` lands.
BridgeEndpoint defaultBridgeEndpoint({
  Map<String, String>? environment,
  String? operatingSystem,
}) {
  return UnixBridgeEndpoint(
    environment ?? Platform.environment,
    operatingSystem ?? Platform.operatingSystem,
  );
}
