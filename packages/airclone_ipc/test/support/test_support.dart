import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:airclone_ipc/airclone_ipc.dart';
import 'package:airclone_ipc/src/win32.dart';
import 'package:ffi/ffi.dart';

Map<String, String> environmentForRoot(String root) {
  if (Platform.isWindows) {
    return <String, String>{'LOCALAPPDATA': root};
  }
  return <String, String>{'HOME': root};
}

BridgeEndpoint endpointForRoot(String root) {
  return BridgeEndpoint.forThisUser(environment: environmentForRoot(root));
}

Directory createTempRoot() {
  if (Platform.isWindows) {
    return Directory.systemTemp.createTempSync('airclone_ipc_');
  }
  final random = Random.secure();
  for (var attempt = 0; attempt < 20; attempt++) {
    final suffix = List.generate(
      8,
      (_) => random.nextInt(16).toRadixString(16),
    ).join();
    final dir = Directory('/tmp/airclone_ipc_$suffix');
    try {
      dir.createSync();
      testChmod(dir.path, 0x1C0);
      return dir;
    } on FileSystemException {
      continue;
    }
  }
  return Directory.systemTemp.createTempSync('airclone_ipc_');
}

void removeTempRoot(Directory root) {
  for (var attempt = 0; attempt < 3; attempt++) {
    try {
      if (root.existsSync()) root.deleteSync(recursive: true);
      return;
    } on FileSystemException {
      if (!Platform.isWindows) {
        // A wrong-permission folder or link is still removable by its owner;
        // make the test root traversable again in case a test changed it.
        try {
          testChmod(root.path, 0x1C0);
        } catch (_) {}
      }
    }
  }
}

DynamicLibrary _libc() {
  if (Platform.isWindows) {
    throw UnsupportedError('libc is not available on Windows');
  }
  if (Platform.isMacOS) {
    return DynamicLibrary.open('/usr/lib/libSystem.B.dylib');
  }
  return DynamicLibrary.open('libc.so.6');
}

final DynamicLibrary _posix = Platform.isWindows
    ? DynamicLibrary.process()
    : _libc();

int testChmod(String path, int mode) {
  final chmod = _posix
      .lookupFunction<
        Int32 Function(Pointer<Utf8>, Uint32),
        int Function(Pointer<Utf8>, int)
      >('chmod');
  final native = path.toNativeUtf8();
  try {
    return chmod(native, mode);
  } finally {
    malloc.free(native);
  }
}

int testEuid() {
  final geteuid = _posix.lookupFunction<Uint32 Function(), int Function()>(
    'geteuid',
  );
  return geteuid();
}

class TestStat {
  TestStat(this.mode, this.uid, this.ino);

  final int mode;
  final int uid;
  final int ino;

  int get permissions => mode & 0x1FF;
  bool get isDirectory => (mode & 0xF000) == 0x4000;
  bool get isSocket => (mode & 0xF000) == 0xC000;
  bool get isLink => (mode & 0xF000) == 0xA000;
}

TestStat? testLstat(String path) {
  final lstat = _posix
      .lookupFunction<
        Int32 Function(Pointer<Utf8>, Pointer<Uint8>),
        int Function(Pointer<Utf8>, Pointer<Uint8>)
      >('lstat');
  final errnoLocation = Platform.isMacOS
      ? _posix.lookupFunction<
          Pointer<Int32> Function(),
          Pointer<Int32> Function()
        >('__error')
      : _posix.lookupFunction<
          Pointer<Int32> Function(),
          Pointer<Int32> Function()
        >('__errno_location');
  final native = path.toNativeUtf8();
  final buffer = calloc<Uint8>(512);
  try {
    if (lstat(native, buffer) != 0) {
      if (errnoLocation().value == 2) return null;
      throw StateError('lstat($path) failed: errno ${errnoLocation().value}');
    }
    final data = ByteData.sublistView(buffer.asTypedList(512));
    final abi = Abi.current();
    if (Platform.isLinux && abi == Abi.linuxX64) {
      return TestStat(
        data.getUint32(24, Endian.host),
        data.getUint32(28, Endian.host),
        data.getUint64(8, Endian.host),
      );
    }
    if (Platform.isLinux && abi == Abi.linuxArm64) {
      return TestStat(
        data.getUint32(16, Endian.host),
        data.getUint32(24, Endian.host),
        data.getUint64(8, Endian.host),
      );
    }
    if (Platform.isMacOS) {
      return TestStat(
        data.getUint16(4, Endian.host),
        data.getUint32(16, Endian.host),
        data.getUint64(8, Endian.host),
      );
    }
    throw UnsupportedError('unsupported ABI $abi');
  } finally {
    calloc.free(buffer);
    malloc.free(native);
  }
}

String packageRoot() {
  var dir = Directory.current.absolute;
  for (var i = 0; i < 6; i++) {
    final pubspec = File('${dir.path}${Platform.pathSeparator}pubspec.yaml');
    if (pubspec.existsSync() &&
        pubspec.readAsStringSync().contains('name: airclone_ipc')) {
      return dir.path;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  throw StateError(
    'cannot find the airclone_ipc package root from ${Directory.current.path}',
  );
}

class HelperProcess {
  HelperProcess(this.process, this._stderr, this._stdoutSub);

  final Process process;
  final StringBuffer _stderr;
  final StreamSubscription<String> _stdoutSub;

  String get stderrText => _stderr.toString();

  Future<void> stop() async {
    try {
      process.kill();
    } catch (_) {}
    try {
      await process.exitCode.timeout(const Duration(seconds: 5));
    } catch (_) {}
    await _stdoutSub.cancel();
  }

  Future<int> get exitCode => process.exitCode;
}

Future<HelperProcess> startHelper(
  List<String> args, {
  Duration readyTimeout = const Duration(seconds: 60),
}) async {
  final root = packageRoot();
  final helper =
      '$root${Platform.pathSeparator}test${Platform.pathSeparator}support'
      '${Platform.pathSeparator}helper.dart';
  final process = await Process.start(Platform.resolvedExecutable, <String>[
    'run',
    helper,
    ...args,
  ], workingDirectory: root);
  final stderrBuffer = StringBuffer();
  process.stderr.transform(utf8.decoder).listen(stderrBuffer.write);
  final ready = Completer<void>();
  final stdoutSub = process.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen(
        (line) {
          if (line == 'READY' && !ready.isCompleted) {
            ready.complete();
          }
        },
        onDone: () {
          if (!ready.isCompleted) {
            ready.completeError(
              StateError(
                'helper ended before READY (exit ${process.hashCode}): '
                '${stderrBuffer.toString()}',
              ),
            );
          }
        },
        onError: (Object error) {
          if (!ready.isCompleted) ready.completeError(error);
        },
      );
  unawaited(
    process.exitCode.then((code) {
      if (!ready.isCompleted) {
        ready.completeError(
          StateError(
            'helper exited with $code before READY: ${stderrBuffer.toString()}',
          ),
        );
      }
    }),
  );
  try {
    await ready.future.timeout(readyTimeout);
  } catch (_) {
    process.kill();
    await stdoutSub.cancel();
    rethrow;
  }
  return HelperProcess(process, stderrBuffer, stdoutSub);
}

Future<List<Map<String, Object?>>> rawPosixExchange(
  String socketPath,
  List<List<int>> chunks, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final socket = await RawSocket.connect(
    InternetAddress(socketPath, type: InternetAddressType.unix),
    0,
    timeout: const Duration(seconds: 3),
  );
  final bytes = <int>[];
  final done = Completer<void>();
  late final StreamSubscription<RawSocketEvent> subscription;
  subscription = socket.listen(
    (event) {
      if (event == RawSocketEvent.read) {
        while (socket.available() > 0) {
          final data = socket.read();
          if (data == null) break;
          bytes.addAll(data);
        }
      } else if (event == RawSocketEvent.readClosed ||
          event == RawSocketEvent.closed) {
        if (!done.isCompleted) done.complete();
      }
    },
    onError: (Object _) {
      if (!done.isCompleted) done.complete();
    },
    onDone: () {
      if (!done.isCompleted) done.complete();
    },
  );
  try {
    for (final chunk in chunks) {
      var offset = 0;
      var writeDeadline = DateTime.now().add(timeout);
      while (offset < chunk.length) {
        int written;
        try {
          written = socket.write(chunk, offset);
        } catch (_) {
          break;
        }
        if (written <= 0) {
          if (DateTime.now().isAfter(writeDeadline)) break;
          await Future<void>.delayed(const Duration(milliseconds: 5));
          continue;
        }
        offset += written;
      }
    }
    await done.future.timeout(timeout);
  } on TimeoutException {
    // Caller decides what a timeout means; return what arrived.
  } finally {
    await subscription.cancel();
    try {
      await socket.close();
    } catch (_) {}
  }
  final text = utf8.decode(bytes, allowMalformed: true);
  final frames = <Map<String, Object?>>[];
  for (final line in const LineSplitter().convert(text)) {
    if (line.isEmpty) continue;
    try {
      final decoded = jsonDecode(line);
      if (decoded is Map) {
        frames.add(Map<String, Object?>.from(decoded));
      }
    } catch (_) {}
  }
  return frames;
}

int? openRawWindowsPipeClient(String pipeFilePath) {
  final pipeName = File(pipeFilePath).readAsStringSync().trim();
  final w = Win32.instance;
  final namePtr = pipeName.toNativeUtf16();
  try {
    final handle = w.createFileW(
      namePtr,
      0xC0000000, // GENERIC_READ | GENERIC_WRITE
      0,
      nullptr,
      3, // OPEN_EXISTING
      0,
      0,
    );
    if (handle == -1 || handle == 0) return null;
    return handle;
  } finally {
    malloc.free(namePtr);
  }
}

void closeRawWindowsPipeClient(int handle) {
  Win32.instance.closeHandle(handle);
}
