/// What the app calls the device it is on: one name everywhere, that people can
/// type, and that no saved setting depends on.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/bookmarks_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/device_words.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/ui/layout_kit/address.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void on(String system) {
    debugDeviceSystem = system;
    addTearDown(() => debugDeviceSystem = 'windows');
  }

  test('each device by its own name', () {
    for (final (system, form, name) in [
      ('windows', DeviceForm.desktop, 'This PC'),
      ('macos', DeviceForm.desktop, 'This Mac'),
      ('linux', DeviceForm.desktop, 'This computer'),
      ('android', DeviceForm.phone, 'This phone'),
      ('android', DeviceForm.tablet, 'This tablet'),
      ('android', DeviceForm.tv, 'This TV'),
      ('ios', DeviceForm.phone, 'This iPhone'),
      ('ios', DeviceForm.tablet, 'This iPad'),
    ]) {
      on(system);
      expect(form.thisOneTitle, name);
      expect(form.thisOne, 't${name.substring(1)}');
    }
  });

  test('in a browser it is the computer that serves the page', () {
    on('web');
    expect(DeviceForm.web.thisOneTitle, 'Host computer');
    expect(DeviceForm.web.thisOne, 'the host computer');
  });

  group('typed as an address', () {
    const work = Remote(name: 'work', type: 'drive', fs: 'work:');
    const disk = Remote(name: 'C:', type: 'local', fs: 'C:/', isLocal: true);

    test('every name leads to the start page, wherever one is', () {
      for (final typed in [
        'This PC',
        'this pc ',
        'This Mac',
        'This iPad',
        'This tablet',
        'This TV',
        'Host computer',
      ]) {
        for (final current in [null, work, disk]) {
          expect(
            readAddress(typed, current: current, places: const [disk, work]),
            (remote: null, path: '', problem: null),
            reason: '$typed from ${current?.name}',
          );
        }
      }
    });

    test('a folder and a remote of that name can still be opened', () {
      const named = Remote(name: 'This PC', type: 'sftp', fs: 'This PC:');
      expect(readAddress('work:This PC', current: null, places: const [work]), (
        remote: work,
        path: 'This PC',
        problem: null,
      ));
      expect(readAddress('This PC', current: null, places: const [named]), (
        remote: named,
        path: '',
        problem: null,
      ));
    });

    test('anything else unknown is still a problem', () {
      expect(
        readAddress('This', current: null, places: const [work]).problem,
        isNotNull,
      );
    });
  });

  group("the app's own folder on an iPhone or iPad", () {
    test('is called what the Files app calls it', () {
      on('ios');
      expect(
        shownFolderName(kOnMyDevice, form: DeviceForm.phone),
        'On My iPhone',
      );
      expect(
        shownFolderName(kOnMyDevice, form: DeviceForm.tablet),
        'On My iPad',
      );
      expect(shownFolderName('Photos', form: DeviceForm.phone), 'Photos');
    });

    test('is a device, also where it was stored as a document folder', () {
      on('ios');
      final now = buildIosUserFolders('/c/Documents').single;
      expect(now.kind, LocalKind.device);
      expect(now.remote.name, startsWith('On My iP'));
      expect(now.toJson()['name'], 'On My Device');

      final old = LocalLocation.fromJson({
        ...now.toJson(),
        'name': 'On My Device',
        'kind': 'documents',
      });
      expect(old.kind, LocalKind.device);
      expect(old.remote, now.remote);
    });

    test('a pin and a saved view of it stay', () {
      on('ios');
      final shown = buildIosUserFolders('/c/Documents').single.remote;
      final pin = Bookmark.fromJson(const {
        'name': 'On My Device',
        'type': 'local',
        'fs': '/c/Documents/',
        'path': 'Trips',
        'isLocal': true,
      });
      expect(pin.remote, shown);
      expect(pin.toJson()['name'], 'On My Device');
      expect(shownViewKey('mac:On My Device'), 'mac:${shown.name}');
      expect(storedViewKey('mac:${shown.name}'), 'mac:On My Device');
    });

    test('a folder of that name elsewhere is left alone', () {
      on('android');
      expect(shownFolderName(kOnMyDevice, form: DeviceForm.phone), kOnMyDevice);
      expect(storedFolderName('On My iPad'), 'On My iPad');
    });
  });
}
