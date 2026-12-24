import 'dart:async';

import 'package:airclone/src/state/device_words.dart';

/// Runs around every test file. The tests call the device what it is called on
/// Windows, on whatever system they run.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  debugDeviceSystem = 'windows';
  await testMain();
}
