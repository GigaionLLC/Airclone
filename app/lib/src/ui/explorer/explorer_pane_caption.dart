import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/local_locations.dart';
import '../layout_kit/text_size.dart';
import '../theme/tokens.dart';
import 'explorer_form.dart';
import 'explorer_icons.dart';
import 'explorer_nav_pane_label.dart';
import 'explorer_nav_row_path.dart';
import 'explorer_style.dart';

/// The folder a pane shows, above it while there are two. The line under it is
/// in the accent color for the pane that commands act on.
class ExplorerPaneCaption extends ConsumerWidget {
  const ExplorerPaneCaption({super.key, required this.pane, this.onTap});

  /// 0 left, 1 right.
  final int pane;

  /// Shows this pane, where there is only room for one.
  final VoidCallback? onTap;

  static const double height = 28;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ExplorerStyle.of(context);
    final active = ref.watch(activePaneProvider) == pane;
    final (remote, path) = ref.watch(
      paneProvider(pane).select((st) => (st.remote, st.path)),
    );
    final title = explorerNameBeside((
      remote,
      path,
    ), ref.watch(paneProvider(1 - pane).select((st) => (st.remote, st.path))));
    final caption = Semantics(
      container: true,
      header: onTap == null,
      button: onTap != null,
      selected: active,
      child: Container(
        height: scaledHeight(
          context,
          onTap == null ? height : ExplorerSizing.of(context).button,
        ),
        // Icon and name stand over the icons and names of the rows below.
        padding: const EdgeInsets.only(left: 20, right: Space.x3),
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
                message: explorerAddress(remote, path),
                waitDuration: const Duration(milliseconds: 500),
                child: Align(
                  alignment: Alignment.centerLeft,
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
          ],
        ),
      ),
    );
    if (onTap == null) return caption;
    return InkWell(onTap: onTap, child: caption);
  }

  Widget _icon(WidgetRef ref, ExplorerStyle s, Remote? remote, String path) {
    if (remote == null) {
      return Icon(FluentIcons.desktop_16_regular, size: 16, color: s.c.primary);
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
