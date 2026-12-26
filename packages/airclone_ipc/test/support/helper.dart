import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:airclone_ipc/airclone_ipc.dart';
import 'package:airclone_ipc/src/win32.dart';
import 'package:ffi/ffi.dart';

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
  if (mode == 'raw-windows') {
    if (!Platform.isWindows) {
      stderr.writeln('raw-windows is Windows only');
      exit(2);
    }
    final input = await stdin.transform(utf8.decoder).join();
    final payload = base64Decode(input.trim());
    final pipeName = File(endpoint.addressPath).readAsStringSync().trim();
    final w = Win32.instance;
    final namePtr = pipeName.toNativeUtf16();
    stderr.writeln('DBG opening');
    final handle = w.createFileW(
      namePtr,
      0xC0000000,
      // GENERIC_READ | GENERIC_WRITE
      0,
      nullptr,
      3, // OPEN_EXISTING
      0,
      0,
    );
    malloc.free(namePtr);
    if (handle == -1) {
      stderr.writeln('cannot open pipe: error ${w.lastError()}');
      exit(3);
    }
    stderr.writeln('DBG opened $handle');
    final out = <int>[];
    try {
      final writeBuf = calloc<Uint8>(payload.isEmpty ? 1 : payload.length);
      final written = calloc<Uint32>();
      try {
        if (payload.isNotEmpty) {
          writeBuf.asTypedList(payload.length).setAll(0, payload);
        }
        final ok = w.writeFile(
          handle,
          writeBuf,
          payload.length,
          written,
          nullptr,
        );
        stderr.writeln(
          'DBG wrote ok=$ok n=${written.value} err=${w.lastError()}',
        );
      } finally {
        calloc.free(writeBuf);
        calloc.free(written);
      }
      final readBuf = calloc<Uint8>(4096);
      final count = calloc<Uint32>();
      try {
        while (true) {
          final ok = w.readFile(handle, readBuf, 4096, count, nullptr);
          stderr.writeln(
            'DBG read ok=$ok n=${count.value} err=${w.lastError()}',
          );
          if (ok == 0 || count.value == 0) break;
          out.addAll(readBuf.asTypedList(count.value));
        }
      } finally {
        calloc.free(readBuf);
        calloc.free(count);
      }
    } finally {
      w.closeHandle(handle);
    }
    stdout.writeln('DATA ${base64Encode(out)}');
    await stdout.flush();
    exit(0);
  }
  stderr.writeln('unknown mode $mode');
  exit(2);
}
