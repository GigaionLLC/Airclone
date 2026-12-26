import 'dart:io';

import 'package:airclone_ipc/airclone_ipc.dart';

/// Prints where this user's local bridge endpoint lives.
///
/// The app calls `listen()` there and a thin client calls `connect()`.
Future<void> main() async {
  final endpoint = BridgeEndpoint.forThisUser();
  stdout.writeln('folder: ${endpoint.folderPath}');
  stdout.writeln('address: ${endpoint.addressPath}');
  final listener = await endpoint.listen();
  try {
    stdout.writeln('listening');
  } finally {
    await listener.close();
  }
}
