import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/rclone_version.dart';
import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/engine_mode.dart';
import '../format.dart';
import '../layout_kit/storage.dart';
import '../size_total.dart';
import '../theme/tokens.dart';
import '../thumbnail_load_status.dart';

/// Engine state on the left, a summary of the active pane on the right.
class ShellStatusBar extends ConsumerWidget {
  const ShellStatusBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final engine = ref.watch(engineControllerProvider);
    final (color, label) = switch (engine.phase) {
      EnginePhase.ready => (
        c.success,
        'engine ok · '
            '${engine.mode == null ? '' : '${engineModeLabel(engine.mode!)} · '}'
            '${engineLabel(engine.version ?? '')}',
      ),
      EnginePhase.error => (c.error, 'engine error'),
      EnginePhase.notInstalled => (c.warning, 'engine not installed'),
      EnginePhase.needsPassword => (c.warning, 'engine needs your password'),
      EnginePhase.provisioning => (c.textFaint, 'setting up the engine…'),
      EnginePhase.idle ||
      EnginePhase.locating ||
      EnginePhase.starting => (Colors.transparent, ''),
    };

    // Active-pane summary: item count · selection · free/total space.
    final active = ref.watch(activePaneProvider);
    final st = ref.watch(paneProvider(active));
    final remote = st.remote;
    final sel = st.selectedEntries;
    final selSize = SizeTotal.ofFiles(sel).label;
    final about = remote == null
        ? null
        : ref.watch(placeStorageProvider(remote)).valueOrNull;

    final parts = <String>[
      if (remote != null)
        st.search.inSubfolders
            ? '${st.search.hits.length} matches'
            : '${st.visibleEntries.length} items',
      if (sel.isNotEmpty)
        selSize == null
            ? '${sel.length} selected'
            : '${sel.length} selected · $selSize',
      if (about?.free != null && about?.total != null)
        '${humanSize(about!.free!)} free of ${humanSize(about.total!)}',
    ];

    final chrome = AircloneTheme.chromeOf(context);
    return Container(
      height: 24,
      color: c.surfaceRaised,
      padding: const EdgeInsets.symmetric(horizontal: Space.x4),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: Space.x2),
            // In a narrow window with large text the engine gives way first.
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: c.textMuted, fontSize: 11),
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * .3),
              child: ThumbnailLoadStatus(
                style: TextStyle(color: c.textMuted, fontSize: 11),
              ),
            ),
            if (parts.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * .5),
                child: Text(
                  parts.join('   ·   '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: c.textMuted, fontSize: 11),
                ),
              ),
            // Explorer's bottom-right list/thumbnails switcher for the active pane.
            if (chrome.statusBarViewToggles && remote != null) ...[
              const SizedBox(width: Space.x3),
              _statusViewToggle(
                c,
                Icons.view_headline,
                'Details view',
                st.viewMode == ViewMode.list,
                () => ref
                    .read(paneProvider(active).notifier)
                    .setViewMode(ViewMode.list),
              ),
              const SizedBox(width: Space.x1),
              _statusViewToggle(
                c,
                Icons.grid_view,
                'Large thumbnails',
                st.viewMode == ViewMode.grid,
                () => ref
                    .read(paneProvider(active).notifier)
                    .setViewMode(ViewMode.grid),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _statusViewToggle(
    AircloneColors c,
    IconData icon,
    String tooltip,
    bool active,
    VoidCallback onTap,
  ) => Tooltip(
    message: tooltip,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.sm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        decoration: BoxDecoration(
          color: active ? c.primary.withValues(alpha: 0.15) : null,
          borderRadius: BorderRadius.circular(Radii.sm),
        ),
        child: Icon(icon, size: 13, color: active ? c.primary : c.textFaint),
      ),
    ),
  );
}
