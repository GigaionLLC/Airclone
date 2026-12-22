import 'dart:convert';
import 'dart:ui' as ui;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'android_native.dart';
import 'thumbnail_prefs.dart';

/// Pictures larger than this are not downloaded from a remote unasked.
const int kMaxAutoThumbBytes = 10 * 1024 * 1024;

/// The same on mobile data.
const int kMaxMobileThumbBytes = 1024 * 1024;

/// Pictures larger than this are never read, asked for or not: the whole file is
/// held in memory while it is decoded.
const int kMaxThumbSourceBytes = 128 * 1024 * 1024;

/// Why a file keeps its icon.
enum ThumbRefusal {
  off,
  onlineOnly,
  cannotDecode,
  tooLarge,
  unknownSize,
  mobileData;

  /// Asking for the file by name lifts it.
  bool get canAsk => switch (this) {
    onlineOnly || tooLarge || unknownSize || mobileData => true,
    off || cannotDecode => false,
  };
}

/// What the rule has to know about a file.
@immutable
class ThumbSource {
  const ThumbSource({
    required this.place,
    this.local = false,
    this.video = false,
    this.kind = 'jpg',
    this.size = 0,
    this.onlineOnly = false,
    this.asked = false,
  });

  /// See [thumbPlaceOf].
  final String place;

  /// Reading it uses no network.
  final bool local;
  final bool video;

  /// See [thumbKindOf].
  final String kind;

  /// In bytes; negative when the remote does not say.
  final int size;

  /// Its contents are not on this device, though the file is listed here.
  final bool onlineOnly;

  /// The user asked for this very file.
  final bool asked;
}

/// Decides for every file whether its thumbnail may be made. A thumbnail that is
/// stored already is shown whatever this says, unless thumbnails are off.
@immutable
class ThumbRule {
  const ThumbRule({
    this.prefs = const ThumbnailPrefs(),
    this.decodable = const {},
    this.onMobileData = false,
  });

  final ThumbnailPrefs prefs;

  /// Which of [DecodableKinds.samples] this device can decode.
  final Set<String> decodable;
  final bool onMobileData;

  /// Mobile data is being saved right now.
  bool get saving => onMobileData && prefs.saveMobileData;

  ThumbRefusal? refuses(ThumbSource f) {
    if (!prefs.shows(f.place, video: f.video)) return ThumbRefusal.off;
    if (!f.video && !_decodes(f)) return ThumbRefusal.cannotDecode;
    if (f.onlineOnly && !f.asked) return ThumbRefusal.onlineOnly;
    // A video is never read whole, so its size says nothing about the cost.
    if (!f.video && f.size > kMaxThumbSourceBytes) return ThumbRefusal.tooLarge;
    if (f.local || f.asked) return null;
    if (!f.video && f.size < 0) return ThumbRefusal.unknownSize;
    if (!f.video && f.size > kMaxAutoThumbBytes) return ThumbRefusal.tooLarge;
    if (saving && (f.video || f.size > kMaxMobileThumbBytes)) {
      return ThumbRefusal.mobileData;
    }
    return null;
  }

  bool _decodes(ThumbSource f) =>
      _always.contains(f.kind) ||
      decodable.contains(f.kind) ||
      // Something rare that the system may know. On this machine trying costs
      // nothing; from a remote it could be a 60 MB camera file for nothing.
      f.local && f.kind != 'svg' && !DecodableKinds.samples.containsKey(f.kind);

  static const _always = {'jpg', 'png', 'gif', 'webp', 'bmp'};
}

/// What kind of picture [f] is, by its extension and then by its MIME type: one
/// name for each kind, so jpeg is `jpg` and tif is `tiff`.
String thumbKindOf(RcloneFile f) {
  final dot = f.name.lastIndexOf('.');
  final ext = dot <= 0 ? '' : f.name.substring(dot + 1).toLowerCase();
  final mime = f.mimeType.toLowerCase().split(';').first;
  String? known(String k) => switch (k) {
    'jpg' || 'jpeg' || 'jpe' || 'jfif' || 'pjpeg' => 'jpg',
    'png' || 'gif' || 'webp' || 'avif' || 'svg' => k,
    'bmp' || 'x-ms-bmp' => 'bmp',
    'heic' || 'heif' => 'heic',
    'tif' || 'tiff' => 'tiff',
    'svg+xml' => 'svg',
    _ => null,
  };
  return known(ext) ??
      (mime.startsWith('image/') ? known(mime.substring(6)) : null) ??
      ext;
}

/// Which kinds of picture this device can decode besides the usual ones. It
/// depends on the system and what is installed on it, so each kind is tried once
/// per start, with a tiny picture of its own.
class DecodableKinds extends Notifier<Set<String>> {
  late Future<Set<String>> _tried;

  /// The answer, once every kind has been tried.
  Future<Set<String>> get known => _tried;

  @override
  Set<String> build() {
    var gone = false;
    ref.onDispose(() => gone = true);
    _tried = () async {
      final found = <String>{
        for (final MapEntry(:key, :value) in samples.entries)
          if (await canDecode(base64Decode(value))) key,
      };
      if (!gone && found.isNotEmpty) state = found;
      return found;
    }();
    return const {};
  }

  @visibleForTesting
  static Future<bool> canDecode(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      try {
        (await codec.getNextFrame()).image.dispose();
      } finally {
        codec.dispose();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Plain red squares, a few pixels wide.
  static const samples = {
    'heic':
        'AAAAIGZ0eXBoZWljAAAAAG1pZjFoZWljbWlhZk1pSEIAAAF6bWV0YQAAAAAAAAAh'
        'aGRscgAAAAAAAAAAcGljdAAAAAAAAAAAAAAAAAAAAAAOcGl0bQAAAAAAAQAAADhp'
        'aW5mAAAAAAACAAAAFWluZmUCAAAAAAEAAGh2YzEAAAAAFWluZmUCAAABAAIAAEV4'
        'aWYAAAAALGlsb2MAAAAARAAAAgABAAAAAQAAAeIAAAAiAAIAAAABAAACBAAAAEYA'
        'AADBaXBycAAAAKNpcGNvAAAAFGlzcGUAAAAAAAAAQAAAAEAAAAB3aHZjQwEBQAAA'
        'ALAAAAAAAAPwAPz9+PgBAAsDoAABABhAAQwB//8BQAAAAwCwAAADAAADAAMqAkCh'
        'AAEAKkIBAQFAAAADALAAAAMAAAMAA6AggQXKk7cuTcBDQIEAAAMAZAAAAwBkCKIA'
        'AQAHRAHAcYCbIAAAABBwaXhpAAAAAAMICAgAAAAWaXBtYQAAAAAAAAABAAEDAYID'
        'AAAAGmlyZWYAAAAAAAAADmNkc2MAAgABAAEAAABAZnJlZQAAAAAAAAAAAAAAAAAA'
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAcG1k'
        'YXQAAAAeKAGvC8Aapj/zif/+ofZe2v3Ow6weLXb0Re7BYAHNAAAAAElJKgAIAAAA'
        'AwAaAQUAAQAAADIAAAAbAQUAAQAAADoAAAAoAQMAAQAAAAIAAAAAAAAAYAAAAAEA'
        'AABgAAAAAQAAAA==',
    'avif':
        'AAAAIGZ0eXBhdmlmAAAAAGF2aWZtaWYxbWlhZk1BMUIAAAD5bWV0YQAAAAAAAAAv'
        'aGRscgAAAAAAAAAAcGljdAAAAAAAAAAAAAAAAFBpY3R1cmVIYW5kbGVyAAAAAA5w'
        'aXRtAAAAAAABAAAAHmlsb2MAAAAARAAAAQABAAAAAQAAASEAAAAWAAAAKGlpbmYA'
        'AAAAAAEAAAAaaW5mZQIAAAAAAQAAYXYwMUNvbG9yAAAAAGppcHJwAAAAS2lwY28A'
        'AAAUaXNwZQAAAAAAAAAIAAAACAAAABBwaXhpAAAAAAMICAgAAAAMYXYxQ4EADAAA'
        'AAATY29scm5jbHgAAgACAAIAAAAAF2lwbWEAAAAAAAAAAQABBAECgwQAAAAebWRh'
        'dAoFGAi/7AIyDR8AAABYAAAAAK50MtA=',
    'tiff':
        'SUkqADcAAAD9AAD9AAD9AAD9AAAIAAgACABIAAAAAQAAAEgAAAABAAAATGF2YzYz'
        'LjEuMTAwAA4A/gAEAAEAAAAAAAAAAAEEAAEAAAACAAAAAQEEAAEAAAACAAAAAgED'
        'AAMAAAAUAAAAAwEDAAEAAAABAAAABgEDAAEAAAACAAAAEQEEAAEAAAAIAAAAFQED'
        'AAEAAAADAAAAFgEEAAEAAACSBAAAFwEEAAEAAAAMAAAAGgEFAAEAAAAaAAAAGwEF'
        'AAEAAAAiAAAAKAEDAAEAAAACAAAAMQECAA0AAAAqAAAAAAAAAA==',
  };
}

final decodableKindsProvider = NotifierProvider<DecodableKinds, Set<String>>(
  DecodableKinds.new,
);

/// Whether this device is on mobile data. Android is asked when a download is
/// about to start, at most every few seconds; everything else says no.
class MobileData extends Notifier<bool> {
  static const _believedFor = Duration(seconds: 10);
  final _age = Stopwatch();

  @override
  bool build() => false;

  @visibleForTesting
  Future<bool> ask() => androidOnMobileData();

  Future<void> _asked = Future.value();

  /// Completes once [state] is the answer. A whole screen of tiles asks at the
  /// same time, and all of them have to wait for it.
  Future<void> check() {
    if (_age.isRunning && _age.elapsed < _believedFor) return _asked;
    _age
      ..reset()
      ..start();
    return _asked = () async {
      final now = await ask();
      if (now != state) state = now;
    }();
  }
}

final mobileDataProvider = NotifierProvider<MobileData, bool>(MobileData.new);

final thumbRuleProvider = Provider<ThumbRule>(
  (ref) => ThumbRule(
    prefs: ref.watch(thumbnailPrefsProvider),
    decodable: ref.watch(decodableKindsProvider),
    onMobileData: ref.watch(mobileDataProvider),
  ),
);
