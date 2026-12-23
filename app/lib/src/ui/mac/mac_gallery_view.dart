import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/cloud_placeholder.dart';
import '../../state/thumbnail_rule.dart' show mobileDataProvider;
import '../commands/entry_target.dart';
import '../file_icon.dart' show FileKind, kindOf;
import '../layout_kit/item_layout.dart';
import '../preview_dialog.dart';
import '../theme/tokens.dart';
import 'mac_entries.dart';
import 'mac_icon_view.dart' show MacNamePill;
import 'mac_icons.dart';
import 'mac_item.dart';
import 'mac_style.dart';

/// The strip below the large preview, with every item of the folder.
class MacGalleryStrip extends StatelessWidget {
  const MacGalleryStrip({
    super.key,
    required this.layout,
    required this.scroll,
    required this.count,
    required this.tileAt,
  });

  final KitItemLayout layout;
  final ScrollController scroll;
  final int count;
  final Widget Function(BuildContext context, int index) tileAt;

  static double heightOf(BuildContext context) =>
      MacStyle.of(context).size.strip;

  static KitItemLayout layoutOf(BuildContext context, double width) =>
      KitItemLayout.cells(
        Size(width, heightOf(context)),
        Size(MacSizes.stripStep, heightOf(context)),
        inset: 0,
        sideways: true,
      );

  @override
  Widget build(BuildContext context) => ListView.builder(
    controller: scroll,
    scrollDirection: Axis.horizontal,
    itemExtent: layout.stride,
    itemCount: count,
    itemBuilder: tileAt,
  );
}

class MacStripTile extends StatelessWidget {
  const MacStripTile({super.key, required this.item});
  final MacItem item;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    return MacItemSemantics(
      item: item,
      child: Opacity(
        opacity: item.faded ? .5 : 1,
        child: Padding(
          padding: const EdgeInsets.only(
            top: Space.x3,
            left: Space.x1,
            right: Space.x1,
          ),
          child: Column(
            children: [
              Container(
                width: MacSizes.stripSquare,
                height: MacSizes.stripSquare,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: item.selected || item.dropTarget
                      ? s.stripSquare
                      : null,
                  borderRadius: BorderRadius.circular(MacSizes.stripRadius),
                  border: item.ringed || item.dropTarget
                      ? Border.all(color: s.accent, width: MacSizes.ring)
                      : null,
                ),
                child: MacItemArt(
                  remote: item.remote,
                  folder: item.row.parentPath,
                  file: item.file,
                  size: MacSizes.stripArt,
                ),
              ),
              const SizedBox(height: Space.x1),
              Flexible(
                child:
                    item.editor ??
                    MacNamePill(
                      item: item,
                      lines: 1,
                      height: s.size.stripPill - 2,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The large preview above the strip. It loads nothing while the keyboard runs
/// past, plays nothing by itself, and asks before a large download. What cannot
/// be previewed, folders included, has a card.
class MacBigPreview extends ConsumerStatefulWidget {
  const MacBigPreview({
    super.key,
    required this.remote,
    required this.loc,
    required this.atOnce,
  });

  final Remote remote;

  /// Null shows nothing.
  final EntryLoc? loc;

  /// It was clicked, so there is nothing to wait for.
  final bool atOnce;

  /// More than this is not loaded from a remote without being asked for.
  static const int large = 10 * 1024 * 1024;

  @override
  ConsumerState<MacBigPreview> createState() => _MacBigPreviewState();
}

class _MacBigPreviewState extends ConsumerState<MacBigPreview> {
  late EntryLoc? _shown = widget.loc;
  Timer? _wait;

  /// What the button was pressed for.
  Object? _wanted;

  /// Another version of a file is another file. A new listing alone is not.
  Object? _keyOf(EntryLoc? loc) => loc == null
      ? null
      : (widget.remote.fs, loc.path, loc.file.size, loc.file.modTime);

  @override
  void didUpdateWidget(MacBigPreview old) {
    super.didUpdateWidget(old);
    final next = widget.loc;
    if (next == null || _keyOf(next) == _keyOf(_shown) || widget.atOnce) {
      _wait?.cancel();
      _shown = next;
      return;
    }
    if (_keyOf(next) == _keyOf(old.loc) && (_wait?.isActive ?? false)) return;
    _wait?.cancel();
    _wait = Timer(MacStyle.keyWait, () {
      if (mounted) setState(() => _shown = widget.loc);
    });
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = _shown;
    if (loc == null) return const SizedBox.expand();
    final f = loc.file;
    final key = _keyOf(loc);
    final kind = kindOf(f);
    if (kind == FileKind.folder || kind == FileKind.archive) {
      return _card(context, loc);
    }
    final asked = _wanted == key;
    // Its own question comes first, for a video too.
    final away = wouldHydrateOnRead(widget.remote, loc.path, entry: f);
    if (!away && !asked) {
      final plays = isVideoPreview(f) || isAudioPreview(f);
      final mobile = !widget.remote.isLocal && ref.watch(mobileDataProvider);
      final large =
          !widget.remote.isLocal &&
          (mobile || f.size < 0 || f.size > MacBigPreview.large);
      if (plays || large) {
        return _card(
          context,
          loc,
          button: plays ? 'Play' : 'Show preview',
          onPressed: () => setState(() => _wanted = key),
        );
      }
    }
    return Padding(
      padding: const EdgeInsets.all(Space.x4),
      child: PreviewContent(
        key: ValueKey(key),
        remote: widget.remote,
        parentPath: loc.parentPath,
        file: f,
        siblings: loc.siblings,
        imageBackground: Colors.transparent,
      ),
    );
  }

  Widget _card(
    BuildContext context,
    EntryLoc loc, {
    String? button,
    VoidCallback? onPressed,
  }) {
    final s = MacStyle.of(context);
    final f = loc.file;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.x4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MacFileIcon(file: f, size: 2 * MacSizes.iconBox),
            const SizedBox(height: Space.x3),
            MacName(
              f.name,
              lines: 2,
              align: TextAlign.center,
              style: s.text(15, weight: FontWeight.w600),
            ),
            const SizedBox(height: Space.x1),
            Text(
              [
                macKind(f),
                if (!f.isDir && f.size >= 0) macSize(f),
                if (f.modTime != null) macDate(context, f.modTime, long: true),
              ].join(' \u00b7 '),
              textAlign: TextAlign.center,
              style: s.text(12, color: s.detail),
            ),
            if (button != null) ...[
              const SizedBox(height: Space.x4),
              OutlinedButton(onPressed: onPressed, child: Text(button)),
            ],
          ],
        ),
      ),
    );
  }
}
