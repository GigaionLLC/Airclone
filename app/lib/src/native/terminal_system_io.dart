/// The computer that a terminal is opened on. See `state/open_terminal.dart`,
/// which decides what is started.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../state/build_flavor.dart';
import '../state/open_terminal.dart';
import 'native_probes.dart' show windowsFileAttributes;
import 'recycle_bin_paths.dart';

TerminalSystem systemTerminal() => const HostTerminalSystem();

class HostTerminalSystem implements TerminalSystem {
  const HostTerminalSystem();

  /// A folder of the network can take for ever to answer.
  static const _patience = Duration(seconds: 3);

  /// Each level of a mounted folder can be a question to its cloud.
  static const _mountPatience = Duration(seconds: 15);

  static Never _noAnswer() => throw const TerminalFailed(
    'The folder does not answer. Is its disk or network connected?',
  );

  @override
  TargetPlatform get os => Platform.isWindows
      ? TargetPlatform.windows
      : Platform.isMacOS
      ? TargetPlatform.macOS
      : TargetPlatform.linux;

  @override
  bool get inFlatpak => kRunningInFlatpak;

  @override
  Map<String, String> get environment => Platform.environment;

  @override
  Future<String> exactFolder(String fs, String path) => Isolate.run(
    () => _exactFolder(fs, path),
  ).timeout(_patience, onTimeout: _noAnswer);

  @override
  Future<bool> isFolder(String path, {bool mounted = false}) =>
      FileSystemEntity.isDirectory(
        path,
      ).timeout(mounted ? _mountPatience : _patience, onTimeout: _noAnswer);

  @override
  Future<bool> isProgram(String path) async {
    try {
      final stat = await FileStat.stat(path);
      return stat.type == FileSystemEntityType.file &&
          (Platform.isWindows || stat.mode & 0x49 != 0);
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> isStoreAlias(String path) async {
    // No reading of the file: there is nothing in it, and opening it fails.
    final attributes = windowsFileAttributes(path);
    const directory = 0x10, reparsePoint = 0x400;
    return attributes != null &&
        attributes >= 0 &&
        attributes != 0xFFFFFFFF &&
        attributes & directory == 0 &&
        attributes & reparsePoint != 0;
  }

  @override
  Future<String?> linkTarget(String path) async {
    try {
      return await File(path).resolveSymbolicLinks();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> readText(String path) async {
    try {
      // Text or a program: only looked through, so any byte is fine.
      return latin1.decode(await File(path).readAsBytes());
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> ask(String exe, List<String> args) async {
    try {
      final result = await Process.run(exe, args).timeout(_patience);
      return result.exitCode == 0 ? '${result.stdout}' : null;
    } catch (_) {
      return null;
    }
  }

  @override
  String? get systemFolder => Platform.isWindows ? _systemFolder() : null;

  @override
  Future<String?> macDefaultTerminal() async {
    try {
      return await const MethodChannel(
        'airclone/native',
      ).invokeMethod<String>('defaultTerminal').timeout(_patience);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> start(TerminalLaunch launch) async {
    checkFixedArguments(launch);
    // The menus hide it there. This is for a caller that forgets to ask.
    if (!subprocessAllowedHere) {
      throw const TerminalFailed('This version may not start other apps.');
    }
    if (Platform.isWindows) {
      final TerminalLaunch(:exe, :args, :folder, :environment) = launch;
      return Isolate.run(() => _createProcess(exe, args, folder, environment));
    }
    if (launch.waits) {
      final result = await Process.run(
        launch.exe,
        launch.args,
        workingDirectory: launch.folder,
        environment: launch.environment,
        includeParentEnvironment: false,
      );
      if (result.exitCode == 0) return;
      throw ProcessException(
        launch.exe,
        launch.args,
        '${result.stderr}',
        result.exitCode,
      );
    }
    // Detached is a session of its own, that no end of ours reaches.
    await Process.start(
      launch.exe,
      launch.args,
      workingDirectory: launch.folder,
      environment: launch.environment,
      includeParentEnvironment: false,
      mode: ProcessStartMode.detached,
    );
  }
}

String _exactFolder(String fs, String path) => path.isEmpty
    ? binRoot(fs, windows: Platform.isWindows) ??
          (throw const TerminalFailed('This folder has no path.'))
    : exactPath(
        fs,
        path,
        windows: Platform.isWindows,
        namesIn: (folder) => [
          for (final e in Directory(folder).listSync(followLinks: false))
            // Not by the last part of a Uri or a normalized path: names can end
            // in a dot or a space.
            e.path.substring(e.path.lastIndexOf(Platform.pathSeparator) + 1),
        ],
      );

// ---- Windows ----
//
// `Process.start` cannot do this. It starts a program either without a console or
// with a hidden one, so PowerShell would run with no window.

String? _systemFolder() {
  final ask = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<
        Uint32 Function(Pointer<Utf16>, Uint32),
        int Function(Pointer<Utf16>, int)
      >('GetSystemDirectoryW');
  const size = 261;
  final buffer = calloc<Uint16>(size).cast<Utf16>();
  try {
    final length = ask(buffer, size);
    return length == 0 || length >= size
        ? null
        : buffer.toDartString(length: length);
  } finally {
    calloc.free(buffer);
  }
}

final class _StartupInfo extends Struct {
  @Uint32()
  external int cb;
  external Pointer<Utf16> reserved, desktop, title;
  @Uint32()
  external int x, y, xSize, ySize, xCountChars, yCountChars;
  @Uint32()
  external int fillAttribute, flags;
  @Uint16()
  external int showWindow, reserved2Size;
  external Pointer<Void> reserved2;
  @IntPtr()
  external int stdInput, stdOutput, stdError;
}

final class _ProcessInformation extends Struct {
  @IntPtr()
  external int process, thread;
  @Uint32()
  external int processId, threadId;
}

/// The command line for [exe] and [args], which the program takes apart again.
/// Refuses what would need more than quotes around the program.
@visibleForTesting
String windowsCommandLine(String exe, List<String> args) {
  final plain = RegExp(r'^[A-Za-z0-9.=-]+$');
  if (exe.contains('"') || !args.every(plain.hasMatch)) {
    throw ArgumentError('Only fixed arguments are passed to a terminal.');
  }
  return ['"$exe"', ...args].join(' ');
}

/// The environment as Windows takes it: sorted, each `name=value` closed by a
/// zero, and one more at the end.
@visibleForTesting
String windowsEnvironmentBlock(Map<String, String> environment) {
  final names = environment.keys.toList()
    ..sort((a, b) => a.toUpperCase().compareTo(b.toUpperCase()));
  return '${[for (final n in names)
    if (n.isNotEmpty && !'$n${environment[n]}'.contains('\x00')) '$n=${environment[n]}\x00'].join()}\x00';
}

void _createProcess(
  String exe,
  List<String> args,
  String folder,
  Map<String, String> environment,
) {
  final kernel = DynamicLibrary.open('kernel32.dll');
  final create = kernel
      .lookupFunction<
        Int32 Function(
          Pointer<Utf16>,
          Pointer<Utf16>,
          Pointer<Void>,
          Pointer<Void>,
          Int32,
          Uint32,
          Pointer<Utf16>,
          Pointer<Utf16>,
          Pointer<_StartupInfo>,
          Pointer<_ProcessInformation>,
        ),
        int Function(
          Pointer<Utf16>,
          Pointer<Utf16>,
          Pointer<Void>,
          Pointer<Void>,
          int,
          int,
          Pointer<Utf16>,
          Pointer<Utf16>,
          Pointer<_StartupInfo>,
          Pointer<_ProcessInformation>,
        )
      >('CreateProcessW');
  final lastError = kernel.lookupFunction<Uint32 Function(), int Function()>(
    'GetLastError',
  );
  final close = kernel
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
  const newConsole = 0x10, unicodeEnvironment = 0x400;
  using((arena) {
    final startup = arena<_StartupInfo>();
    startup.ref.cb = sizeOf<_StartupInfo>();
    final started = arena<_ProcessInformation>();
    final ok = create(
      // With the full path here Windows looks for it nowhere else.
      exe.toNativeUtf16(allocator: arena),
      windowsCommandLine(exe, args).toNativeUtf16(allocator: arena),
      nullptr,
      nullptr,
      // It gets none of our files and pipes.
      0,
      newConsole | unicodeEnvironment,
      windowsEnvironmentBlock(environment).toNativeUtf16(allocator: arena),
      folder.toNativeUtf16(allocator: arena),
      startup,
      started,
    );
    if (ok == 0) {
      throw ProcessException(exe, args, 'It was not started.', lastError());
    }
    // Only our hold on it: the terminal goes on. It is not given to
    // [WindowsChildJob], which would end it with Airclone.
    close(started.ref.thread);
    close(started.ref.process);
  }, calloc);
}
