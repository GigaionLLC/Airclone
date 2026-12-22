import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/job.dart';
import 'package:airclone_rc/airclone_rc.dart';
import '../rclone/models/remote.dart';
import '../state/browser_controller.dart';
import '../state/cloud_placeholder.dart';
import '../state/download_settings.dart';
import '../state/engine_controller.dart';
import '../state/os_integration.dart';
import '../state/remote_features.dart';
import '../state/thumbnail_prefs.dart';
import '../state/thumbnail_service.dart';
import 'file_icon.dart';
import 'format.dart';
import 'pane_drag.dart';
import 'preview_dialog.dart';
import 'public_link_dialog.dart';
import 'size_total.dart';
import 'theme/tokens.dart';
import 'thumbnail_image.dart';
import 'paste_action.dart';

/// Whether the right-rail inspector is shown (off by default).
final inspectorVisibleProvider = StateProvider<bool>((ref) => false);

/// Right-rail details panel reflecting the ACTIVE pane's current selection:
/// a single-file detail card, a multi-select summary, or an empty/folder state.
class InspectorPanel extends ConsumerStatefulWidget {
  const InspectorPanel({super.key, this.background});

  /// Null is the color of a raised surface.
  final Color? background;

  @override
  ConsumerState<InspectorPanel> createState() => _InspectorPanelState();
}

class _InspectorPanelState extends ConsumerState<InspectorPanel> {
  int _tab = 0; // 0 = Overview, 1 = More.

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final active = ref.watch(activePaneProvider);
    final state = ref.watch(paneProvider(active));
    final sel = state.selectedEntries;

    return Container(
      decoration: BoxDecoration(
        color: widget.background ?? c.surfaceRaised,
        border: Border(left: BorderSide(color: c.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(c),
          _tabs(c),
          Expanded(child: _body(c, state, sel)),
        ],
      ),
    );
  }

  /// "DETAILS" label + close button.
  Widget _header(AircloneColors c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.x4, Space.x3, Space.x2, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'DETAILS',
              style: TextStyle(
                color: c.textFaint,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.2,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 16),
            color: c.textMuted,
            tooltip: 'Close',
            visualDensity: VisualDensity.compact,
            onPressed: () =>
                ref.read(inspectorVisibleProvider.notifier).state = false,
          ),
        ],
      ),
    );
  }

  /// Small segmented Overview / More header.
  Widget _tabs(AircloneColors c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.x4,
        Space.x1,
        Space.x4,
        Space.x2,
      ),
      child: Row(
        children: [
          _tabButton(c, 'Overview', 0),
          const SizedBox(width: Space.x2),
          _tabButton(c, 'More', 1),
        ],
      ),
    );
  }

  Widget _tabButton(AircloneColors c, String label, int index) {
    final on = _tab == index;
    return TextButton(
      onPressed: () => setState(() => _tab = index),
      style: TextButton.styleFrom(
        backgroundColor: on ? c.surfaceSunken : Colors.transparent,
        foregroundColor: on ? c.text : c.textMuted,
        minimumSize: const Size(0, 28),
        padding: const EdgeInsets.symmetric(horizontal: Space.x3),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.sm),
        ),
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
      child: Text(label),
    );
  }

  Widget _body(AircloneColors c, BrowserState state, List<RcloneFile> sel) {
    if (sel.length == 1) {
      return _tab == 0
          ? _singleOverview(c, state, sel.first)
          : _singleMore(c, state, sel.first);
    }
    if (sel.length > 1) return _multi(c, state, sel);
    return _empty(c, state);
  }

  // ── Empty / folder summary ────────────────────────────────────────────────

  Widget _empty(AircloneColors c, BrowserState state) {
    final remote = state.remote;
    if (remote == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(Space.x6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.folder_outlined, size: 40, color: c.textFaint),
              const SizedBox(height: Space.x3),
              Text(
                'Select a file to see details',
                textAlign: TextAlign.center,
                style: TextStyle(color: c.textFaint, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(Space.x4),
      children: [
        _card(c, [
          Row(
            children: [
              Icon(Icons.folder_rounded, size: 20, color: c.primary),
              const SizedBox(width: Space.x2),
              Expanded(
                child: Text(
                  remote.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.x2),
          _row(c, 'Path', state.path.isEmpty ? '/' : state.path),
          _row(c, 'Items', '${state.entries.length} items'),
        ]),
      ],
    );
  }

  // ── Single file — Overview ────────────────────────────────────────────────

  Widget _singleOverview(AircloneColors c, BrowserState state, RcloneFile f) {
    final remote = state.remote!;
    final fullPath = joinPath(state.path, f.name);
    final kindName = kindOf(f).name;
    final kindLabel = kindName.isEmpty
        ? kindName
        : '${kindName[0].toUpperCase()}${kindName.substring(1)}';
    final sub = f.size < 0 ? kindLabel : '$kindLabel · ${humanSize(f.size)}';

    return ListView(
      padding: const EdgeInsets.all(Space.x4),
      children: [
        _preview(c, state, f),
        const SizedBox(height: Space.x3),
        Text(
          f.name,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: c.text,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: Space.x1),
        Text(
          sub,
          textAlign: TextAlign.center,
          style: TextStyle(color: c.textMuted, fontSize: 12),
        ),
        const SizedBox(height: Space.x3),
        _pills(c, state, f),
        const SizedBox(height: Space.x3),
        _card(c, [
          _row(c, 'Modified', relativeTime(f.modTime)),
          _row(c, 'Path', fullPath),
          _row(c, 'Remote', remote.name),
        ]),
      ],
    );
  }

  /// The real on-disk path for [f] when it lives on a synthetic local-disk
  /// remote, else null (cloud files have no local OS path).
  String? _localOsPath(BrowserState state, RcloneFile f) {
    final remote = state.remote;
    if (remote == null || !remote.isLocal) return null;
    // Local remote fs is an absolute root ending in '/'; append the in-remote path.
    return '${remote.fs}${joinPath(state.path, f.name)}';
  }

  /// Big square thumbnail/icon preview box.
  Widget _preview(AircloneColors c, BrowserState state, RcloneFile f) {
    final remote = state.remote!;
    final client = ref.read(engineControllerProvider).client;
    final thumbsOn =
        thumbnailsOn(remote, ref.watch(thumbnailsDisabledProvider)) &&
        isThumbnailable(f) &&
        client != null &&
        // Don't hydrate an online-only cloud placeholder just to preview it.
        !wouldHydrateOnRead(remote, joinPath(state.path, f.name), entry: f);

    final placeholder = Center(
      child: Icon(iconFor(f), color: iconColorFor(f, c), size: 56),
    );

    Widget inner = placeholder;
    if (thumbsOn) {
      final ObjectRef oref = client.objectRef(
        remote.fs,
        joinPath(state.path, f.name),
      );
      inner = ThumbnailImage(
        request: ThumbRequest(
          url: oref.url,
          headers: oref.headers,
          cacheKey: thumbCacheKey(remote.fs, f.path, f.modTime, f.size, 512),
          cacheSecret: remote.name,
          size: 512,
          isVideo: isVideoThumbnailable(f),
          switchFs: remote.isLocal ? null : remote.fs,
        ),
        placeholder: placeholder,
      );
    }

    return AspectRatio(
      aspectRatio: 1,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.md),
        child: Container(color: c.surfaceSunken, child: inner),
      ),
    );
  }

  /// Quick-action pills: Preview, Download, OS interop (local), Copy link.
  Widget _pills(AircloneColors c, BrowserState state, RcloneFile f) {
    final remote = state.remote!;
    final feats = ref.watch(remoteFeaturesProvider(remote.fs));
    final canLink = feats.maybeWhen(
      data: (m) => m['PublicLink'] == true,
      orElse: () => false,
    );
    final localPath = _localOsPath(state, f);

    return Wrap(
      spacing: Space.x2,
      runSpacing: Space.x2,
      alignment: WrapAlignment.center,
      children: [
        _pill(c, Icons.visibility, 'Preview', () {
          final ctrl = ref.read(
            paneProvider(ref.read(activePaneProvider)).notifier,
          );
          final tab = ctrl.currentTab;
          showPreviewDialog(
            context,
            ref,
            remote,
            state.path,
            f,
            siblings: state.entries,
            onChanged: () => ctrl.refresh(tab: tab),
          );
        }),
        // Local files: open in the default app + reveal in the OS file manager.
        if (localPath != null) ...[
          if (!f.isDir)
            _pill(c, Icons.open_in_new, 'Open', () => _openLocal(localPath)),
          _pill(
            c,
            Icons.folder_open,
            'Show in folder',
            () => _revealLocal(localPath),
          ),
        ] else
          _pill(
            c,
            Icons.download,
            'Download',
            () => _downloadSelection(state, [f]),
          ),
        _pill(
          c,
          Icons.content_copy,
          'Copy path',
          () => _copyPath(
            localPath ?? '${remote.name}:${joinPath(state.path, f.name)}',
          ),
        ),
        if (canLink)
          _pill(c, Icons.link, 'Copy link', () => _publicLink(state, f)),
      ],
    );
  }

  Future<void> _openLocal(String osPath) async {
    final ok = await ref.read(osIntegrationProvider).openWithDefaultApp(osPath);
    if (!ok && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not open the file.')));
    }
  }

  Future<void> _revealLocal(String osPath) async {
    final ok = await ref
        .read(osIntegrationProvider)
        .revealInFileManager(osPath);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the file manager.')),
      );
    }
  }

  Future<void> _copyPath(String path) async {
    await ref.read(osIntegrationProvider).copyToClipboard(path);
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Path copied')));
    }
  }

  Widget _pill(
    AircloneColors c,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) {
    return Material(
      color: c.surfaceSunken,
      borderRadius: BorderRadius.circular(Radii.full),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.full),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.x3,
            vertical: Space.x1,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: c.textMuted),
              const SizedBox(width: Space.x1),
              Text(
                label,
                style: TextStyle(
                  color: c.text,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Single file — More ────────────────────────────────────────────────────

  Widget _singleMore(AircloneColors c, BrowserState state, RcloneFile f) {
    final remote = state.remote!;
    final feats = ref.watch(remoteFeaturesProvider(remote.fs));
    final links = feats.maybeWhen(
      data: (m) => m['PublicLink'] == true ? 'yes' : 'no',
      orElse: () => '—',
    );

    return ListView(
      padding: const EdgeInsets.all(Space.x4),
      children: [
        _card(c, [
          _row(c, 'MIME', f.mimeType.isEmpty ? '—' : f.mimeType),
          _row(c, 'Full path', joinPath(state.path, f.name)),
          _row(c, 'Remote fs', remote.fs),
          _row(c, 'Backend type', remote.type),
          _row(c, 'Public links', links),
        ]),
      ],
    );
  }

  // ── Multi-select ──────────────────────────────────────────────────────────

  Widget _multi(AircloneColors c, BrowserState state, List<RcloneFile> sel) {
    final total = SizeTotal.ofFiles(sel);
    final size = total.label;
    final missing = size == null ? null : total.missing;

    if (_tab == 1) {
      return ListView(
        padding: const EdgeInsets.all(Space.x4),
        children: [
          _card(c, [
            _row(c, 'Selected', '${sel.length} items'),
            _row(c, 'Total', size ?? 'Size unknown'),
            if (missing != null) _row(c, 'Left out', missing),
          ]),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.all(Space.x4),
      children: [
        _card(c, [
          Text(
            '${sel.length} items selected',
            style: TextStyle(
              color: c.text,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: Space.x1),
          Text(
            size == null ? 'Total size unknown' : 'Total $size',
            style: TextStyle(color: c.textMuted, fontSize: 12),
          ),
          if (missing != null)
            Text(missing, style: TextStyle(color: c.textFaint, fontSize: 11)),
          const SizedBox(height: Space.x3),
          Align(
            alignment: Alignment.centerLeft,
            child: _pill(
              c,
              Icons.download,
              'Download all',
              () => _downloadSelection(state, sel),
            ),
          ),
        ]),
      ],
    );
  }

  // ── Shared building blocks ────────────────────────────────────────────────

  Widget _card(AircloneColors c, List<Widget> children) {
    return Container(
      padding: const EdgeInsets.all(Space.x3),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  /// A label/value detail row.
  Widget _row(AircloneColors c, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.x1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: c.textFaint, fontSize: 11)),
          const SizedBox(height: 2),
          Text(
            value.isEmpty ? '—' : value,
            style: TextStyle(color: c.text, fontSize: 12),
          ),
        ],
      ),
    );
  }

  // ── Actions ───────────────────────────────────────────────────────────────

  /// Download [files] from the active pane's remote. Resolves the destination
  /// folder ONCE (saved default or a folder prompt), then copies each file.
  Future<void> _downloadSelection(
    BrowserState state,
    List<RcloneFile> files,
  ) async {
    final remote = state.remote;
    if (remote == null || files.isEmpty) return;
    final dir = await resolveDownloadDir(ref);
    if (dir == null || !mounted) return; // cancelled
    final local = Remote(
      name: 'Download',
      type: 'local',
      fs: '$dir/',
      isLocal: true,
    );
    // Conflict-aware, like every other transfer entry point: rclone overwrites
    // by default, so downloading a file you already have used to replace the
    // local copy silently.
    await transferNamesIntoFolder(
      context,
      ref,
      srcRemote: remote,
      srcParentPath: state.path,
      names: [for (final f in files) f.name],
      destRemote: local,
      destPath: '',
      type: JobType.copy,
    );
  }

  /// Open the public-link dialog (create with optional expiry · copy · revoke).
  Future<void> _publicLink(BrowserState state, RcloneFile f) async {
    final remote = state.remote;
    final client = ref.read(engineControllerProvider).client;
    if (remote == null || client == null) return;
    await showPublicLinkDialog(
      context,
      client,
      fs: remote.fs,
      remote: joinPath(state.path, f.name),
      name: f.name,
    );
  }
}
