import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

/// Low-level `dart:ffi` binding to rclone's C library (`librclone`) plus the
/// worker-isolate plumbing that keeps its (blocking) calls off the UI isolate.
///
/// The C ABI (confirmed against rclone v1.74.4 `librclone/librclone.go`):
/// ```c
/// void  RcloneInitialize(void);
/// void  RcloneFinalize(void);
/// struct RcloneRPCResult { char* Output; int Status; };
/// struct RcloneRPCResult RcloneRPC(char* method, char* input);   // JSON in/out
/// void  RcloneFreeString(char* str);
/// ```
/// `RcloneRPC` speaks the SAME RC protocol as the HTTP daemon — a method string
/// and a JSON body in, a JSON body + HTTP-style status out — so above
/// [FfiRcloneClient] nothing about the app changes. See dev/archive-plans/dual-engine-plan.md.
///
/// Everything FFI (the [DynamicLibrary], the [Pointer]s, the lookups) lives
/// ENTIRELY inside the worker isolate: those handles are not sendable, and
/// `RcloneRPC` blocks on network I/O, which would freeze the UI if run inline.
/// The one long-lived worker opens the lib + resolves symbols ONCE and calls
/// `RcloneInitialize` exactly once; transfers already run as async RC jobs
/// (`_async: true`, polled via `core/stats`), so serializing the short
/// control-plane RPCs through a single worker costs nothing observable.

/// `struct RcloneRPCResult { char* Output; int Status; }`, returned by value.
/// Field names mirror the C struct exactly (hence the lint waiver).
// ignore_for_file: non_constant_identifier_names
final class _RcloneRPCResult extends Struct {
  external Pointer<Utf8> Output;

  @Int32()
  external int Status;
}

typedef _VoidNative = Void Function();
typedef _VoidDart = void Function();
typedef _RpcNative = _RcloneRPCResult Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _RpcDart = _RcloneRPCResult Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _FreeNative = Void Function(Pointer<Utf8>);
typedef _FreeDart = void Function(Pointer<Utf8>);

/// The platform filename of the librclone shared library. Pure (takes the OS
/// name) so it is unit-testable without a real platform.
String librcloneFileName(String operatingSystem) {
  switch (operatingSystem) {
    case 'macos':
      return 'librclone.dylib';
    case 'windows':
      return 'librclone.dll';
    default: // linux (and any other unix)
      return 'librclone.so';
  }
}

/// Best-effort absolute path to the bundled librclone.
///
/// - **Windows/Linux:** beside the executable (Windows would also find a bare
///   name via the default DLL search path, but Linux does NOT search the app dir,
///   so resolve absolutely for both). CMake installs it into that dir.
/// - **macOS:** under `Contents/Frameworks/` (sibling of `Contents/MacOS/`, where
///   the exe lives). That is where signed dylibs belong — the release codesign
///   pass already walks Frameworks, so the bundled lib is signed with the app and
///   passes notarization; a loose dylib in `MacOS/` would be unsigned and rejected.
/// - **iOS:** a framework of its own under `Frameworks/`, opened and never
///   linked: the app holds one framework for each rclone version.
String librclonePathFor(String operatingSystem, String executable) {
  final exe = File(executable);
  if (operatingSystem == 'ios') {
    return '${exe.parent.path}/Frameworks/RcloneEngine.framework/RcloneEngine';
  }
  final name = librcloneFileName(operatingSystem);
  if (operatingSystem == 'macos') {
    final contents = exe.parent.parent.path; // Airclone.app/Contents
    return '$contents/Frameworks/$name';
  }
  return '${exe.parent.path}${Platform.pathSeparator}$name';
}

/// [librclonePathFor] this process.
String defaultLibrclonePath() =>
    librclonePathFor(Platform.operatingSystem, Platform.resolvedExecutable);

/// Whether the in-process engine can be loaded in this build.
bool librcloneLibraryAvailable() => File(defaultLibrclonePath()).existsSync();

/// The config file path to hand to librclone, matching what the separate
/// `rclone` program would open.
///
/// An explicit [configPath] (store builds, Android, or Settings' config
/// override) always wins. When it is null, the process environment decides:
/// rclone's command-line flags read `RCLONE_CONFIG`, but `librclone` starts at
/// its own `Initialize()` without that flag layer and so ignores it. Passing
/// the value to `config/setpath` closes that gap on desktop. A present but
/// empty `RCLONE_CONFIG` means the same memory-only config the program uses,
/// so preserve it as `''` rather than treating it as unset.
String? librcloneConfigPath({
  String? configPath,
  Map<String, String>? environment,
}) {
  if (configPath != null) return configPath;
  final env = environment ?? Platform.environment;
  if (!env.containsKey('RCLONE_CONFIG')) return null;
  return env['RCLONE_CONFIG'] ?? '';
}

/// Thrown for a catastrophic FFI/worker failure (symbol missing, isolate died) —
/// distinct from an rclone-reported non-2xx status, which surfaces via the normal
/// result path so [FfiRcloneClient] can map it to an `RcloneException`.
class LibrcloneFfiException implements Exception {
  LibrcloneFfiException(this.message);
  final String message;
  @override
  String toString() => 'LibrcloneFfiException: $message';
}

/// Owns the librclone worker isolate and exposes an async, main-isolate-safe RPC.
///
/// Lifecycle: [start] (spawn + Initialize + optional `config/setpath`), any number
/// of [rpc] calls, then [stop] (Finalize + tear down). One instance == one engine.
class LibrcloneEngine {
  Isolate? _isolate;
  SendPort? _commands;
  ReceivePort? _fromWorker;
  bool _started = false;

  /// Whether rclone was given a config password. The library stays loaded and
  /// keeps the key after [stop], so this is about the process, not one engine.
  static bool _keyHeld = false;

  int _nextId = 0;

  final _pending = <int, Completer<(int, String)>>{};
  Completer<String?>? _initReply; // error string, or null on success
  Completer<void>? _stopReply;

  bool get isStarted => _started;

  /// Spawn the worker, open [libPath], `RcloneInitialize`, hand over the config
  /// password (if any), and — when [configPath] is set — point rclone at it via
  /// the `config/setpath` RC method. Throws [LibrcloneFfiException] if the worker
  /// cannot initialize (missing lib/symbols, bad config path).
  Future<void> start({
    required String libPath,
    String? configPath,
    String? configPass,
  }) async {
    if (_started) return;
    final fromWorker = ReceivePort();
    _fromWorker = fromWorker;
    final ready = Completer<SendPort>();
    _initReply = Completer<String?>();

    fromWorker.listen((msg) {
      if (msg is SendPort) {
        if (!ready.isCompleted) ready.complete(msg);
        return;
      }
      final list = msg as List;
      switch (list[0] as String) {
        case 'inited':
          if (!(_initReply?.isCompleted ?? true)) {
            _initReply!.complete(list[1] as String?);
          }
        case 'result':
          _pending.remove(list[1] as int)?.complete((
            list[2] as int,
            list[3] as String,
          ));
        case 'rpcerr':
          _pending
              .remove(list[1] as int)
              ?.completeError(LibrcloneFfiException(list[2] as String));
        case 'stopped':
          if (!(_stopReply?.isCompleted ?? true)) _stopReply!.complete();
      }
    });

    _isolate = await Isolate.spawn(
      _workerEntry,
      fromWorker.sendPort,
      onError: fromWorker.sendPort,
      errorsAreFatal: true,
    );
    _commands = await ready.future;
    final unlocks = configPass != null && configPass.isNotEmpty;
    final resolvedConfigPath = librcloneConfigPath(configPath: configPath);
    _commands!.send([
      'init',
      libPath,
      resolvedConfigPath,
      configPass,
      _keyHeld && !unlocks,
    ]);
    // Also when it fails: how far it came is not known.
    if (unlocks) _keyHeld = true;
    final err = await _initReply!.future;
    if (err != null) {
      await stop();
      throw LibrcloneFfiException(err);
    }
    if (!unlocks) _keyHeld = false;
    _started = true;
  }

  /// One RPC. Returns `(httpStatus, jsonOutput)`; the caller maps non-2xx to an
  /// error. Throws [LibrcloneFfiException] on an FFI/worker-level failure.
  Future<(int, String)> rpc(String method, String input) {
    final cmds = _commands;
    if (!_started || cmds == null) {
      return Future.error(LibrcloneFfiException('engine not started'));
    }
    final id = _nextId++;
    final completer = Completer<(int, String)>();
    _pending[id] = completer;
    cmds.send(['rpc', id, method, input]);
    return completer.future;
  }

  /// `RcloneFinalize` + tear down the worker. Idempotent. Pending RPCs error out.
  Future<void> stop() async {
    final cmds = _commands;
    if (cmds != null) {
      _stopReply = Completer<void>();
      cmds.send(const ['stop']);
      try {
        await _stopReply!.future.timeout(const Duration(seconds: 5));
      } catch (_) {
        /* fall through to hard kill */
      }
    }
    _isolate?.kill(priority: Isolate.immediate);
    _fromWorker?.close();
    _isolate = null;
    _commands = null;
    _fromWorker = null;
    _started = false;
    for (final c in _pending.values) {
      if (!c.isCompleted) {
        c.completeError(LibrcloneFfiException('engine stopped'));
      }
    }
    _pending.clear();
  }
}

// ---------------------------------------------------------------------------
// Worker isolate — the ONLY place that touches FFI. Runs in its own isolate so
// the blocking RcloneRPC never stalls the UI, and so the native handles (which
// are not sendable) stay isolate-local.
// ---------------------------------------------------------------------------

void _workerEntry(SendPort toMain) {
  final commands = ReceivePort();
  toMain.send(commands.sendPort);
  _Bindings? bindings;

  commands.listen((msg) {
    final list = msg as List;
    switch (list[0] as String) {
      case 'init':
        try {
          bindings = _Bindings.load(
            list[1] as String, // libPath
            list[2] as String?, // configPath
            list[3] as String?, // configPass
            forgetKey: list[4] as bool,
          );
          toMain.send(const ['inited', null]);
        } catch (e) {
          toMain.send(['inited', '$e']);
        }
      case 'rpc':
        final id = list[1] as int;
        final b = bindings;
        if (b == null) {
          toMain.send(['rpcerr', id, 'engine not initialized']);
          return;
        }
        try {
          final (status, output) = b.rpc(list[2] as String, list[3] as String);
          toMain.send(['result', id, status, output]);
        } catch (e) {
          toMain.send(['rpcerr', id, '$e']);
        }
      case 'stop':
        try {
          bindings?.finalize();
        } catch (_) {
          /* best effort */
        }
        bindings = null;
        toMain.send(const ['stopped']);
        commands.close();
    }
  });
}

/// Resolved librclone function pointers + the marshalling around them. Lives only
/// inside the worker isolate.
class _Bindings {
  _Bindings._(this._init, this._finalize, this._rpc, this._free);

  final _VoidDart _init;
  final _VoidDart _finalize;
  final _RpcDart _rpc;
  final _FreeDart _free;

  static _Bindings load(
    String libPath,
    String? configPath,
    String? configPass, {
    required bool forgetKey,
  }) {
    final lib = DynamicLibrary.open(libPath);
    final init = lib.lookupFunction<_VoidNative, _VoidDart>('RcloneInitialize');
    final finalize = lib.lookupFunction<_VoidNative, _VoidDart>(
      'RcloneFinalize',
    );
    final rpc = lib.lookupFunction<_RpcNative, _RpcDart>('RcloneRPC');
    final free = lib.lookupFunction<_FreeNative, _FreeDart>('RcloneFreeString');
    final b = _Bindings._(init, finalize, rpc, free);

    b._init();

    // A config is read at the first question about it, not here. Without this,
    // one that cannot be opened asks for its password on a terminal that is not
    // there, and that call never returns.
    b._must('options/set', {
      'main': {'AskPassword': false},
    });
    if (forgetKey) b._forgetKey();

    // Point rclone at a specific config file via the first-class RC method
    // (cleaner than an env var; runs after Initialize, before any config read).
    if (configPath != null) {
      b._must('config/setpath', {'path': configPath});
    }
    // By RC and not by RCLONE_CONFIG_PASS: that one is looked up when the config
    // is read, so it would have to stay in the environment for all to see.
    if (configPass != null && configPass.isNotEmpty) {
      b._unlock(configPass);
    }
    return b;
  }

  /// An RPC the engine cannot do without. Its error leaves out what was sent,
  /// which rclone repeats in its answer: that can be the password.
  Map<String, dynamic> _must(String method, Map<String, dynamic> params) {
    final (status, output) = rpc(method, jsonEncode(params));
    Object? body;
    try {
      body = jsonDecode(output);
    } on FormatException {
      // Not an answer of rclone; the status says it.
    }
    final answer = body is Map<String, dynamic> ? body : <String, dynamic>{};
    if (status ~/ 100 != 2) {
      throw LibrcloneFfiException(
        '$method failed [$status]: ${answer['error'] ?? 'no reason given'}',
      );
    }
    return answer;
  }

  /// Hands over the config password. At its most detailed, rclone's log shows
  /// what every call was sent, so it goes one step down for this one.
  void _unlock(String password) {
    final options = _must('options/get', const {})['main'];
    final tells = options is Map && '${options['LogLevel']}' == 'DEBUG';
    void log(String level) => _must('options/set', {
      'main': {'LogLevel': level},
    });
    if (tells) log('INFO');
    try {
      _must('config/unlock', {'configPassword': password});
    } finally {
      if (tells) log('DEBUG');
    }
  }

  /// Makes rclone drop the key of the config it had open before. It has no call
  /// for that, and with the key it would encrypt the next config it saves, also
  /// one without a password. It does drop a key that does not fit, so it gets a
  /// file that no key fits.
  void _forgetKey() {
    final path = _must('config/paths', const {})['config'] as String;
    final dir = Directory.systemTemp.createTempSync('airclone');
    try {
      final file = File('${dir.path}${Platform.pathSeparator}none.conf')
        ..writeAsStringSync(
          'RCLONE_ENCRYPT_V0:\n${base64Encode(List.filled(64, 0))}\n',
        );
      _must('config/setpath', {'path': file.path});
      rpc('config/listremotes', '{}'); // Fails, as it should.
    } finally {
      _must('config/setpath', {'path': path});
      dir.deleteSync(recursive: true);
    }
  }

  (int, String) rpc(String method, String input) {
    final m = method.toNativeUtf8();
    final i = input.toNativeUtf8();
    try {
      final r = _rpc(m, i);
      final status = r.Status;
      final out = r.Output == nullptr ? '' : r.Output.toDartString();
      if (r.Output != nullptr) _free(r.Output);
      return (status, out);
    } finally {
      malloc.free(m);
      malloc.free(i);
    }
  }

  void finalize() => _finalize();
}
