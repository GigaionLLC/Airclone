/// What the app calls the device it is on. The only place that decides it, so
/// that a phone is a phone on every page and in every style.
library;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'device_form.dart';
import 'host_platform.dart';

/// Stands in for the system in tests, which run on whatever computer there is.
/// `test/flutter_test_config.dart` sets it to `windows` for all of them.
@visibleForTesting
String? debugDeviceSystem;

/// The system for the words here, in the vocabulary of
/// [HostPlatform.operatingSystem].
String get _system => debugDeviceSystem ?? HostPlatform.operatingSystem;

extension DeviceWords on DeviceForm {
  /// The device in the middle of a sentence: "this PC", "this Mac", "this
  /// iPhone". Windows calls only itself a PC.
  ///
  /// In a browser the disks and remotes are those of the computer that serves the
  /// page, which may be another one, so it is never "this" one there.
  String get thisOne => switch ((this, _system)) {
    (DeviceForm.web, _) || (_, 'web') => 'the host computer',
    (DeviceForm.tv, _) => 'this TV',
    (DeviceForm.tablet, 'ios') => 'this iPad',
    (DeviceForm.tablet, _) => 'this tablet',
    (DeviceForm.phone, 'ios') => 'this iPhone',
    (DeviceForm.phone, _) => 'this phone',
    (DeviceForm.desktop, 'windows') => 'this PC',
    (DeviceForm.desktop, 'macos') => 'this Mac',
    (DeviceForm.desktop, _) => 'this computer',
  };

  /// [thisOne] as a heading, and as the name of the page a tab starts on.
  ///
  /// Only ever shown. Nothing may store it: the same settings are read by an app
  /// that calls the device something else.
  String get thisOneTitle {
    final one = thisOne;
    return one.startsWith('this ') ? 'T${one.substring(1)}' : 'Host computer';
  }
}

/// Every name the start page has on some device.
const _startPageNames = {
  'this pc',
  'this mac',
  'this computer',
  'this phone',
  'this tablet',
  'this tv',
  'this iphone',
  'this ipad',
  'host computer',
  'all locations',
};

/// What the macOS Style calls it. Many folders have these names too.
const _startPageNamesOnIt = {'computer', 'browse'};

/// Whether [typed] in an address bar means the start page. The names of all
/// devices do: people know "This PC" from Windows, and until 1.2.0 it was the
/// name everywhere. Some only do [onIt], where no folder can be meant.
bool namesStartPage(String typed, {required bool onIt}) {
  final name = typed.trim().toLowerCase();
  return _startPageNames.contains(name) ||
      onIt && _startPageNamesOnIt.contains(name);
}

/// The app's own folder on an iPhone or iPad, as it is stored.
const String kOnMyDevice = 'On My Device';
const _onMy = {kOnMyDevice, 'On My iPhone', 'On My iPad'};

/// [stored], the name of a folder on this device, as it is shown here. The Files
/// app of Apple has that folder under "On My iPhone" or "On My iPad".
String shownFolderName(String stored, {DeviceForm? form}) =>
    _system == 'ios' && _onMy.contains(stored)
    ? (form ?? deviceFormNow()) == DeviceForm.tablet
          ? 'On My iPad'
          : 'On My iPhone'
    : stored;

/// The other way round, for what is written down.
String storedFolderName(String shown) =>
    _system == 'ios' && _onMy.contains(shown) ? kOnMyDevice : shown;

/// The same two for the keys of saved views, which may have the name of a layout
/// and a colon before the name of the place.
String shownViewKey(String stored) => _lastName(stored, shownFolderName);
String storedViewKey(String shown) => _lastName(shown, storedFolderName);

String _lastName(String key, String Function(String) change) {
  final at = key.lastIndexOf(':') + 1;
  return '${key.substring(0, at)}${change(key.substring(at))}';
}
