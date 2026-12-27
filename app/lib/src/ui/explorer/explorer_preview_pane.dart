import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/cloud_placeholder.dart';
import '../../state/layout_options.dart';
import '../../state/thumbnail_prefs.dart' show isOnThisMachine;
import '../../state/thumbnail_rule.dart' show mobileDataProvider;
import '../commands/entry_target.dart';
import '../commands/side_panes.dart';
import '../format.dart';
import '../layout_kit/home_pick.dart';
import '../layout_kit/text_size.dart';
import '../preview_dialog.dart';
import '../quick_look.dart' show quickLooksOpenedProvider;
import '../theme/tokens.dart';
import 'explorer_details_pane.dart';
import 'explorer_menu_commands.dart';
import 'explorer_nav_row_button.dart';
import 'explorer_style.dart';

/// The largest file on a remote the preview pane loads without asking. The pane
/// loads because somebody walked past a file, not because they opened it.
const int kMaxAutoPreviewBytes = 10 * 1024 * 1024;

/// How long a file has to stay selected before it is loaded, so that going
/// through a folder with the arrow keys loads nothing.
const Duration kPreviewPaneDelay = Duration(milliseconds: 300);

/// The selected file itself, beside the files, in the place of the details.
class ExplorerPreviewPane extends ConsumerWidget {
  const ExplorerPreviewPane({super.key, required this.width});
  final double width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pane = ref.watch(activePaneProvider);
    ref
      ..watch(paneProvider(pane))
      ..watch(homePickedProvider(pane));
    final style = ExplorerStyle.of(context);
    final scope = explorerScope(context, ref);
    final one = scope.oneFile;
    final remote = scope.remote;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Preview',
      child: SizedBox(
        width: width,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: style.content,
            border: Border(left: BorderSide(color: style.c.border)),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                left: 1,
                top: 40,
                child: switch (one) {
                  final one? when remote != null && canPreview(one.file) =>
                    _FilePreview(
                      // Another file is another widget. That drops whatever the
                      // one before was loading or playing.
                      key: ValueKey((
                        remote.fs,
                        one.path,
                        one.file.size,
                        one.file.modTime,
                      )),
                      remote: remote,
                      entry: one,
                    ),
                  _ => _Says(
                    scope.groups.isEmpty && scope.place == null
                        ? 'Select a file to preview.'
                        : 'No preview available.',
                  ),
                },
              ),
              Positioned(
                top: Space.x2 - 2,
                right: Space.x2,
                child: ExplorerChromeButton(
                  icon: FluentIcons.dismiss_16_regular,
                  tooltip: 'Close preview',
                  width: 28,
                  height: 28,
                  onPressed: () => ref
                      .read(sidePanesProvider.notifier)
                      .show(SidePane.preview, false),
                ),
              ),
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                child: ExplorerDetailsEdge(
                  width: width,
                  label: 'Resize preview pane',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One file. It waits a moment, asks when loading it costs something, and shows
/// it. Sound and video wait for Play.
class _FilePreview extends ConsumerStatefulWidget {
  const _FilePreview({super.key, required this.remote, required this.entry});
  final Remote remote;
  final EntryLoc entry;

  @override
  ConsumerState<_FilePreview> createState() => _FilePreviewState();
}

class _FilePreviewState extends ConsumerState<_FilePreview> {
  late final Timer _wait = Timer(kPreviewPaneDelay, _decide);

  /// Null until it is known whether to ask.
  ({String? cost, bool ask})? _plan;
  bool _agreed = false;

  RcloneFile get _file => widget.entry.file;
  late final bool _plays = playsInPreview(_file);

  @override
  void initState() {
    super.initState();
    _wait;
  }

  @override
  void dispose() {
    _wait.cancel();
    super.dispose();
  }

  Future<void> _decide() async {
    String? cost;
    if (!isOnThisMachine(widget.remote)) {
      await ref.read(mobileDataProvider.notifier).check();
      if (!mounted) return;
      if (_file.size < 0) {
        cost = 'Preview downloads this file. Its size is not known.';
      } else if (_file.size > kMaxAutoPreviewBytes ||
          ref.read(mobileDataProvider)) {
        cost = 'Preview downloads ${humanSize(_file.size)}.';
      }
    }
    // A file that is only online has a question of its own, which says more.
    final asksItself = wouldHydrateOnRead(
      widget.remote,
      widget.entry.path,
      entry: _file,
    );
    setState(
      () => _plan = (cost: cost, ask: !asksItself && (cost != null || _plays)),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Quick Look plays the same file. Afterwards this one waits for Play again.
    ref.listen(quickLooksOpenedProvider, (_, _) {
      if (_plan case final plan? when _plays) {
        setState(() {
          _plan = (cost: plan.cost, ask: true);
          _agreed = false;
        });
      }
    });
    final plan = _plan;
    if (plan == null) return const SizedBox.expand();
    if (plan.ask && !_agreed) {
      return _Says(
        plan.cost,
        title: displayName(shownName(_file, ref.watch(layoutOptionsProvider))),
        action: _plays ? 'Play' : 'Show preview',
        icon: _plays ? FluentIcons.play_16_filled : null,
        onAction: () => setState(() => _agreed = true),
      );
    }
    return PreviewContent(
      remote: widget.remote,
      parentPath: widget.entry.parentPath,
      file: _file,
      siblings: widget.entry.siblings.isEmpty ? null : widget.entry.siblings,
      passing: true,
    );
  }
}

/// A line in the middle of the pane, and what can be done about it.
class _Says extends StatelessWidget {
  const _Says(this.text, {this.title, this.action, this.icon, this.onAction});
  final String? text;
  final String? title;
  final String? action;
  final IconData? icon;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    final style = barButtonText(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.x4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (title case final title?)
              Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: style.copyWith(
                  color: s.c.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
            if (title != null && text != null) const SizedBox(height: Space.x2),
            if (text case final text?)
              Text(
                text,
                textAlign: TextAlign.center,
                style: style.copyWith(color: s.c.textMuted),
              ),
            if (action case final action?) ...[
              const SizedBox(height: Space.x4),
              FilledButton.icon(
                onPressed: onAction,
                icon: icon == null ? null : Icon(icon, size: 16),
                label: Text(action),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
