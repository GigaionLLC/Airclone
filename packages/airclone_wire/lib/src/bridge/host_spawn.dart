import 'dart:io';

import '../wire_error.dart';
import '../exit_codes.dart';

/// The program and arguments that start Airclone for a console client.
class HostLaunchCommand {
  const HostLaunchCommand(this.executable, this.arguments);

  final String executable;
  final List<String> arguments;
}

/// Starts the Airclone app with `--assistant-host`.
///
/// Normally that is the sibling executable. Two packaged shapes need their
/// own entry point:
///   * AppImage: the mount belongs to this client run and only AppRun chooses
///     the bundled libraries, so start the AppImage file itself.
///   * Flatpak: each sandbox ends with its client, so the portal starts a new
///     sandbox of our own app (`flatpak-spawn`, never `--host`).
class HostLauncher {
  final String executablePath;
  final String? operatingSystem;
  final Map<String, String>? environment;
  final String flatpakInfoPath;

  HostLauncher({
    String? executablePath,
    this.operatingSystem,
    this.environment,
    this.flatpakInfoPath = '/.flatpak-info',
  }) : executablePath = executablePath ?? Platform.resolvedExecutable;

  String get _os => operatingSystem ?? Platform.operatingSystem;
  Map<String, String> get _environment => environment ?? Platform.environment;

  String get appFileName {
    final os = _os;
    if (os == 'windows') return 'airclone.exe';
    if (os == 'macos' || os == 'macos_x64' || os == 'macos_arm64') {
      return 'Airclone';
    }
    return 'airclone';
  }

  String get appPath {
    final file = File(executablePath);
    final directory = file.parent.path;
    return '$directory${Platform.pathSeparator}$appFileName';
  }

  bool get _inFlatpak {
    if (_os != 'linux') return false;
    final id = _environment['FLATPAK_ID'] ?? '';
    if (id.isEmpty) return false;
    return File(flatpakInfoPath).existsSync();
  }

  String? get _runningAppImage {
    if (_os != 'linux') return null;
    final env = _environment;
    final appDir = (env['APPDIR'] ?? '').replaceFirst(RegExp(r'/+$'), '');
    final inside =
        appDir.startsWith('/') &&
        !appDir.split('/').contains('..') &&
        executablePath.startsWith('$appDir/');
    if (!inside) return null;
    final image = env['APPIMAGE'] ?? '';
    return image.startsWith('/') ? image : null;
  }

  HostLaunchCommand get command {
    if (_inFlatpak) {
      return const HostLaunchCommand('flatpak-spawn', [
        '/app/bin/airclone',
        '--assistant-host',
      ]);
    }
    final image = _runningAppImage;
    if (image != null) {
      return HostLaunchCommand(image, const ['--assistant-host']);
    }
    return HostLaunchCommand(appPath, const ['--assistant-host']);
  }

  Future<void> start() async {
    final launch = command;
    if (_inFlatpak == false) {
      final path = launch.executable;
      if (!await File(path).exists()) {
        throw WireError(
          kCouldNotStartCode,
          _runningAppImage != null
              ? 'Could not start Airclone: the AppImage was not found ($path).'
              : 'Could not start Airclone: the app was not found beside this program ($path).',
          exitCodeOverride: CliExit.usage,
        );
      }
    }
    try {
      await Process.start(
        launch.executable,
        launch.arguments,
        mode: ProcessStartMode.detached,
        runInShell: false,
      );
    } on ProcessException catch (error) {
      throw WireError(
        kCouldNotStartCode,
        'Could not start Airclone (${launch.executable}): ${error.message}',
        exitCodeOverride: CliExit.usage,
      );
    }
  }
}
