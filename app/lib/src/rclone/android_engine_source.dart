/// The older rclone engines on Android. Android runs a program only from the
/// installed app's library folder, so nothing is downloaded by Airclone: an APK
/// from GitHub or F-Droid has both engines inside it, and Google Play delivers
/// the older one as an on-demand module (app/android/engine_module). Both end
/// up as `librclone_<series>.so` in that folder.
///
/// No hash is checked here, unlike a download on a computer: these files are
/// part of the installed package, whose signature Android checks at install,
/// and the app cannot write to its library folder.
library;

import 'dart:io';

import 'package:flutter/services.dart';

import 'beta_engine.dart' show BetaEngineError;
import 'engine_version_source.dart';
import 'engine_versions.dart';

/// `175` for the v1.75 series: what the file and the module are named after.
String engineFileDigits(PinnedEngineVersion pin) =>
    pin.series.substring(1).replaceAll('.', '');

/// About what Google Play downloads for one engine: 25 MB on a 64-bit or
/// 32-bit ARM phone, 35 MB on x86 (measured 2026-12-29).
const kEngineDownloadSize = 'about 25 to 35 MB';

/// Why Google Play did not deliver an engine, in words for the user.
String engineStoreFailure(String code) => switch (code) {
  'network' =>
    'Google Play could not download it: there is no network. '
        'Nothing changed.',
  'space' => 'There is not enough free space for it. Nothing changed.',
  'cancelled' => 'The download was cancelled. Nothing changed.',
  'unavailable' =>
    'Google Play cannot deliver it to this installation. '
        'Nothing changed.',
  _ => 'Google Play could not download it. Nothing changed.',
};

class AndroidEngineSource implements EngineVersionSource {
  const AndroidEngineSource({required this.fromStore});

  /// True in the build from Google Play.
  final bool fromStore;

  static const channel = MethodChannel('airclone/native');

  @override
  EngineDelivery get delivery =>
      fromStore ? EngineDelivery.store : EngineDelivery.insideApp;

  @override
  bool get canChoose => true;

  @override
  bool get downloadsProgram => false;

  @override
  Future<bool> includesProgram(PinnedEngineVersion pin) async => true;

  @override
  Future<String?> installedProgram(PinnedEngineVersion pin) async {
    try {
      // Asked each time: installing a module moves the folder.
      final folder = await channel.invokeMethod<String>('nativeLibraryDir');
      if (folder == null || folder.isEmpty) return null;
      final path = '$folder/librclone_${engineFileDigits(pin)}.so';
      return await File(path).exists() ? path : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> makeAvailable(
    PinnedEngineVersion pin, {
    void Function(String message)? onStatus,
  }) async {
    if (await installedProgram(pin) != null) return;
    if (!fromStore) {
      throw BetaEngineError(
        'rclone ${pin.version} is not part of this copy of Airclone.',
      );
    }
    final series = engineFileDigits(pin);
    final name = 'rclone ${pin.version}';
    onStatus?.call('Downloading $name from Google Play…');
    channel.setMethodCallHandler((call) async {
      if (call.method != 'engineProgress') return;
      final args = call.arguments as Map<Object?, Object?>;
      final done = args['done'] as int? ?? 0;
      final total = args['total'] as int? ?? 0;
      if (args['series'] != series || total <= 0) return;
      onStatus?.call(
        'Downloading $name from Google Play… ${done * 100 ~/ total}% of '
        '${(total / (1024 * 1024)).round()} MB',
      );
    });
    try {
      await channel.invokeMethod<void>('installEngine', {'series': series});
    } on PlatformException catch (e) {
      throw BetaEngineError(engineStoreFailure(e.code));
    } finally {
      channel.setMethodCallHandler(null);
    }
  }
}
