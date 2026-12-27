import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import '../../state/display_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/local_locations.dart';
import '../commands/split_commands.dart';
import '../layout_kit/text_size.dart';
import '../theme/tokens.dart';
import 'explorer_form.dart';
import 'explorer_home.dart';
import 'explorer_icons.dart';
import 'explorer_nav_pane_label.dart';
import 'explorer_nav_row_button.dart';
import 'explorer_nav_row_path.dart';
import 'explorer_style.dart';

/// The folder a side shows, above it while there are two, with the x that closes
/// that side. The line under it is in the accent color for the one that commands
/// act on.
class ExplorerPaneCaption extends ConsumerWidget {
  const ExplorerPaneCaption({super.key, required this.pane, this.onShow});

  /// 0 left or on top, 1 the other.
  final int pane;

  /// Shows this side, where there is only room for one. The other then has no x:
  /// one closes what one sees.
  final VoidCallback? onShow;

  static double heightOf(BuildContext context) {
    final sizing = ExplorerSizing.of(context);
    return scaledHeight(context, sizing.touch ? sizing.button : 28);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ExplorerStyle.of(context);
    final sizing = ExplorerSizing.of(context);
    final active = ref.watch(activePaneProvider) == pane;
    final (remote, path) = ref.watch(
      paneProvider(pane).select((st) => (st.remote, st.path)),
    );
    final home = explorerHomeName(ref);
    final title = explorerNameBeside(
      (remote, path),
      ref.watch(paneProvider(1 - pane).select((st) => (st.remote, st.path))),
      home: home,
    );
    final name = explorerAddress(remote, path, home: home);
    final caption = Semantics(
      container: true,
      header: onShow == null,
      button: onShow != null,
      selected: active,
      label: onShow == null ? null : 'Side ${pane + 1} of 2',
      child: Container(
        height: heightOf(context),
        // Icon and name stand over the icons and names of the rows below.
        padding: const EdgeInsetsDirectional.only(start: 20, end: Space.x1),
        decoration: BoxDecoration(
          color: active ? s.content : s.nav,
          border: Border(
            bottom: BorderSide(
              width: 2,
              color: active ? s.c.primary : s.c.borderStrong,
            ),
          ),
        ),
        child: Row(
          children: [
            _icon(ref, s, remote, path),
            const SizedBox(width: Space.x2),
            Expanded(
              child: Tooltip(
                message: displayName(name),
                waitDuration: const Duration(milliseconds: 500),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ExplorerPlaceLabel(
                    title,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                      color: active ? s.c.text : s.c.textMuted,
                    ),
                  ),
                ),
              ),
            ),
            if (onShow == null || active)
              ExplorerChromeButton(
                key: ValueKey('close side $pane'),
                icon: FluentIcons.dismiss_12_regular,
                iconSize: 12,
                width: sizing.smallButton,
                height: sizing.touch ? null : sizing.smallButton,
                muted: !active,
                tooltip: 'Close this side',
                label: 'Close this side, $title',
                onPressed: () => closeSplitSide(context, ref, pane),
              ),
          ],
        ),
      ),
    );
    if (onShow == null) return caption;
    return InkWell(onTap: onShow, child: caption);
  }

  Widget _icon(WidgetRef ref, ExplorerStyle s, Remote? remote, String path) {
    if (remote == null) {
      return const ExplorerHomeIcon();
    }
    if (path.isNotEmpty) return const ExplorerFileIcon.folder(size: 16);
    final local = remote.isLocal
        ? ref
              .watch(userLocationsProvider)
              .followedBy(ref.watch(drivesProvider))
              .where((l) => l.remote == remote)
              .firstOrNull
        : null;
    return ExplorerPlaceIcon(remote: remote, kind: local?.kind, size: 16);
  }
}
