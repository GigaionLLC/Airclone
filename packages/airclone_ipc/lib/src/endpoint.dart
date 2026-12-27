import 'dart:io';

import 'bridge.dart';
import 'posix.dart';
import 'windows.dart';

/// The single per-user local bridge endpoint.
class BridgeEndpoint {
  BridgeEndpoint._({
    required this.operatingSystem,
    required this.folderPath,
    required this.addressPath,
  });

  /// `socketFileName` inside [folderPath] on Linux and macOS.
  static const String socketFileName = 'bridge.sock';

  /// Owner-only pipe-name file inside [folderPath] on Windows.
  static const String pipeFileName = 'bridge.pipe';

  /// Exclusive listener lock file inside [folderPath] on Windows.
  static const String lockFileName = 'bridge.lock';

  final String operatingSystem;

  /// The private folder the endpoint lives in.
  final String folderPath;

  /// The Unix socket path (Linux/macOS) or the pipe-name file (Windows).
  final String addressPath;

  static BridgeEndpoint forThisUser({
    Map<String, String>? environment,
    String? operatingSystem,
    String flatpakInfoPath = '/.flatpak-info',
  }) {
    final os = operatingSystem ?? Platform.operatingSystem;
    final env = environment ?? Platform.environment;
    switch (os) {
      case 'linux':
        final xdg = env['XDG_RUNTIME_DIR'];
        final flatpakId = env['FLATPAK_ID'] ?? '';
        final flatpak =
            flatpakId.isNotEmpty &&
            !flatpakId.contains('/') &&
            flatpakId != '.' &&
            flatpakId != '..' &&
            File(flatpakInfoPath).existsSync();
        final String folder;
        if (xdg != null && xdg.isNotEmpty) {
          final base = _stripTrailingSlash(xdg);
          folder = flatpak ? '$base/app/$flatpakId/airclone' : '$base/airclone';
        } else {
          final home = _requiredEnv(env, 'HOME', os);
          folder = '${_stripTrailingSlash(home)}/.cache/airclone/run';
        }
        return BridgeEndpoint._(
          operatingSystem: os,
          folderPath: folder,
          addressPath: '$folder/${BridgeEndpoint.socketFileName}',
        );
      case 'macos':
        final home = _requiredEnv(env, 'HOME', os);
        final folder =
            '${_stripTrailingSlash(home)}'
            '/Library/Caches/com.gigaionllc.airclone/run';
        return BridgeEndpoint._(
          operatingSystem: os,
          folderPath: folder,
          addressPath: '$folder/${BridgeEndpoint.socketFileName}',
        );
      case 'windows':
        final localAppData = _requiredEnv(env, 'LOCALAPPDATA', os);
        final folder =
            '${_stripTrailingBackslash(localAppData)}'
            '\\Gigaion\\Airclone\\run';
        return BridgeEndpoint._(
          operatingSystem: os,
          folderPath: folder,
          addressPath: '$folder\\${BridgeEndpoint.pipeFileName}',
        );
      default:
        throw BridgeException('unsupported operating system: $os');
    }
  }

  Future<BridgeListener> listen() {
    _checkHostMatch();
    if (Platform.isWindows) {
      return listenWindows(folderPath, addressPath);
    }
    return listenPosix(folderPath, addressPath);
  }

  Future<BridgeConnection?> connect() {
    _checkHostMatch();
    if (Platform.isWindows) {
      return connectWindows(folderPath, addressPath);
    }
    return connectPosix(folderPath, addressPath);
  }

  void _checkHostMatch() {
    if (operatingSystem != Platform.operatingSystem) {
      throw BridgeException(
        'endpoint was built for $operatingSystem on ${Platform.operatingSystem}',
      );
    }
  }
}

String _requiredEnv(Map<String, String> env, String name, String os) {
  final value = env[name];
  if (value == null || value.isEmpty) {
    throw BridgeException('$name is not set; cannot place the $os endpoint');
  }
  return value;
}

String _stripTrailingSlash(String path) {
  if (path.length > 1 && path.endsWith('/')) {
    return path.substring(0, path.length - 1);
  }
  return path;
}

String _stripTrailingBackslash(String path) {
  if (path.length > 1 && path.endsWith('\\')) {
    return path.substring(0, path.length - 1);
  }
  return path;
}
