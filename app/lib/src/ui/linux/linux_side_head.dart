import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../commands/split_commands.dart';
import '../layout_kit/sides.dart';
import '../theme/tokens.dart';
import 'linux_button.dart';
import 'linux_drag.dart' show LinuxDropLabel;
import 'linux_header.dart' show linuxTitle;
import 'linux_icons.dart';
import 'linux_item.dart' show LinuxName;
import 'linux_style.dart';

/// The name of the folder on one side of a split, bold and with the line in the
/// accent color on the side in use, and the x that closes it.
class LinuxSideHead extends ConsumerWidget {
  const LinuxSideHead({super.key, required this.pane, this.onShow});
  final int pane;

  /// Shows this side, where there is only room for one. The other then has no x:
  /// one closes what one sees.
  final VoidCallback? onShow;

  static double heightOf(BuildContext context) {
    final size = LinuxStyle.of(context).size;
    return size.input == LinuxInput.touch ? size.tab : size.listHeader;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = LinuxStyle.of(context);
    final active = ref.watch(activePaneProvider) == pane;
    final title = ref.watch(paneProvider(pane).select(linuxTitle));
    final height = heightOf(context);
    final touch = s.size.input == LinuxInput.touch;
    final name = Semantics(
      container: true,
      header: onShow == null,
      button: onShow != null,
      selected: active,
      label: 'Side ${pane + 1} of 2',
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: LinuxSizes.pathText),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: LinuxName(
            title,
            style: active
                ? s.text(size: LinuxStyle.smallSize, bold: true)
                : s.caption,
          ),
        ),
      ),
    );
    return Material(
      color: s.color.content,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              width: LinuxSizes.frame,
              color: active ? s.color.accent : s.color.groupLine,
            ),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: onShow == null
                  ? name
                  : InkWell(
                      splashFactory: NoSplash.splashFactory,
                      hoverColor: s.color.menuHover,
                      focusColor: s.color.menuHover,
                      onTap: onShow,
                      child: name,
                    ),
            ),
            if (onShow == null || active)
              LinuxButton(
                key: ValueKey('close side $pane'),
                glyph: Glyph.close,
                label: 'Close this side, $title',
                tooltip: 'Close this side',
                width: touch ? null : LinuxSizes.closeButton,
                height: touch ? null : LinuxSizes.closeButton,
                iconSize: 12,
                onPressed: () => closeSplitSide(context, ref, pane),
              ),
            const SizedBox(width: Space.x1),
          ],
        ),
      ),
    );
  }
}

/// How two sides look here.
KitSidesLook linuxSidesLook(BuildContext context) {
  final s = LinuxStyle.of(context);
  return KitSidesLook(
    heights: (
      head: LinuxSideHead.heightOf(context),
      titles: s.size.listHeader,
      row: s.size.listRow(LinuxSizes.stripIcon),
    ),
    touch: s.size.input == LinuxInput.touch,
    grip: s.size.grip,
    line: s.color.edge,
    accent: s.color.accent,
    // Over the headings of the places.
    notePadding: const EdgeInsets.symmetric(horizontal: LinuxSizes.listInset),
    note: s.body,
    noteFill: s.color.content,
    link: s.body.copyWith(color: s.color.accent),
    dropLabel: LinuxDropLabel.new,
  );
}
