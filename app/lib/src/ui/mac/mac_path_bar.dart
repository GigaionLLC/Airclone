import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../commands/app_commands.dart';
import '../go_to_folder_dialog.dart';
import '../layout_kit/address.dart';
import '../layout_kit/text_size.dart';
import 'mac_icons.dart';
import 'mac_style.dart';
import 'mac_toolbar.dart' show macHome;

/// Go to Folder, for `macSpec`.
///
/// Stand-in: asks in a dialog.
void macGoToFolder(CommandScope s) =>
    showGoToFolderDialog(s.context, s.ref, s.pane);

/// Where the active pane is, part by part. A press goes there.
class MacPathBar extends ConsumerWidget {
  const MacPathBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final pane = ref.watch(activePaneProvider);
    final (remote, folder) = ref.watch(
      paneProvider(pane).select((p) => (p.remote, p.openFolder)),
    );
    final parts = [
      for (final p in folder.split('/'))
        if (p.isNotEmpty) p,
    ];
    Widget part(String label, Glyph glyph, VoidCallback? onTap) => InkWell(
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: 4),
          MacIcon(glyph, size: 14 * textScaleOf(context), color: s.barText),
          const SizedBox(width: 4),
          Text(label, style: s.smallText),
          const SizedBox(width: 4),
        ],
      ),
    );
    return Container(
      height: s.size.bar,
      decoration: BoxDecoration(
        color: s.bar,
        border: Border(top: BorderSide(color: s.barLine)),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        primary: false,
        padding: const EdgeInsets.symmetric(horizontal: MacSizes.toolbarGap),
        children: [
          if (remote == null)
            part(macHome, Glyph.computer, null)
          else
            for (var i = -1; i < parts.length; i++) ...[
              if (i >= 0)
                Center(
                  child: MacIcon(
                    Glyph.chevronRight,
                    size: 10,
                    color: s.barText,
                  ),
                ),
              part(
                i < 0 ? remote.name : parts[i],
                macFolderGlyph(remote, i < 0 ? '' : parts[i]),
                () => ref
                    .read(paneProvider(pane).notifier)
                    .goTo(remote, pathAtCrumb(parts, i)),
              ),
            ],
        ],
      ),
    );
  }
}
