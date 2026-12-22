import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:airclone_rc/airclone_rc.dart';
import '../rclone/models/remote.dart';
import '../state/folder_preview.dart';
import '../state/thumbnail_prefs.dart';
import '../state/thumbnail_queue.dart';
import '../state/thumbnail_reload.dart';
import 'explorer/explorer_icons.dart';
import 'theme/motion.dart';

/// A tile that shows a folder with a picture in it, the first of its images,
/// falling back to [placeholder] (a folder icon) while loading or when the folder
/// contains no thumbnailable images.
///
/// A cover from the cache shows at once. The folder is only listed when there is
/// none, or when it is due for a check: see [FolderPreviewService].
class FolderThumbnail extends ConsumerStatefulWidget {
  const FolderThumbnail({
    super.key,
    required this.remote,
    required this.parentPath,
    required this.folder,
    required this.placeholder,
  });

  final Remote remote;
  final String parentPath;
  final RcloneFile folder;
  final Widget placeholder;

  FolderCoverRequest get _request => FolderCoverRequest(
    remote: remote,
    path: parentPath.isEmpty ? folder.name : '$parentPath/${folder.name}',
    modTime: folder.modTime,
  );

  @override
  ConsumerState<FolderThumbnail> createState() => _FolderThumbnailState();
}

class _FolderThumbnailState extends ConsumerState<FolderThumbnail> {
  Uint8List? _bytes;

  /// The remote went silent; it is asked again when the user refreshes.
  bool _gaveUp = false;
  int _reloadTick = 0;

  /// Bumped on every [_load], so an answer for a folder this tile no longer
  /// shows is thrown away.
  int _gen = 0;

  /// This tile's place in the line, released when it scrolls away.
  ThumbWant? _want;

  @override
  void initState() {
    super.initState();
    _reloadTick = ref.read(thumbnailReloadProvider).tick;
    _load();
  }

  @override
  void dispose() {
    _want?.release();
    super.dispose();
  }

  @override
  void didUpdateWidget(FolderThumbnail old) {
    super.didUpdateWidget(old);
    final before = old._request;
    final now = widget._request;
    if (before.place != now.place) {
      // The grid reused this tile for another folder.
      _bytes = null;
      _load();
    } else if (before.modTime != now.modTime) {
      // Same folder, changed: the old cover stays up until the new one is in.
      _load();
    }
  }

  /// [force] draws the cover from scratch. [recheck] lists the folder even if the
  /// cover was checked a moment ago.
  Future<void> _load({bool force = false, bool recheck = false}) async {
    final gen = ++_gen;
    final req = widget._request;
    final service = ref.read(folderPreviewServiceProvider);
    _want?.release();
    final want = _want = ref.read(thumbQueueProvider).want();
    try {
      final known = force ? null : await service.cached(req, want: want);
      if (!mounted || gen != _gen) return;
      if (known != null) {
        _show(known);
        if (!recheck && !service.isStale(req, known)) return;
      }
      final fresh = await service.refresh(
        req,
        known: known,
        force: force,
        want: want,
      );
      if (fresh != null && mounted && gen == _gen) _show(fresh);
      if (gen == _gen) _gaveUp = service.gaveUpOn(req);
    } catch (_) {
      // Keep what is showing on any failure.
    }
  }

  void _show(FolderCover cover) {
    if (!identical(cover.png, _bytes)) setState(() => _bytes = cover.png);
  }

  /// React to the app-wide reload and rebuild actions, as file tiles do: a
  /// reload retries tiles without a picture, also those of folders that had no
  /// images at the last check; a rebuild redraws every one.
  void _onReload(ThumbnailReloadSignal sig) {
    if (sig.tick == _reloadTick) return;
    _reloadTick = sig.tick;
    if (!sig.isFor(thumbPlaceOf(widget.remote))) return;
    if (!sig.force && _bytes != null) return;
    if (sig.failedOnly && !_gaveUp) return;
    if (_bytes != null) setState(() => _bytes = null);
    _load(force: sig.force, recheck: true);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ThumbnailReloadSignal>(
      thumbnailReloadProvider,
      (_, next) => _onReload(next),
    );
    final bytes = _bytes;
    return AnimatedSwitcher(
      // A new folder gets a new switcher, or the old folder's picture would stay
      // up, fading out, under the new folder's name.
      key: ValueKey(widget._request.place),
      duration: motionDuration(context, const Duration(milliseconds: 180)),
      transitionBuilder: (child, animation) =>
          FadeTransition(opacity: animation, child: child),
      child: bytes == null
          ? KeyedSubtree(
              key: const ValueKey('placeholder'),
              child: widget.placeholder,
            )
          : FolderPicture(
              key: const ValueKey('preview'),
              image: Image.memory(
                bytes,
                fit: BoxFit.scaleDown,
                gaplessPlayback: true,
              ),
            ),
    );
  }
}
