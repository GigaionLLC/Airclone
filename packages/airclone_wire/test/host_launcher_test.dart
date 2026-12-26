import 'dart:io';

import 'package:airclone_wire/airclone_wire.dart';
import 'package:test/test.dart';

void main() {
  test('ordinary builds start the app beside the program', () {
    final launcher = HostLauncher(
      executablePath: '/opt/airclone/bin/airclone-cli',
      operatingSystem: 'linux',
      environment: const {},
    );
    final command = launcher.command;
    final dir = File('/opt/airclone/bin/airclone-cli').parent.path;
    expect(command.executable, '$dir${Platform.pathSeparator}airclone');
    expect(command.arguments, ['--assistant-host']);
  });

  test('an AppImage starts its own file, not the binary on the mount', () {
    final launcher = HostLauncher(
      executablePath: '/tmp/.mount_Airclone/usr/bin/airclone-cli',
      operatingSystem: 'linux',
      environment: const {
        'APPIMAGE': '/home/someone/Airclone-x86_64.AppImage',
        'APPDIR': '/tmp/.mount_Airclone/',
      },
    );
    final command = launcher.command;
    expect(command.executable, '/home/someone/Airclone-x86_64.AppImage');
    expect(command.arguments, ['--assistant-host']);
  });

  test('an inherited APPIMAGE from another mount is ignored', () {
    for (final env in const <Map<String, String>>[
      {'APPIMAGE': '/home/someone/Other.AppImage'},
      {
        'APPIMAGE': '/home/someone/Other.AppImage',
        'APPDIR': '/tmp/.mount_other',
      },
      {'APPIMAGE': '/home/someone/Airclone.AppImage', 'APPDIR': '/tmp/../opt'},
      {'APPIMAGE': 'Airclone.AppImage', 'APPDIR': '/tmp/.mount_airclone'},
      {'APPIMAGE': '/home/someone/Airclone.AppImage', 'APPDIR': ''},
    ]) {
      final launcher = HostLauncher(
        executablePath: '/tmp/.mount_airclone/usr/bin/airclone-cli',
        operatingSystem: 'linux',
        environment: env,
      );
      expect(
        launcher.command.executable,
        '/tmp/.mount_airclone/usr/bin/airclone',
        reason: '$env',
      );
    }
  });

  test(
    'a Flatpak starts a new sandbox through flatpak-spawn, never --host',
    () {
      final dir = Directory.systemTemp.createTempSync(
        'airclone_flatpak_marker_',
      );
      addTearDown(() => dir.deleteSync(recursive: true));
      final marker = File('${dir.path}/.flatpak-info')
        ..writeAsStringSync('[Application]\n');
      final launcher = HostLauncher(
        executablePath: '/app/airclone/airclone-cli',
        operatingSystem: 'linux',
        environment: const {
          'FLATPAK_ID': 'com.gigaionllc.airclone',
          'XDG_RUNTIME_DIR': '/run/user/1000',
        },
        flatpakInfoPath: marker.path,
      );
      final command = launcher.command;
      expect(command.executable, 'flatpak-spawn');
      expect(command.arguments, ['/app/bin/airclone', '--assistant-host']);
      expect(command.arguments, isNot(contains('--host')));
    },
  );

  test('Flatpak needs FLATPAK_ID and /.flatpak-info', () {
    final dir = Directory.systemTemp.createTempSync('airclone_flatpak_marker_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final missing = '${dir.path}/missing';
    final noMarker = HostLauncher(
      executablePath: '/app/airclone/airclone-cli',
      operatingSystem: 'linux',
      environment: const {'FLATPAK_ID': 'com.gigaionllc.airclone'},
      flatpakInfoPath: missing,
    );
    expect(noMarker.command.executable, '/app/airclone/airclone');
    final noId = HostLauncher(
      executablePath: '/app/airclone/airclone-cli',
      operatingSystem: 'linux',
      environment: const {},
      flatpakInfoPath: missing,
    );
    expect(noId.command.executable, '/app/airclone/airclone');
  });
}
