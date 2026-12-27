/// What goes along with the pointer while files are dragged.
library;

import '../../state/display_name.dart';
import 'package:flutter/material.dart';

import '../layout_kit/drag.dart';
import '../overflow_name.dart';
import '../pane_drag.dart';
import 'linux_icons.dart';
import 'linux_style.dart';

class LinuxDragPicture extends StatelessWidget {
  const LinuxDragPicture(this.data, {super.key});
  final PaneDragData data;

  @override
  Widget build(BuildContext context) => KitDragPicture(
    count: data.count,
    icon: LinuxFileIcon(file: data.files.first, size: 44),
    badge: LinuxStyle.of(context).color.accentButton,
    badgeText: Colors.white,
    badgeRadius: LinuxSizes.radius,
  );
}

/// What letting go would do and where, with a ring that fills while the files are
/// held over a folder of a remote, which then opens.
class LinuxDropLabel extends StatelessWidget {
  const LinuxDropLabel(this.target, {super.key, this.opensIn});
  final KitDropTarget target;
  final Duration? opensIn;

  @override
  Widget build(BuildContext context) => LinuxDragLabel(
    glyph: target.moves ? Glyph.moveTo : Glyph.copyTo,
    text: displayName(target.label),
    ring: opensIn == null
        ? null
        : TweenAnimationBuilder<double>(
            key: ValueKey(target.path),
            tween: Tween(begin: 0, end: 1),
            duration: opensIn!,
            builder: (context, done, _) => CircularProgressIndicator(
              value: done,
              strokeWidth: 2,
              color: LinuxStyle.of(context).color.accent,
            ),
          ),
  );
}

/// The label at the pointer. A [ring] stands in the place of [glyph].
class LinuxDragLabel extends StatelessWidget {
  const LinuxDragLabel({
    super.key,
    required this.glyph,
    required this.text,
    this.sentence = false,
    this.ring,
  });
  final Glyph glyph;
  final String text;

  /// Not a name: its lines end between words.
  final bool sentence;
  final Widget? ring;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: LinuxSizes.radius,
        vertical: LinuxSizes.tabGap,
      ),
      decoration: BoxDecoration(
        color: s.color.menu,
        border: Border.all(color: s.lines ? s.color.text : s.color.menuLine),
        borderRadius: BorderRadius.circular(LinuxSizes.radius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: LinuxSizes.stripIcon,
            child: ring ?? LinuxIcon(glyph),
          ),
          const SizedBox(width: LinuxSizes.tabInset),
          Flexible(
            child: sentence
                ? Text(displayText(text), style: s.body)
                : OverflowName(text, style: s.body),
          ),
        ],
      ),
    );
  }
}
