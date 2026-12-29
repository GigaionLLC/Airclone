import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'host_platform.dart';
import 'local_locations.dart';

/// Bridge to the few Android facts/actions Dart can't reach on its own
/// (see MainActivity.kt). Every call is a safe no-op off Android.
const _channel = MethodChannel('airclone/native');

/// Whether the app is running on an Android TV. Resolved once in main() before
/// runApp, exactly like [androidStorageRoot] and for the same reason: the shell
/// is chosen inside a synchronous build().
///
/// False on every other platform and false until [initAndroidIsTelevision]
/// completes, so nothing can accidentally get the TV shell.
bool androidIsTelevision = false;

/// Asks Android whether this is a television (see MainActivity.kt).
Future<void> initAndroidIsTelevision() async {
  if (!HostPlatform.isAndroid) return;
  try {
    androidIsTelevision =
        await _channel.invokeMethod<bool>('isTelevision') ?? false;
  } catch (_) {
    // An old build without the method, or a channel failure. Staying false
    // means a TV renders the existing touch shell - degraded, not broken.
  }
}

const _rotations = EventChannel('airclone/display_rotation');

/// Asked of Flutter rather than the host, so a widget test can be a phone.
bool get _onAndroid =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// One event each time the screen has turned, while listened to (see
/// DisplayRotation.kt). Nothing off Android.
Stream<Object?> androidDisplayRotations() => _onAndroid
    ? _rotations.receiveBroadcastStream()
    : const Stream<Object?>.empty();

/// Whether asking for the camera again would show Android's question. False off
/// Android: iOS asks once only.
Future<bool> androidCanAskForCamera() async {
  if (!_onAndroid) return false;
  try {
    return await _channel.invokeMethod<bool>('canAskForCamera') ?? false;
  } catch (_) {
    return false;
  }
}

/// Resolves the device's real shared-storage root (differs from
/// /storage/emulated/0 for secondary users and work profiles). Called once in
/// main() before runApp; keeps the location providers synchronous.
Future<void> initAndroidStorageRoot() async {
  if (!HostPlatform.isAndroid) return;
  try {
    final dir = await _channel.invokeMethod<String>('externalStorageDir');
    if (dir != null && dir.isNotEmpty) androidStorageRoot = dir;
  } catch (_) {
    // keep the default
  }
}

/// Whether the app may read real filesystem paths under shared storage
/// (All Files Access on Android 11+; implicitly true before that and on
/// desktop). rclone's `local` backend needs this for anything outside the
/// app's own directories.
final allFilesAccessProvider = FutureProvider<bool>((ref) async {
  if (!HostPlatform.isAndroid) return true;
  try {
    return await _channel.invokeMethod<bool>('hasAllFilesAccess') ?? false;
  } catch (_) {
    return false;
  }
});

/// Android leaves the files out of the folders of the device until the user
/// allows more. The folders are there, so nothing looks wrong.
final needsFileAccessProvider = Provider<bool>(
  (ref) =>
      HostPlatform.isAndroid &&
      ref.watch(allFilesAccessProvider).valueOrNull == false,
);

/// PNG bytes of a representative frame from the video at [url] (fetched with
/// [headers], scaled into a [size]-px box), or null when Android can't decode
/// one — or off Android entirely.
///
/// This exists because libmpv, which captures keyframes on every other
/// platform, decodes into a Surface on Android: its `screenshot` command has
/// no CPU-readable frame to return, so video tiles never got one. Android's
/// own MediaMetadataRetriever does (see MainActivity.kt).
Future<Uint8List?> androidVideoThumbnail(
  String url,
  Map<String, String> headers,
  int size,
) async {
  if (!HostPlatform.isAndroid) return null;
  try {
    return await _channel.invokeMethod<Uint8List>('videoThumbnail', {
      'url': url,
      'headers': headers,
      'size': size,
    });
  } catch (_) {
    // Undecodable media, a dead engine, an old build without the method —
    // all mean the same thing here: no thumbnail.
    return null;
  }
}

/// Whether the phone reaches the internet over mobile data right now. False off
/// Android and whenever it cannot say. The iPhone app cannot tell yet.
Future<bool> androidOnMobileData() async {
  if (!HostPlatform.isAndroid) return false;
  try {
    return await _channel.invokeMethod<bool>('onMobileData') ?? false;
  } catch (_) {
    return false;
  }
}

/// Opens Android's All Files Access settings screen for this app. The user
/// grants it there and returns; call `ref.invalidate(allFilesAccessProvider)`
/// on resume/next build to pick up the new state.
Future<void> requestAllFilesAccess() async {
  if (!HostPlatform.isAndroid) return;
  try {
    await _channel.invokeMethod<void>('requestAllFilesAccess');
  } catch (_) {
    // settings screen unavailable — nothing else to do
  }
}
