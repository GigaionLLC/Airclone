import 'dart:io';

import '../wire_error.dart';
import '../exit_codes.dart';

/// Starts the Airclone app beside this executable with `--assistant-host`.
class HostLauncher {
  final String executablePath;
  final String? operatingSystem;

  HostLauncher({
    String? executablePath,
    this.operatingSystem,
  }) : executablePath = executablePath ?? Platform.resolvedExecutable;

  String get appFileName {
    final os = operatingSystem ?? Platform.operatingSystem;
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

  Future<void> start() async {
    final path = appPath;
    if (!await File(path).exists()) {
      throw WireError(
        kCouldNotStartCode,
        'Could not start Airclone: the app was not found beside this program ($path).',
        exitCodeOverride: CliExit.usage,
      );
    }
    try {
      await Process.start(
        path,
        const ['--assistant-host'],
        mode: ProcessStartMode.detached,
        runInShell: false,
      );
    } on ProcessException catch (error) {
      throw WireError(
        kCouldNotStartCode,
        'Could not start Airclone ($path): ${error.message}',
        exitCodeOverride: CliExit.usage,
      );
    }
  }
}
