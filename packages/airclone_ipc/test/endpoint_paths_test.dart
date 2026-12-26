import 'dart:io';

import 'package:airclone_ipc/airclone_ipc.dart';
import 'package:test/test.dart';

void main() {
  test('Linux uses XDG_RUNTIME_DIR/airclone and bridge.sock', () {
    final endpoint = BridgeEndpoint.forThisUser(
      operatingSystem: 'linux',
      environment: <String, String>{
        'HOME': '/home/someone',
        'XDG_RUNTIME_DIR': '/run/user/1000',
      },
    );
    expect(endpoint.operatingSystem, 'linux');
    expect(endpoint.folderPath, '/run/user/1000/airclone');
    expect(endpoint.addressPath, '/run/user/1000/airclone/bridge.sock');
  });

  test('Flatpak uses XDG_RUNTIME_DIR/app/FLATPAK_ID/airclone', () {
    final dir = Directory.systemTemp.createTempSync('airclone_flatpak_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final marker = File('${dir.path}/.flatpak-info')
      ..writeAsStringSync('[Application]\nname=com.gigaionllc.airclone\n');
    final endpoint = BridgeEndpoint.forThisUser(
      operatingSystem: 'linux',
      environment: <String, String>{
        'HOME': '/home/someone',
        'XDG_RUNTIME_DIR': '/run/user/1000',
        'FLATPAK_ID': 'com.gigaionllc.airclone',
      },
      flatpakInfoPath: marker.path,
    );
    expect(
      endpoint.folderPath,
      '/run/user/1000/app/com.gigaionllc.airclone/airclone',
    );
    expect(
      endpoint.addressPath,
      '/run/user/1000/app/com.gigaionllc.airclone/airclone/bridge.sock',
    );
  });

  test('Flatpak needs both FLATPAK_ID and /.flatpak-info', () {
    final dir = Directory.systemTemp.createTempSync('airclone_flatpak_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final marker = File('${dir.path}/.flatpak-info')
      ..writeAsStringSync('[Application]\n');
    final missingMarker = '${dir.path}/absent';
    final noId = BridgeEndpoint.forThisUser(
      operatingSystem: 'linux',
      environment: <String, String>{
        'XDG_RUNTIME_DIR': '/run/user/1000/',
        'FLATPAK_ID': '',
      },
      flatpakInfoPath: marker.path,
    );
    expect(noId.folderPath, '/run/user/1000/airclone');
    final noMarker = BridgeEndpoint.forThisUser(
      operatingSystem: 'linux',
      environment: <String, String>{
        'XDG_RUNTIME_DIR': '/run/user/1000/',
        'FLATPAK_ID': 'com.gigaionllc.airclone',
      },
      flatpakInfoPath: missingMarker,
    );
    expect(noMarker.folderPath, '/run/user/1000/airclone');
    final badId = BridgeEndpoint.forThisUser(
      operatingSystem: 'linux',
      environment: <String, String>{
        'XDG_RUNTIME_DIR': '/run/user/1000',
        'FLATPAK_ID': '../escape',
      },
      flatpakInfoPath: marker.path,
    );
    expect(badId.folderPath, '/run/user/1000/airclone');
  });

  test('Linux falls back to HOME/.cache/airclone/run', () {
    final endpoint = BridgeEndpoint.forThisUser(
      operatingSystem: 'linux',
      environment: <String, String>{'HOME': '/home/someone'},
    );
    expect(endpoint.folderPath, '/home/someone/.cache/airclone/run');
    expect(
      endpoint.addressPath,
      '/home/someone/.cache/airclone/run/bridge.sock',
    );
  });

  test('Linux trailing slash and empty XDG_RUNTIME_DIR', () {
    final slash = BridgeEndpoint.forThisUser(
      operatingSystem: 'linux',
      environment: <String, String>{'XDG_RUNTIME_DIR': '/run/user/1000/'},
    );
    expect(slash.folderPath, '/run/user/1000/airclone');
    final empty = BridgeEndpoint.forThisUser(
      operatingSystem: 'linux',
      environment: <String, String>{
        'HOME': '/home/someone/',
        'XDG_RUNTIME_DIR': '',
      },
    );
    expect(empty.folderPath, '/home/someone/.cache/airclone/run');
  });

  test('macOS uses HOME/Library/Caches/com.gigaionllc.airclone/run', () {
    final endpoint = BridgeEndpoint.forThisUser(
      operatingSystem: 'macos',
      environment: <String, String>{'HOME': '/Users/someone'},
    );
    expect(
      endpoint.folderPath,
      '/Users/someone/Library/Caches/com.gigaionllc.airclone/run',
    );
    expect(
      endpoint.addressPath,
      '/Users/someone/Library/Caches/com.gigaionllc.airclone/run/bridge.sock',
    );
  });

  test('Windows uses LOCALAPPDATA\\Gigaion\\Airclone\\run', () {
    final endpoint = BridgeEndpoint.forThisUser(
      operatingSystem: 'windows',
      environment: <String, String>{
        'LOCALAPPDATA': r'C:\Users\someone\AppData\Local',
      },
    );
    expect(
      endpoint.folderPath,
      r'C:\Users\someone\AppData\Local\Gigaion\Airclone\run',
    );
    expect(
      endpoint.addressPath,
      r'C:\Users\someone\AppData\Local\Gigaion\Airclone\run\bridge.pipe',
    );
  });

  test('missing environment and unsupported OS are clear errors', () {
    expect(
      () => BridgeEndpoint.forThisUser(
        operatingSystem: 'linux',
        environment: <String, String>{},
      ),
      throwsA(
        isA<BridgeException>().having(
          (e) => e.message,
          'message',
          contains('HOME'),
        ),
      ),
    );
    expect(
      () => BridgeEndpoint.forThisUser(
        operatingSystem: 'macos',
        environment: <String, String>{'HOME': '', 'XDG_RUNTIME_DIR': '/x'},
      ),
      throwsA(isA<BridgeException>()),
    );
    expect(
      () => BridgeEndpoint.forThisUser(
        operatingSystem: 'windows',
        environment: <String, String>{},
      ),
      throwsA(
        isA<BridgeException>().having(
          (e) => e.message,
          'message',
          contains('LOCALAPPDATA'),
        ),
      ),
    );
    expect(
      () => BridgeEndpoint.forThisUser(
        operatingSystem: 'plan9',
        environment: <String, String>{'HOME': '/x'},
      ),
      throwsA(isA<BridgeException>()),
    );
  });
}
