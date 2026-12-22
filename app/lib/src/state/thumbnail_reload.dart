import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'folder_preview.dart';
import 'thumbnail_service.dart';

/// A reload signal that mounted `ThumbnailImage`s listen to. Each [tick] bump
/// asks tiles to re-attempt; when [force] is set they also bypass (and
/// overwrite) the on-disk cache so a stale/corrupt thumbnail is regenerated.
///
/// This carries ONLY the reload epoch — not the progress of a whole folder — so
/// tile listeners are woken rarely (a per-completion progress counter here would fan
/// thousands of no-op notifications out across every tile).
@immutable
class ThumbnailReloadSignal {
  const ThumbnailReloadSignal({
    this.tick = 0,
    this.force = false,
    this.failedOnly = false,
    this.place,
  });

  final int tick;
  final bool force;

  /// Only downloads that were given up: a folder that turned out to have no
  /// pictures is not listed again.
  final bool failedOnly;

  /// Only tiles of this place (see thumbPlaceOf); null for all. The other half of
  /// a split may show a remote that nobody asked about.
  final String? place;

  bool isFor(String? tile) => place == null || place == tile;
}

/// Coordinates thumbnail reloads across the app.
class ThumbnailReloadController extends Notifier<ThumbnailReloadSignal> {
  @override
  ThumbnailReloadSignal build() => const ThumbnailReloadSignal();

  /// Soft reload: mounted tiles that never resolved re-attempt; already-loaded
  /// (or disk-cached) tiles stay instant. This is the cheap "some didn't load"
  /// fix — it re-fetches only the placeholders.
  void reload({String? place}) => _again(place: place);

  /// The user refreshed the folder: what was given up because the remote was too
  /// slow gets another chance.
  void refreshed() => _again(failedOnly: true);

  void _again({bool force = false, bool failedOnly = false, String? place}) {
    ref.read(thumbnailServiceProvider).retryGivenUp();
    ref.read(folderPreviewServiceProvider).retryGivenUp();
    state = ThumbnailReloadSignal(
      tick: state.tick + 1,
      force: force,
      failedOnly: failedOnly,
      place: place,
    );
  }

  /// Hard rebuild: every mounted tile re-fetches, bypassing + overwriting the
  /// cache. Use when a cached thumbnail is stale or wrong.
  void rebuild({String? place}) => _again(force: true, place: place);
}

/// App-wide thumbnail reload coordinator.
final thumbnailReloadProvider =
    NotifierProvider<ThumbnailReloadController, ThumbnailReloadSignal>(
      ThumbnailReloadController.new,
    );
