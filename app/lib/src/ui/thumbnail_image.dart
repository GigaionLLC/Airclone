import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/thumbnail_queue.dart';
import '../state/thumbnail_reload.dart';
import '../state/thumbnail_rule.dart';
import '../state/thumbnail_service.dart';
import 'theme/motion.dart';
import 'theme/tokens.dart';

/// Lazy thumbnail tile: shows [placeholder] until bytes resolve, then fades
/// in the decoded image. Loads only when mounted (visible-window-only), so
/// scrolling a tile into view triggers its fetch.
///
/// A single fetch can fail transiently — the object server may still be warming
/// up, the backend may be cold, or the engine may be mid-restart while the user
/// navigates. So the load **retries with backoff** instead of sticking on the
/// placeholder forever, and re-runs when the app broadcasts a
/// [thumbnailReloadProvider] reload (the "Reload / Rebuild thumbnails" actions).
/// A remote that went silent is not asked again by itself.
class ThumbnailImage extends ConsumerStatefulWidget {
  const ThumbnailImage({
    super.key,
    required this.request,
    required this.placeholder,
    this.fit = BoxFit.cover,
    this.extent,
    this.playSign = false,
  });

  final ThumbRequest request;
  final Widget placeholder;

  /// [BoxFit.cover] fills the tile. Anything else shows the whole picture, with
  /// nothing drawn behind it.
  final BoxFit fit;

  /// The longest side of the tile, from which the sharp size is chosen. Without
  /// it the request is taken as it is.
  final double? extent;

  /// Marks a video, once its picture is there.
  final bool playSign;

  @override
  ConsumerState<ThumbnailImage> createState() => _ThumbnailImageState();
}

class _ThumbnailImageState extends ConsumerState<ThumbnailImage> {
  /// Backoff between attempts; the last delay repeats if attempts exceed it.
  static const List<Duration> _backoff = [
    Duration(milliseconds: 400),
    Duration(milliseconds: 1200),
    Duration(seconds: 3),
  ];
  static const int _maxAttempts = 4;

  Uint8List? _bytes;
  int _reloadTick = 0;

  /// [ThumbnailImage.request] in the size this screen needs.
  ThumbRequest? _sharp;
  bool _loading = false;

  /// Bumped on every [_start]; an in-flight attempt whose token is stale (a
  /// reload fired, or the tile was recycled onto a different file) bails instead
  /// of writing the wrong bytes.
  int _gen = 0;

  /// This tile's place in the line for its current picture. Released when the
  /// tile scrolls away, so a picture nobody is looking at is not downloaded.
  ThumbWant? _want;

  @override
  void initState() {
    super.initState();
    _reloadTick = ref.read(thumbnailReloadProvider).tick;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _choose();
  }

  @override
  void dispose() {
    _want?.release();
    super.dispose();
  }

  @override
  void didUpdateWidget(ThumbnailImage old) {
    super.didUpdateWidget(old);
    // A recycled tile (grid/gallery reuse) or a post-refresh mod-time change
    // gives this element a different object — drop the stale bytes and refetch.
    if (old.request.cacheKey != widget.request.cacheKey) {
      _bytes = null;
      _sharp = null;
    } else if (!old.request.asked && widget.request.asked) {
      _sharp = null;
    }
    _choose();
  }

  /// Picks the size, and loads it unless that is what is showing already. While
  /// a larger one loads, the smaller one stays up.
  void _choose() {
    final extent = widget.extent;
    // A cropped picture needs its short side to be sharp.
    final crop = widget.fit == BoxFit.cover ? 1.5 : 1.0;
    final sharp = extent == null
        ? widget.request
        : widget.request.sharpAt(
            extent * crop * MediaQuery.devicePixelRatioOf(context),
          );
    final same = sharp == _sharp;
    _sharp = sharp; // also when only its address changed
    if (!same) _start();
  }

  /// Fetch (with bounded retry) and, on success, fade the image in. [force]
  /// bypasses the on-disk cache for a hard rebuild. Each call supersedes any
  /// earlier in-flight attempt via [_gen].
  Future<void> _start({bool force = false}) async {
    final gen = ++_gen;
    final req = _sharp!;
    _want?.release();
    _loading = true;
    // One want for all attempts: a retry keeps the tile's place in the line.
    final want = _want = ref.read(thumbQueueProvider).want();
    final service = ref.read(thumbnailServiceProvider);
    for (var attempt = 0; attempt < _maxAttempts; attempt++) {
      Uint8List? bytes;
      try {
        bytes = await service.load(req, force: force, want: want);
      } catch (_) {
        bytes = null;
      }
      // Superseded (a newer _start ran) or gone — discard this result.
      if (!mounted || gen != _gen) return;
      if (bytes != null) {
        setState(() => _bytes = bytes);
        break;
      }
      if (service.isSettled(req)) break;
      // Transient miss — wait, then retry (unless this was the last attempt).
      if (attempt < _maxAttempts - 1) {
        final i = attempt < _backoff.length ? attempt : _backoff.length - 1;
        await Future<void>.delayed(_backoff[i]);
        if (!mounted || gen != _gen) return;
      }
    }
    // Exhausted: keep the placeholder. A manual reload can re-arm the fetch.
    _loading = false;
  }

  /// React to an app-wide reload/rebuild broadcast.
  void _onReload(ThumbnailReloadSignal sig) {
    if (sig.tick == _reloadTick) return;
    _reloadTick = sig.tick;
    if (!sig.isFor(widget.request.source?.place)) return;
    if (!sig.force) return _startIfIdle();
    // A hard rebuild re-fetches, bypassing the cache. Until then the old picture
    // stays: it is the only one there is when the new one may not be loaded.
    _start(force: true);
  }

  /// The user made another choice, or the network changed. One switched off drops
  /// its picture: "Pictures only" leaves the tile of a video in place.
  void _onRule(ThumbRule rule) {
    final source = widget.request.source;
    if (source == null || rule.refuses(source) != ThumbRefusal.off) {
      return _startIfIdle();
    }
    _gen++;
    _want?.release();
    _loading = false;
    if (_bytes != null) setState(() => _bytes = null);
  }

  /// A tile that still shows its placeholder, and is not loading, tries again.
  void _startIfIdle() {
    if (_bytes == null && !_loading) _start();
  }

  @override
  Widget build(BuildContext context) {
    // Listen (not watch): reload epochs are rare, and this avoids rebuilding
    // every tile on unrelated notifier churn.
    ref.listen<ThumbnailReloadSignal>(
      thumbnailReloadProvider,
      (_, next) => _onReload(next),
    );
    ref.listen<ThumbRule>(thumbRuleProvider, (_, rule) => _onRule(rule));

    final cover = widget.fit == BoxFit.cover;
    final bytes = _bytes;
    Widget child = bytes == null
        ? KeyedSubtree(
            key: const ValueKey('thumb-placeholder'),
            child: widget.placeholder,
          )
        : Image.memory(
            bytes,
            key: const ValueKey('thumb-image'),
            fit: widget.fit,
            gaplessPlayback: true,
            width: double.infinity,
            height: double.infinity,
          );
    if (bytes != null && widget.playSign) {
      child = Stack(
        key: const ValueKey('thumb-video'),
        fit: StackFit.expand,
        children: [child, const VideoSign()],
      );
    }

    final faded = AnimatedSwitcher(
      // A new file gets a new switcher, or the old file's picture would stay
      // up, fading out, under the new file's name.
      key: ValueKey(widget.request.cacheKey),
      duration: motionDuration(context, const Duration(milliseconds: 180)),
      transitionBuilder: (w, anim) => FadeTransition(opacity: anim, child: w),
      child: child,
    );
    if (!cover) return faded;
    return ColoredBox(
      color: AircloneTheme.of(context).surfaceSunken,
      child: faded,
    );
  }
}

/// The small play sign on the picture of a video.
class VideoSign extends StatelessWidget {
  const VideoSign({super.key});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Center(
      child: Icon(
        Icons.play_circle_fill,
        semanticLabel: 'Video',
        color: Colors.white,
        size: (box.biggest.shortestSide * .3).clamp(14, 48),
        shadows: const [Shadow(color: Colors.black54, blurRadius: 4)],
      ),
    ),
  );
}
