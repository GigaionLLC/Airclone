import 'checksum_dialog.dart';
import 'public_link_dialog.dart';
import 'file_op_dialogs.dart';
import '../state/display_name.dart';
import '../state/file_ops.dart';
import 'delete_action.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:airclone_rc/airclone_rc.dart';
import '../rclone/models/remote.dart';
import '../state/android_native.dart' show androidIsTelevision;
import '../state/app_layout.dart';
import '../state/engine_controller.dart';
import '../state/look_preview.dart';
import '../state/open_external.dart';
import 'op_failure.dart';
import 'open_external_action.dart';
import 'popout_image_app.dart';
import 'popout_image_args.dart';
import 'preview_dialog.dart';
import 'theme/motion.dart';
import 'theme/tokens.dart';
import 'touch.dart' show textEditingHasFocus;
import 'tv.dart' show tvOverscan;
import '../state/mime_types.dart';

/// Changes each time Quick Look opens, so that what plays beside the files can
/// stop: the same film would sound twice.
final quickLooksOpenedProvider = StateProvider<int>((_) => 0);

/// Opens an immersive Quick Look overlay over [entries] (a listing within
/// [parentPath] of [remote]), starting near [startIndex]. Only files are shown;
/// folders are skipped. Reuses [PreviewContent] for the body.
///
/// Two shapes, chosen by platform:
///
///  * **Desktop** — fills the window on a dimmed barrier, with chevrons and
///    keyboard navigation (Left/Right to move, Space/Esc to close). A thin
///    margin keeps it reading as an overlay ON the app. It was previously a
///    card capped at 1100px, which stayed the same small size however large the
///    window or monitor got.
///  * **Touch (Android/iOS)** — EDGE-TO-EDGE fullscreen on opaque black, system
///    bars hidden, swipe between items, tap to hide the chrome. This is what a
///    phone photo/video viewer is expected to look like; the desktop card
///    letterboxed inside a phone screen was the old behaviour.
///
/// Returns without showing anything when the listing has no files.
Future<void> showQuickLook(
  BuildContext context,
  Remote remote,
  String parentPath,
  List<RcloneFile> entries,
  int startIndex, {

  /// Called when something in here CHANGED the folder — a delete, today. The
  /// pane cannot see an edit made inside an overlay, and a pop result would be
  /// lost when the barrier is tapped, so this fires the moment it happens.
  VoidCallback? onChanged,

  /// Told each time another file comes on screen, not about the first. Null once
  /// the last one was deleted.
  ValueChanged<RcloneFile?>? onShows,

  /// The folder's FULL listing, when [entries] is a filtered view of it. A
  /// video finds its subtitle files here, and a filter for `mkv` must not hide
  /// the `.srt` beside it. Defaults to [entries].
  List<RcloneFile>? allSiblings,
  bool parentIncomplete = false,
}) {
  final files = entries.where((e) => !e.isDir).toList();
  if (files.isEmpty) return Future<void>.value();

  // Map the original entries index to the nearest files index: if the start
  // entry is a file, find it; otherwise pick the first file at/after it.
  var initial = 0;
  final clamped = startIndex.clamp(0, entries.length - 1);
  for (var i = clamped; i < entries.length; i++) {
    if (!entries[i].isDir) {
      initial = files.indexOf(entries[i]);
      break;
    }
  }
  if (initial < 0) initial = 0;

  // Resolved HERE (not in the state) so the barrier can be fully opaque for the
  // fullscreen variant — a translucent barrier would show the browser through it.
  final fullscreen = switch (Theme.of(context).platform) {
    TargetPlatform.android || TargetPlatform.iOS => true,
    _ => false,
  };

  ProviderScope.containerOf(
    context,
    listen: false,
  ).read(quickLooksOpenedProvider.notifier).state++;
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: !fullscreen,
    barrierLabel: 'Quick Look',
    // Desktop is nearly opaque, not the old 0.82. Now that the overlay fills
    // the window its header sits directly over the app's own toolbar, and at
    // 0.82 those icons showed through and competed with the preview's controls.
    // Still short of full black so it reads as an overlay ON the app.
    barrierColor: fullscreen
        ? Colors.black
        : Colors.black.withValues(alpha: 0.94),
    transitionDuration: motionDuration(
      context,
      const Duration(milliseconds: 180),
    ),
    pageBuilder: (ctx, anim, _) => Padding(
      // Below a title bar that Airclone draws itself.
      padding: EdgeInsets.only(
        top: fullscreen ? 0 : MediaQuery.paddingOf(ctx).top,
      ),
      child: _QuickLook(
        remote: remote,
        parentPath: parentPath,
        files: files,
        initialIndex: initial,
        fullscreen: fullscreen,
        onChanged: onChanged,
        onShows: onShows,
        allSiblings: allSiblings ?? entries,
        parentIncomplete: parentIncomplete,
      ),
    ),
    transitionBuilder: (ctx, anim, _, child) => FadeTransition(
      opacity: anim,
      child: fullscreen
          // No scale-in when it fills the screen — a growing fullscreen page
          // reads as a glitch rather than a transition.
          ? child
          : ScaleTransition(
              scale: Tween(begin: 0.96, end: 1.0).animate(
                CurvedAnimation(parent: anim, curve: Curves.easeOutCubic),
              ),
              child: child,
            ),
    ),
  );
}

/// The index in [files] of the nearest entry of the same KIND as `files[from]`,
/// in [direction] (−1 back, +1 forward), or null when there is none.
///
/// A media player's previous/next must walk its own kind. A folder of songs
/// usually holds a `cover.jpg`, and often a `.cue` or a `.log` as well, so
/// "next track" landing on one of those is not a next track. On a phone that is
/// a shrug — a swipe moves on again. On a television those two keys are the
/// only way through a folder, which is how an album stops being playable.
///
/// Non-media entries keep the plain neighbour: a swipe and the arrow keys move
/// the pager exactly one page, and always have.
///
/// A top-level function, and public, because it is the whole decision: the
/// widget that calls it needs a running engine and a remote, and this needs
/// neither, so it can be pinned by a test instead of by a television.
int? sameKindNeighbour(List<RcloneFile> files, int from, int direction) {
  if (from < 0 || from >= files.length) return null;
  final file = files[from];
  final bool Function(RcloneFile) sameKind;
  if (isAudioPreview(file)) {
    sameKind = isAudioPreview;
  } else if (isVideoPreview(file)) {
    sameKind = isVideoPreview;
  } else {
    final next = from + direction;
    return next >= 0 && next < files.length ? next : null;
  }
  for (var i = from + direction; i >= 0 && i < files.length; i += direction) {
    if (sameKind(files[i])) return i;
  }
  return null;
}

/// The overlay body. A [ConsumerStatefulWidget] so it can read the engine client
/// for the desktop "Pop out" action and for handing a file to another app.
class _QuickLook extends ConsumerStatefulWidget {
  const _QuickLook({
    required this.remote,
    required this.parentPath,
    required this.files,
    required this.initialIndex,
    required this.fullscreen,
    this.onChanged,
    this.onShows,
    required this.allSiblings,
    this.parentIncomplete = false,
  });

  final Remote remote;
  final String parentPath;
  final List<RcloneFile> files;
  final int initialIndex;

  /// Touch platforms: render edge-to-edge with the system bars hidden.
  final bool fullscreen;

  /// See showQuickLook.
  final VoidCallback? onChanged;

  /// See showQuickLook.
  final ValueChanged<RcloneFile?>? onShows;

  /// See showQuickLook. Only read for sidecar subtitles.
  final List<RcloneFile> allSiblings;

  /// The parent folder was only partly listed; the counter says loaded.
  final bool parentIncomplete;

  @override
  ConsumerState<_QuickLook> createState() => _QuickLookState();
}

class _QuickLookState extends ConsumerState<_QuickLook> {
  late int _i = widget.initialIndex;

  /// The files still on screen. A copy of `_files`, because Quick Look can
  /// now DELETE one and the list has to shrink under the pager without closing
  /// the overlay — issue #4 asked for delete first, and deleting by leaving the
  /// preview to go and find the file in the list is the thing it was asking to
  /// avoid.
  late final List<RcloneFile> _files = [...widget.files];

  /// The file's path within its remote, which most operations want.
  String get _currentPath => widget.parentPath.isEmpty
      ? _files[_i].name
      : '${widget.parentPath}/${_files[_i].name}';

  /// A shareable link, for backends that can mint one.
  ///
  /// Offered from the preview because that is where somebody decides a file is
  /// the one they want to send — the alternative is closing the preview to find
  /// the same file in the list and right-click it.
  Future<void> _publicLink() async {
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return;
    await showPublicLinkDialog(
      context,
      client,
      fs: widget.remote.fs,
      remote: _currentPath,
      name: _files[_i].name,
    );
  }

  /// Checksums for the file on screen.
  ///
  /// Hash types are narrowed for a LOCAL remote for the reason the browser
  /// gives: a local file is hashed by READING it, and the unrestricted call
  /// computes about thirteen of them over the whole file.
  Future<void> _checksums() async {
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return;
    await showChecksumDialog(
      context,
      client,
      remoteInfo: widget.remote,
      fs: widget.remote.fs,
      remote: _currentPath,
      name: _files[_i].name,
      entry: _files[_i],
      hashTypes: widget.remote.isLocal ? localHashTypes : null,
    );
  }

  /// Renames the file on screen, then keeps showing it under its new name.
  ///
  /// The rename dialog is given the CURRENT sibling names so it can refuse a
  /// collision before the engine does — the same set the file list passes, minus
  /// this file itself.
  ///
  /// The entry is replaced in place rather than the overlay closing: a rename is
  /// not a reason to lose your place in a folder you are working through.
  Future<void> _renameCurrent() async {
    final file = _files[_i];
    final name = await showRenameDialog(
      context,
      file.name,
      taken: {
        for (final f in _files)
          if (f.name != file.name) f.name,
      },
    );
    if (name == null || name == file.name || !mounted) return;
    final path = widget.parentPath.isEmpty
        ? file.name
        : '${widget.parentPath}/${file.name}';
    try {
      await ref
          .read(fileOpsProvider)
          .rename(
            widget.remote,
            path,
            name,
            isDir: file.isDir,
            recordUndo: true,
            folderPartial: widget.parentIncomplete,
          );
    } catch (e) {
      if (!mounted) return;
      await showOpFailed(
        context,
        "Couldn't rename ${displayName(file.name)}: ${failureReason(e)}",
      );
      return;
    }
    // Before the mounted check: the folder changed even if this was closed.
    widget.onChanged?.call();
    if (!mounted) return;
    // The user may have moved on while it ran, so the file to relabel is not
    // necessarily the one on screen now.
    final at = _files.indexWhere((f) => identical(f, file));
    if (at < 0) return;
    setState(() {
      _files[at] = RcloneFile(
        name: name,
        path: widget.parentPath.isEmpty ? name : '${widget.parentPath}/$name',
        isDir: file.isDir,
        size: file.size,
        mimeType: mimeTypeOf(file),
        modTime: file.modTime,
      );
    });
    if (at == _i) widget.onShows?.call(_files[_i]);
  }

  /// Copies the file's full `remote:path` to the clipboard — the string you
  /// paste into the console, a script, or a message to somebody else.
  Future<void> _copyPath() async {
    final file = _files[_i];
    final within = widget.parentPath.isEmpty
        ? file.name
        : '${widget.parentPath}/${file.name}';
    await Clipboard.setData(ClipboardData(text: '${widget.remote.fs}$within'));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Path copied.')));
  }

  /// Deletes the file on screen.
  ///
  /// Destructive, so it goes through the same [confirmAndDelete] the browser
  /// uses rather than a bespoke prompt — one rule for what goes to the bin and
  /// one wording for what does not, and rule 4 is not satisfied by an icon that
  /// looks dangerous.
  ///
  /// On success the overlay STAYS OPEN and moves to the next file, which is what
  /// makes this worth having: culling a folder of photos is one keystroke per
  /// file instead of preview, close, find, delete, reopen. It closes only when
  /// the last one is gone.
  Future<void> _deleteCurrent({bool forGood = false}) async {
    if (_deleting) return;
    final file = _files[_i];
    _deleting = true;
    try {
      final result = await confirmAndDelete(
        context,
        ref,
        widget.remote,
        [(parentPath: widget.parentPath, file: file)],
        // [_files] shrinks with every delete in here; the pane's listing does
        // not.
        listing: (_) => _files,
        forGood: forGood,
        sayProblem: (problem) async {
          if (mounted) await showOpFailed(context, problem);
        },
      );
      if (!result.ran || result.failed > 0) return;
    } finally {
      _deleting = false;
    }
    // Before the mounted check: the folder changed even if this was closed.
    widget.onChanged?.call();
    if (!mounted) return;
    // The user may have moved on while it ran, so the file to drop is not
    // necessarily the one on screen now.
    final at = _files.indexWhere((f) => identical(f, file));
    if (at < 0) return;
    if (_files.length == 1) {
      widget.onShows?.call(null);
      // Nothing left to show, so close - this overlay and nothing else: it may
      // be closing already, or have a dialog on top of it.
      final route = ModalRoute.of(context);
      if (route == null || !route.isActive) return;
      route.isCurrent
          ? Navigator.of(context).pop()
          : Navigator.of(context).removeRoute(route);
      return;
    }
    final before = at < _i;
    setState(() {
      _files.removeAt(at);
      // Step back when a file before this one went, or at the end of the list;
      // otherwise the index already points at what was the next file.
      if (before || _i >= _files.length) _i--;
    });
    if (before && _pager.hasClients) _pager.jumpToPage(_i);
    widget.onShows?.call(_files[_i]);
  }

  /// A delete is running. A second one would ask about a file already going.
  bool _deleting = false;

  late final PageController _pager = PageController(
    initialPage: widget.initialIndex,
  );

  /// Fullscreen only: whether the top bar and hint are showing.
  bool _chrome = true;

  /// Fullscreen only: the page, for keys. It fills the screen, so a television
  /// draws no ring around it. A film and a song have their own keys there.
  final _surface = FocusNode(debugLabel: 'preview', skipTraversal: true);
  final _bar = FocusNode(
    debugLabel: 'preview bar',
    canRequestFocus: false,
    skipTraversal: true,
  );

  /// What scrolls each text, by the file itself: two can have one name.
  final _scrolls = Map<RcloneFile, ScrollController>.identity();

  static bool _isMedia(RcloneFile f) => isAudioPreview(f) || isVideoPreview(f);

  /// A page to read, which has to begin below the bar. The others fill the
  /// screen and have the bar over them.
  static bool _isDocument(RcloneFile f) => !_isMedia(f) && !isImagePreview(f);

  @override
  void initState() {
    super.initState();
    if (widget.fullscreen) {
      // Sticky so an accidental edge swipe doesn't leave the bars stuck on.
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
  }

  @override
  void dispose() {
    if (widget.fullscreen) {
      // Back to the app's normal chrome. Must happen even if the route is
      // popped by the OS back gesture rather than our close button.
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    _pager.dispose();
    _surface.dispose();
    _bar.dispose();
    for (final s in _scrolls.values) {
      s.dispose();
    }
    super.dispose();
  }

  /// Move by [delta] pages. The [PageView] owns touch swipes directly; this is
  /// the path for the keyboard arrows and the on-screen chevrons (desktop),
  /// animating so it feels the same as a swipe.
  void _go(int delta) {
    final next = (_i + delta).clamp(0, _files.length - 1);
    if (next != _i) {
      _pager.glideToPage(
        context,
        next,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight) {
      _go(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _go(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.space) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _turned(int page) {
    setState(() {
      _i = page;
      _chrome = true;
    });
    widget.onShows?.call(_files[page]);
    if (!widget.fullscreen || _isMedia(_files[page])) return;
    // A film left behind takes the focus with it when it goes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_bar.hasFocus) _surface.requestFocus();
    });
  }

  static final _pageKeys = {
    LogicalKeyboardKey.pageDown: 1,
    LogicalKeyboardKey.channelDown: 1,
    LogicalKeyboardKey.pageUp: -1,
    LogicalKeyboardKey.channelUp: -1,
  };

  /// Keys on the fullscreen shape: a remote, or a keyboard on a tablet. Left and
  /// Right go through the files, Up and Down through a text; Up from its start
  /// goes to the bar, and Down comes back.
  KeyEventResult _onTouchKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || _isMedia(_files[_i])) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final track = key == LogicalKeyboardKey.mediaTrackNext
        ? 1
        : key == LogicalKeyboardKey.mediaTrackPrevious
        ? -1
        : 0;
    if (track != 0) {
      if (event is KeyDownEvent) _go(track);
      return KeyEventResult.handled;
    }
    if (_bar.hasFocus) {
      if (key != LogicalKeyboardKey.arrowDown) return KeyEventResult.ignored;
      _surface.requestFocus();
      return KeyEventResult.handled;
    }
    // In a text one can select, the arrows move the cursor.
    if (!_surface.hasFocus || textEditingHasFocus()) {
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowLeft) {
      if (event is KeyDownEvent) {
        _go(key == LogicalKeyboardKey.arrowRight ? 1 : -1);
      }
      return KeyEventResult.handled;
    }
    if (_pageKeys[key] case final by?) {
      _scrollText(by, page: true);
      return KeyEventResult.handled;
    }
    if (!_surface.hasPrimaryFocus) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowDown) {
      if (!_scrollText(1)) {
        // Such as the button that opens the file in another app.
        _surface.traversalDescendants.firstOrNull?.requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      // Not while it is held: that was for the text.
      if (!_scrollText(-1) && event is KeyDownEvent) _toBar();
      return KeyEventResult.handled;
    }
    if (isImagePreview(_files[_i]) &&
        (key == LogicalKeyboardKey.select || key == LogicalKeyboardKey.enter)) {
      if (event is KeyDownEvent) setState(() => _chrome = !_chrome);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _toBar() {
    void go() => _bar.traversalDescendants.firstOrNull?.requestFocus();
    if (_chrome || _isDocument(_files[_i])) return go();
    setState(() => _chrome = true);
    // Hidden, it could not have the focus until this frame is done.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) go();
    });
  }

  /// False when there is no text to scroll, or no more of it that way.
  bool _scrollText(int by, {bool page = false}) {
    final scroll = _scrolls[_files[_i]];
    if (scroll == null || !scroll.hasClients) return false;
    final p = scroll.position;
    final to = (p.pixels + by * (page ? p.viewportDimension * .9 : 90)).clamp(
      p.minScrollExtent,
      p.maxScrollExtent,
    );
    if (to == p.pixels) return false;
    p.jumpTo(to);
    return true;
  }

  /// Desktop only: open the current image in its own independently-resizable OS
  /// window via [openPopoutImageWindow]. The pop-out viewer renders images only,
  /// so we hand it just the image files (in order) as its sibling set for
  /// prev/next, remembering where the current file lands. The overlay stays open
  /// — pop-out is additive. Does nothing if the engine is down or no image
  /// resolves (the trigger is also hidden in those cases).
  void _popOut() {
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return;
    final current = _files[_i];
    final images = <PopoutImageEntry>[];
    var initial = 0;
    var auth = '';
    for (final f in _files) {
      if (!isImagePreview(f)) continue;
      final ObjectRef r;
      try {
        // f.path is the fs-relative path (same target PreviewContent resolves).
        r = client.objectRef(widget.remote.fs, f.path);
      } catch (_) {
        continue;
      }
      if (identical(f, current)) initial = images.length;
      auth = r.headers['Authorization'] ?? auth;
      images.add(PopoutImageEntry(url: r.url, name: f.name));
    }
    if (images.isEmpty) return;
    // Fire-and-forget: window creation is async but the UI need not await it.
    openPopoutImageWindow(
      PopoutImageArgs(
        authorization: auth,
        images: images,
        index: initial,
        skin:
            ref.read(lookPreviewProvider)?.skin ??
            ref.read(shownSkinProvider),
      ),
    );
  }

  Future<void> _openExternally(ExternalOpenMode mode) async {
    await openFileInAnotherApp(
      context,
      ref,
      widget.remote,
      widget.parentPath,
      _files[_i],
      mode: mode,
    );
  }

  /// Every operation the preview offers, in menu order.
  ///
  /// ONE list, rendered by both shapes — the phone's bottom sheet and the
  /// desktop overflow. It was not shared before, and the sheet only exists on a
  /// phone, so public link, checksums and copy path were unreachable on a
  /// desktop even though the code behind them was platform-neutral. An action
  /// added here now appears everywhere by construction.
  List<_PreviewAction> _actions() => [
    for (final a in previewActionsFor(
      canOpenExternally: canOpenExternally,
      touch: widget.fullscreen,
    ))
      _bind(a),
  ];

  /// Gives one [PreviewAction] its icon, label and handler.
  ///
  /// An exhaustive switch on purpose: adding a case to the enum then fails to
  /// compile until it is wired to something, which is the check that keeps
  /// [previewActionsFor] and the rendered menu from drifting apart.
  _PreviewAction _bind(PreviewAction a) => switch (a) {
    PreviewAction.openExternally => (
      icon: Icons.open_in_new,
      label: openExternallyLabel,
      danger: false,
      run: () => _openExternally(ExternalOpenMode.view),
    ),
    PreviewAction.share => (
      icon: Icons.ios_share,
      label: 'Share…',
      danger: false,
      run: () => _openExternally(ExternalOpenMode.share),
    ),
    PreviewAction.publicLink => (
      icon: Icons.link_outlined,
      label: 'Public link',
      danger: false,
      run: _publicLink,
    ),
    PreviewAction.checksums => (
      icon: Icons.tag_outlined,
      label: 'Checksums',
      danger: false,
      run: _checksums,
    ),
    PreviewAction.rename => (
      icon: Icons.drive_file_rename_outline,
      label: 'Rename',
      danger: false,
      run: _renameCurrent,
    ),
    PreviewAction.copyPath => (
      icon: Icons.content_copy_outlined,
      label: 'Copy path',
      danger: false,
      run: _copyPath,
    ),
    PreviewAction.delete => (
      icon: Icons.delete_outline,
      label: 'Delete',
      danger: true,
      run: _deleteCurrent,
    ),
  };

  /// Touch overflow: the actions that don't fit a slim top bar.
  Future<void> _showActions() async {
    final c = AircloneTheme.of(context);
    final actions = _actions();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      // All of it where there is room, and scrolling where there is not: half
      // of a television or of a phone on its side is too low for the list.
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final a in actions) ...[
                if (a.danger) const Divider(height: 1),
                ListTile(
                  leading: Icon(
                    a.icon,
                    color: a.danger ? c.error : c.textMuted,
                  ),
                  title: Text(
                    a.label,
                    style: a.danger ? TextStyle(color: c.error) : null,
                  ),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    a.run();
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Pointer overflow: the same [_actions] as a menu under a `⋯` button.
  Widget _overflowButton(BuildContext context) {
    final c = AircloneTheme.of(context);
    final actions = _actions();
    return PopupMenuButton<int>(
      icon: const Icon(Icons.more_horiz, color: Colors.white),
      tooltip: 'More',
      // The toolbar sits on near-black, so the menu needs the app surface
      // rather than inheriting the overlay's palette.
      color: c.surface,
      onSelected: (i) => actions[i].run(),
      itemBuilder: (_) => [
        for (var i = 0; i < actions.length; i++) ...[
          if (actions[i].danger) const PopupMenuDivider(),
          PopupMenuItem<int>(
            value: i,
            child: Row(
              children: [
                Icon(
                  actions[i].icon,
                  size: 18,
                  color: actions[i].danger ? c.error : c.textMuted,
                ),
                const SizedBox(width: Space.x2),
                Text(
                  actions[i].label,
                  style: actions[i].danger ? TextStyle(color: c.error) : null,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// Jump straight to [index] (as opposed to [_go], which steps by pages).
  void _goTo(int index) {
    if (index == _i) return;
    _pager.glideToPage(
      context,
      index,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  /// The swipeable page stack, shared by both shapes.
  Widget _pagerView() => PageView.builder(
    controller: _pager,
    itemCount: _files.length,
    onPageChanged: _turned,
    itemBuilder: (context, p) {
      final f = _files[p];
      final previous = sameKindNeighbour(_files, p, -1);
      final next = sameKindNeighbour(_files, p, 1);
      final document = widget.fullscreen && _isDocument(f);
      final content = PreviewContent(
        key: ValueKey(f.path),
        remote: widget.remote,
        parentPath: widget.parentPath,
        file: f,
        // Fullscreen mattes photos on black like a phone gallery; the desktop
        // card keeps the themed sunken surface.
        imageBackground: widget.fullscreen ? Colors.black : null,
        // Null at the ends, so the media players can disable rather than
        // pretend. A swipe and the arrow keys already move the pager; these
        // exist for a device that has neither, which is a television remote —
        // and they move by KIND, so an album plays like an album.
        onPrevious: previous == null ? null : () => _goTo(previous),
        onNext: next == null ? null : () => _goTo(next),
        siblings: widget.allSiblings,
        scroll: document ? _scrolls.putIfAbsent(f, ScrollController.new) : null,
        onControls: widget.fullscreen
            ? (shown) {
                if (mounted && identical(_files[_i], f)) {
                  setState(() => _chrome = shown);
                }
              }
            : null,
      );
      return document ? _documentPage(f, content) : content;
    },
  );

  /// A page to read, on the theme's ground, below the bar and clear of the
  /// edges of the screen.
  Widget _documentPage(RcloneFile f, Widget content) => ColoredBox(
    color: AircloneTheme.of(context).surfaceSunken,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Exactly as high as the bar, at any size of the letters.
        Visibility(
          visible: false,
          maintainState: true,
          maintainAnimation: true,
          maintainSize: true,
          child: _topBar(f, solid: true),
        ),
        Expanded(
          child: androidIsTelevision
              ? Padding(padding: tvOverscan.copyWith(top: 0), child: content)
              : SafeArea(top: false, child: content),
        ),
      ],
    ),
  );

  Widget _topBar(RcloneFile f, {required bool solid}) => _TopBar(
    name: f.name,
    counter: _files.length > 1
        ? '${_i + 1} / ${_files.length}${widget.parentIncomplete ? ' loaded' : ''}'
        : null,
    solid: solid,
    onClose: () => Navigator.of(context).pop(),
    onActions: _showActions,
  );

  @override
  Widget build(BuildContext context) {
    return widget.fullscreen ? _buildFullscreen() : _buildWindowed(context);
  }

  // ── touch: edge-to-edge ────────────────────────────────────────────────────

  Widget _buildFullscreen() {
    final file = _files[_i];
    final document = _isDocument(file);
    final chrome = _chrome || document;
    return Material(
      color: Colors.black,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onTouchKey,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Tap toggles the chrome. As an ANCESTOR detector this only fires
            // where nothing deeper claims the tap, so the video controls keep
            // their own tap handling and pinch-zoom is untouched (that's a
            // scale gesture, not a tap).
            Focus(
              focusNode: _surface,
              canRequestFocus: !_isMedia(file),
              autofocus: !_isMedia(file),
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => setState(() => _chrome = !_chrome),
                child: _pagerView(),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Focus(
                focusNode: _bar,
                child: ExcludeFocus(
                  excluding: !chrome,
                  child: IgnorePointer(
                    ignoring: !chrome,
                    child: AnimatedOpacity(
                      opacity: chrome ? 1 : 0,
                      duration: motionDuration(
                        context,
                        const Duration(milliseconds: 160),
                      ),
                      child: _topBar(file, solid: document),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── pointer: fills the window ───────────────────────────────────────────────

  Widget _buildWindowed(BuildContext context) {
    final c = AircloneTheme.of(context);
    final file = _files[_i];
    final many = _files.length > 1;

    // MaterialType.transparency, purely so there IS a Material ancestor.
    //
    // showGeneralDialog gives its page builder no Material, and without one
    // every Text here inherits Flutter's fallback DefaultTextStyle: red-ish,
    // oversized, and double-underlined in yellow. The fullscreen shape below
    // has had a Material all along, so the phone looked right while the
    // desktop and Web UI rendered the file name, the counter, the media error
    // card and the online-only notice as that debug style. Reported twice as
    // "very ugly and hard to read because of all the underlines".
    //
    // Transparency rather than a surface colour: the barrier and the black
    // preview ground are the intended background, and a Material of any other
    // type would paint over them.
    return Material(
      type: MaterialType.transparency,
      child: Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        // Fills the window, like the phone's fullscreen shape. This used to be a
        // card capped at 1100px wide, which meant the preview stayed the same
        // small size no matter how big the window or monitor was — the bigger
        // your screen, the more of it went to dimmed background. A thin margin is
        // kept (rather than going truly edge-to-edge as on touch) so it still
        // reads as an overlay ON the app rather than a separate screen, and so
        // the rounded content area keeps its shape.
        child: Padding(
          padding: const EdgeInsets.all(Space.x4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      displayName(file.name),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: Space.x3),
                  Text(
                    '${_i + 1} / ${_files.length}'
                    '${widget.parentIncomplete ? ' loaded' : ''}',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  if (canOpenExternally)
                    IconButton(
                      icon: const Icon(Icons.open_in_new, color: Colors.white),
                      tooltip: openExternallyLabel,
                      onPressed: () => _openExternally(ExternalOpenMode.view),
                    ),
                  // Desktop only, images only: pop the current image into its
                  // own resizable OS window (the in-app overlay stays open).
                  if (isPopoutSupportedOn(Theme.of(context).platform) &&
                      isImagePreview(file))
                    IconButton(
                      icon: const Icon(
                        Icons.picture_in_picture_alt,
                        color: Colors.white,
                      ),
                      tooltip: 'Pop out to a new window',
                      onPressed: _popOut,
                    ),
                  _overflowButton(context),
                  IconButton(
                    icon: const Icon(
                      Icons.drive_file_rename_outline,
                      color: Colors.white,
                    ),
                    tooltip: 'Rename',
                    onPressed: _renameCurrent,
                  ),
                  // Issue #4: delete without leaving the preview. Placed BEFORE
                  // Close and separated from it, because the two sit next to
                  // each other and only one of them is undoable.
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.white),
                    tooltip: 'Delete',
                    onPressed: _deleteCurrent,
                  ),
                  const SizedBox(width: Space.x2),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: Space.x3),
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(Radii.lg),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(Radii.lg),
                    child: Stack(
                      children: [
                        Positioned.fill(child: _pagerView()),
                        if (many) ...[
                          Positioned(
                            left: Space.x3,
                            top: 0,
                            bottom: 0,
                            child: Center(
                              child: _NavButton(
                                icon: Icons.chevron_left,
                                onPressed: _i > 0 ? () => _go(-1) : null,
                              ),
                            ),
                          ),
                          Positioned(
                            right: Space.x3,
                            top: 0,
                            bottom: 0,
                            child: Center(
                              child: _NavButton(
                                icon: Icons.chevron_right,
                                onPressed: _i < _files.length - 1
                                    ? () => _go(1)
                                    : null,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: Space.x2),
                child: Text(
                  '< / >  ·  Space or Esc to close',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fullscreen chrome: a scrimmed row over the media with the name, position,
/// an overflow for the hand-off actions, and close.
class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.name,
    required this.counter,
    required this.onClose,
    required this.onActions,
    required this.solid,
  });

  final String name;
  final String? counter;
  final VoidCallback onClose;
  final VoidCallback? onActions;

  /// Over a page to read, which begins below it, rather than over a picture.
  final bool solid;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: solid
          ? const BoxDecoration(color: Colors.black)
          : const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xCC000000), Color(0x00000000)],
              ),
            ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: androidIsTelevision
              ? tvOverscan.copyWith(bottom: Space.x2)
              : EdgeInsets.fromLTRB(
                  Space.x2,
                  Space.x1,
                  Space.x2,
                  solid ? Space.x1 : 0,
                ),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                tooltip: 'Close',
                onPressed: onClose,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      displayName(name),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (counter != null)
                      Text(
                        counter!,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
              ),
              if (onActions != null)
                IconButton(
                  icon: const Icon(Icons.more_vert, color: Colors.white),
                  tooltip: 'More',
                  onPressed: onActions,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Everything the preview can do to the file on screen, in menu order.
///
/// An enum, and a pure function to select from it, so the SET of offered
/// actions can be asserted without standing up an overlay, an engine and a
/// remote. That is worth the indirection because the set is exactly what went
/// wrong: the menu used to be shown only where files can be handed to another
/// app, so on iOS — which has no such route — the whole menu vanished, taking
/// delete and rename with it.
enum PreviewAction {
  openExternally,
  share,
  publicLink,
  checksums,
  rename,
  copyPath,

  /// Always last: destructive, and rendered apart from the rest in both shapes.
  delete,
}

/// The actions to offer, given what the platform can do.
///
/// [canOpenExternally] is whether files can be handed to another app at all;
/// [touch] is the edge-to-edge phone shape. Neither may gate anything but the
/// two entries that genuinely depend on it.
@visibleForTesting
List<PreviewAction> previewActionsFor({
  required bool canOpenExternally,
  required bool touch,
}) => [
  if (canOpenExternally) PreviewAction.openExternally,
  // Touch only: desktop has no share sheet, and [ExternalOpenMode.share]
  // degrades there to a plain open — an entry that quietly does something else
  // is worse than no entry.
  if (canOpenExternally && touch) PreviewAction.share,
  // canPublicLink is not consulted: the dialog itself reports a backend that
  // cannot mint one, and hiding the entry would leave a user wondering whether
  // Airclone or their provider lacks the feature.
  PreviewAction.publicLink,
  PreviewAction.checksums,
  PreviewAction.rename,
  PreviewAction.copyPath,
  PreviewAction.delete,
];

/// One entry in the preview's action menu, rendered by both shapes.
typedef _PreviewAction = ({
  IconData icon,
  String label,

  /// Destructive: shown in the error colour and separated from everything else.
  bool danger,
  VoidCallback run,
});

/// A large translucent-circle nav chevron; greyed out when [onPressed] is null.
class _NavButton extends StatelessWidget {
  const _NavButton({required this.icon, this.onPressed});

  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Material(
      color: Colors.black.withValues(alpha: enabled ? 0.45 : 0.2),
      shape: const CircleBorder(),
      child: IconButton(
        icon: Icon(icon, size: 34),
        color: Colors.white,
        disabledColor: Colors.white24,
        onPressed: onPressed,
      ),
    );
  }
}
