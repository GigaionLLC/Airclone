import 'dart:async';
import 'dart:io';

import 'package:airclone_ipc/airclone_ipc.dart';

Map<String, String> _envFor(String root) {
  if (Platform.isWindows) {
    return <String, String>{'LOCALAPPDATA': root};
  }
  return <String, String>{'HOME': root};
}

Future<void> main(List<String> args) async {
  final mode = args[0];
  final root = args[1];
  final endpoint = BridgeEndpoint.forThisUser(environment: _envFor(root));
  if (mode == 'server') {
    final listener = await endpoint.listen();
    stdout.writeln('READY');
    await stdout.flush();
    listener.connections.listen((connection) {
      connection.frames.listen((frame) async {
        try {
          if (frame['op'] == 'hello') {
            await connection.send(
              const BridgeWelcomeFrame(
                app: 'test-helper',
                assistant: true,
                cli: true,
              ).toJson(),
            );
          } else if (frame['op'] == 'ping') {
            await connection.send(const BridgePongFrame().toJson());
          }
        } catch (_) {}
      }, onError: (Object _) {});
    });
    await Completer<void>().future;
    return;
  }
  if (mode == 'client-crash') {
    final connection = await endpoint.connect();
    if (connection == null) {
      stderr.writeln('no listener');
      exit(2);
    }
    await connection.send(
      const BridgeHelloFrame(
        name: 'crash-client',
        version: '1.0',
        mode: 'mcp',
        only: null,
      ).toJson(),
    );
    stdout.writeln('READY');
    await stdout.flush();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    // Deliberately exit without closing the connection: the OS closes it.
    exit(0);
  }
  stderr.writeln('unknown mode $mode');
  exit(2);
}
