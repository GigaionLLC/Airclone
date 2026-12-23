import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/thumbnail_rule.dart';
import '../commands/entry_target.dart';
import '../format.dart';
import '../preview_dialog.dart';
import '../theme/tokens.dart';
import 'mac_icons.dart';
import 'mac_item.dart';
import 'mac_style.dart';

/// More than this is only loaded when asked for.
const int kMacLoadsUnasked = 10 * 1024 * 1024;

/// What is in a file, or its icon where there is nothing to look at: for Quick
/// Look and for the preview pane.
///
/// It loads once the selection has rested on the file, so that holding an arrow
/// key loads the last one only. Each file has a widget of its own: what comes in
/// late for the one before goes nowhere.
class MacLook extends StatelessWidget {
  const MacLook({
    super.key,
    required this.remote,
    required this.entry,
    this.asked = false,
    this.plays = false,
    this.background,
  });

  final Remote remote;
  final EntryLoc entry;

  /// The user asked for this very file: no wait, and no question about its size.
  final bool asked;

  /// Films and songs start by themselves.
  final bool plays;
  final Color? background;

  @override
  Widget build(BuildContext context) => _Look(
    key: ValueKey((remote.fs, entry.path, entry.file.size, entry.file.modTime)),
    this,
  );
}

class _Look extends ConsumerStatefulWidget {
  const _Look(this.of, {super.key});
  final MacLook of;

  @override
  ConsumerState<_Look> createState() => _LookState();
}

class _LookState extends ConsumerState<_Look> {
  late bool _rested = widget.of.asked;
  late bool _asked = widget.of.asked;
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    if (_rested) return;
    _wait = Timer(MacStyle.keyWait, () => setState(() => _rested = true));
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.of.entry;
    final file = entry.file;
    final remote = widget.of.remote;
    if (file.isDir || !hasPreview(file)) return _art();
    final media = isAudioPreview(file) || isVideoPreview(file);
    if (!_asked && media && !widget.of.plays) {
      return _art(ask: 'Play', glyph: Glyph.play);
    }
    // From a disk nothing is downloaded, and a film comes in parts.
    if (!_asked && !media && !remote.isLocal) {
      final saving = ref.watch(thumbRuleProvider.select((r) => r.saving));
      if (saving || file.size < 0 || file.size > kMacLoadsUnasked) {
        final size = file.size < 0 ? '' : ' (${humanSize(file.size)})';
        return _art(ask: 'Load Preview$size', glyph: Glyph.download);
      }
    }
    if (!_rested) return _art();
    return PreviewContent(
      remote: remote,
      parentPath: entry.parentPath,
      file: file,
      siblings: entry.siblings,
      imageBackground: widget.of.background ?? Colors.transparent,
    );
  }

  /// The picture of the file, and what to press to see what is in it.
  Widget _art({String? ask, Glyph? glyph}) => LayoutBuilder(
    builder: (context, box) {
      final s = MacStyle.of(context);
      final button = ask == null ? 0.0 : s.size.capsule + Space.x3;
      final most = [
        box.maxWidth - Space.x4,
        box.maxHeight - button - Space.x4,
        MacSizes.lookIcon * 2,
      ].reduce(min);
      final size = max(most, 0.0);
      final icon = min(size, MacSizes.lookIcon);
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: SizedBox.square(
                dimension: size,
                child: _rested
                    ? MacItemArt(
                        remote: widget.of.remote,
                        folder: widget.of.entry.parentPath,
                        file: widget.of.entry.file,
                        size: size,
                        largestIcon: icon,
                      )
                    : Center(
                        child: MacFileIcon(
                          file: widget.of.entry.file,
                          size: icon,
                        ),
                      ),
              ),
            ),
            if (ask != null) ...[
              const SizedBox(height: Space.x3),
              SizedBox(
                height: s.size.capsule,
                child: OutlinedButton.icon(
                  onPressed: () => setState(() {
                    _wait?.cancel();
                    _rested = _asked = true;
                  }),
                  icon: MacIcon(glyph!, size: MacSizes.menuIcon),
                  label: Text(ask, maxLines: 1),
                ),
              ),
            ],
          ],
        ),
      );
    },
  );
}
