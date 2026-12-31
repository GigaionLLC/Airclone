import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/cloud_placeholder.dart';
import '../../state/engine_controller.dart';
import '../../state/thumbnail_prefs.dart';
import '../../state/thumbnail_rule.dart';
import '../thumb_request.dart' show buildThumbRequest;
import '../file_icon.dart';
import '../folder_thumbnail.dart';
import '../format.dart';
import '../pane_drag.dart' show joinPath;
import '../theme/tokens.dart';
import '../thumbnail_image.dart';
import 'explorer_icons.dart';

/// The picture of [file] in the folder [state] shows: its thumbnail where there
/// may be one, or else its icon.
class ExplorerItemArt extends ConsumerWidget {
  const ExplorerItemArt({
    super.key,
    required this.state,
    required this.file,
    required this.size,
    this.largestIcon = double.infinity,
    this.cloudMark = true,
    this.iconOf,
  });

  final BrowserState state;
  final RcloneFile file;
  final double size;

  /// An icon stays smaller than a picture on a television.
  final double largestIcon;

  /// Mark a file whose contents are not on this device.
  final bool cloudMark;

  /// The icon at a size, for a layout with art of its own.
  final Widget Function(double size)? iconOf;

  /// Below this a picture is a smudge. The rows of Content are this small.
  static const _smallest = 32;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remote = state.remote!;
    final path = joinPath(state.path, file.name);
    final away = wouldHydrateOnRead(remote, path, entry: file);
    final prefs = ref.watch(thumbnailPrefsProvider);
    final icon = Center(
      child:
          iconOf?.call(min(size, largestIcon)) ??
          ExplorerFileIcon(file: file, size: min(size, largestIcon)),
    );
    Widget art = icon;
    if (size >= _smallest && thumbnailsOn(remote, prefs)) {
      if (file.isDir) {
        if (!away && prefs.showsFolderPictures(remote)) {
          art = FolderThumbnail(
            remote: remote,
            parentPath: state.path,
            folder: file,
            placeholder: icon,
          );
        }
      } else if (buildThumbRequest(
            state,
            ref.read(engineControllerProvider).client,
            file,
            hydrationAllowed: ref.watch(thumbnailOptInProvider),
          )
          case final request?) {
        final why = thumbRefusalText(
          ref.watch(thumbRuleProvider).refuses(request.source!),
          file.size,
        );
        art = ThumbnailImage(
          request: request,
          fit: BoxFit.scaleDown,
          extent: size,
          playSign: request.isVideo,
          placeholder: why == null ? icon : Tooltip(message: why, child: icon),
        );
      }
    }
    if (away && cloudMark) art = _marked(context, art);
    return SizedBox.square(dimension: size, child: art);
  }

  Widget _marked(BuildContext context, Widget art) {
    final c = AircloneTheme.of(context);
    final badge = size < 48 ? 10.0 : 18.0;
    return Stack(
      fit: StackFit.expand,
      children: [
        art,
        Align(
          alignment: Alignment.bottomLeft,
          child: Tooltip(
            message: 'Online only',
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(badge / 2),
              ),
              child: Icon(kOnlineOnlyIcon, size: badge, color: c.primary),
            ),
          ),
        ),
      ],
    );
  }
}

/// Why a file of [size] bytes has no thumbnail, where that needs saying.
String? thumbRefusalText(ThumbRefusal? why, int size) => switch (why) {
  ThumbRefusal.tooLarge =>
    'Too large for an automatic thumbnail (${humanSize(size)})',
  ThumbRefusal.unknownSize => 'No automatic thumbnail: its size is not known',
  ThumbRefusal.mobileData => 'No thumbnail loaded, to save mobile data',
  ThumbRefusal.off ||
  ThumbRefusal.onlineOnly ||
  ThumbRefusal.cannotDecode ||
  null => null,
};
