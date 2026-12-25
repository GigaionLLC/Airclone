import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../native/show_in_explorer.dart';
import 'build_flavor.dart';
import 'package:url_launcher/url_launcher.dart';

/// An executable + its argv. Never a shell string — each element is passed
/// verbatim to the OS, so a filename containing spaces/`&`/`;`/quotes/unicode
/// cannot inject a command.
typedef OsCommand = ({String exe, List<String> args});

/// Seam for spawning a process, so the reveal logic is unit-testable without
/// actually launching anything.
typedef ProcessRunner =
    Future<ProcessResult> Function(String exe, List<String> args);

/// Builds the "reveal/select this file in the native file manager" command for
/// [os], targeting [absPath] (which MUST already be absolute). Pure and
/// unit-testable — it launches nothing. See `os_integration_test.dart`.
///
/// Per-OS, using documented OS commands (no community plugin, no native build).
/// Any other system than these gets the Linux one:
/// - Windows: none. `showInExplorer` asks the shell itself, because Explorer
///   misreads the command for many paths.
/// - macOS: `open -R <path>` (Reveal in Finder).
/// - Linux: the freedesktop `org.freedesktop.FileManager1.ShowItems` D-Bus
///   method (selects the file in Nautilus/Dolphin/Nemo/…), via `dbus-send`.
///   Falls back to opening the containing folder — see [revealFallbackCommand].
OsCommand revealCommand(TargetPlatform os, String absPath) {
  switch (os) {
    case TargetPlatform.macOS:
      return (exe: 'open', args: ['-R', absPath]);
    default:
      return (
        exe: 'dbus-send',
        args: [
          '--session',
          '--print-reply',
          '--dest=org.freedesktop.FileManager1',
          '/org/freedesktop/FileManager1',
          'org.freedesktop.FileManager1.ShowItems',
          // A comma would begin the next address, and Uri.file leaves it.
          'array:string:${'${Uri.file(absPath)}'.replaceAll(',', '%2C')}',
          'string:',
        ],
      );
  }
}

/// Linux fallback when the D-Bus FileManager1 service isn't available: open the
/// CONTAINING DIRECTORY (xdg-open on the file itself would *open* it, not reveal
/// it). Does not select the file.
OsCommand revealFallbackCommand(String absPath) =>
    (exe: 'xdg-open', args: [File(absPath).parent.path]);

/// Official, agent-verifiable OS interop for LOCAL files: reveal in the file
/// manager, open with the default app ([url_launcher]), and copy a path to the
/// clipboard ([Clipboard]). No community drag plugin, no native toolchain.
class OsIntegration {
  OsIntegration({
    ProcessRunner? runner,
    TargetPlatform? platform,
    Future<bool> Function(Uri url)? launch,
    Future<bool> Function(String path)? explorer,
  }) : _run = runner ?? ((e, a) => Process.run(e, a, runInShell: false)),
       _os = platform ?? defaultTargetPlatform,
       _launch = launch ?? launchUrl,
       _explorer = explorer ?? showInExplorer;

  final ProcessRunner _run;
  final TargetPlatform _os;
  final Future<bool> Function(Uri url) _launch;
  final Future<bool> Function(String path) _explorer;

  /// Reveals [path] in the OS file manager (selecting it where supported).
  /// Returns true on apparent success. On Linux, falls back to opening the
  /// containing folder if the FileManager1 D-Bus call fails.
  Future<bool> revealInFileManager(String path) async {
    // Belt-and-braces with revealEnabledProvider: the UI hides this, but the
    // service refuses too, so no future caller can reintroduce a spawn into a
    // sandboxed build by forgetting the gate.
    if (!subprocessAllowedHere) return false;
    final abs = File(path).absolute.path;
    if (_os == TargetPlatform.windows) {
      try {
        // The shell knows only backslashes, and rclone's local fs hands us
        // forward slashes (C:/Users/…).
        return await _explorer(abs.replaceAll('/', r'\'));
      } catch (_) {
        return false;
      }
    }
    final cmd = revealCommand(_os, abs);
    try {
      if ((await _run(cmd.exe, cmd.args)).exitCode == 0) return true;
    } catch (_) {
      // Below.
    }
    if (_os == TargetPlatform.linux) {
      final fb = revealFallbackCommand(abs);
      try {
        final r = await _run(fb.exe, fb.args);
        return r.exitCode == 0;
      } catch (_) {
        return false;
      }
    }
    return false;
  }

  /// Opens [path] with its default OS application. Returns false if the file is
  /// missing, the OS rejected the request, or there is no application for it.
  Future<bool> openWithDefaultApp(String path) async {
    final f = File(path);
    if (!f.existsSync()) return false;
    // The launcher says yes on Linux whether there is an application or not. A
    // desktop without this command gets the launcher.
    if (_os == TargetPlatform.linux && subprocessAllowedHere) {
      try {
        return (await _run('gio', ['open', f.absolute.path])).exitCode == 0;
      } catch (_) {
        // Below.
      }
    }
    try {
      return await _launch(Uri.file(f.absolute.path));
    } catch (_) {
      return false;
    }
  }

  /// Copies [text] (a file path) to the OS clipboard as plain text.
  Future<void> copyToClipboard(String text) =>
      Clipboard.setData(ClipboardData(text: text));
}

final osIntegrationProvider = Provider<OsIntegration>((_) => OsIntegration());
