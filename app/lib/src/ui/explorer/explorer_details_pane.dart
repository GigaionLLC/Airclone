import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/cloud_placeholder.dart';
import '../../state/engine_controller.dart';
import '../../state/file_ops.dart';
import '../../state/layout_options.dart';
import '../../state/thumbnail_prefs.dart';
import '../../state/thumbnail_service.dart' show kLargeThumbPx;
import '../thumb_request.dart' show buildThumbRequest;
import '../commands/app_commands.dart';
import '../commands/entry_target.dart';
import '../commands/side_panes.dart';
import '../layout_kit/facts.dart';
import '../layout_kit/home_pick.dart';
import '../layout_kit/places.dart';
import '../layout_kit/storage.dart';
import '../layout_kit/text_size.dart';
import '../size_total.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart';
import '../thumbnail_image.dart';
import 'explorer_command_icons.dart';
import 'explorer_file_area_details.dart' show explorerDate;
import 'explorer_form.dart';
import 'explorer_home.dart';
import 'explorer_icons.dart';
import 'explorer_menu_commands.dart';
import 'explorer_nav_pane_row.dart' show explorerHoverTime, explorerIconOf;
import 'explorer_nav_row_button.dart';
import 'explorer_style.dart';

/// The width the user dragged the details pane to.
final explorerDetailsWidthProvider = StateProvider<double>(
  (_) => ExplorerDetailsPane.defaultWidth,
);

/// How big a folder is, once somebody has asked. [of] is what it was asked for;
/// anything else that is selected since then has no answer yet.
typedef _Measured = ({Object of, SizeTotal? size, int files, bool failed});

/// About what is selected in the active pane, or else the folder it shows: a
/// picture, facts, and what can be done with it.
class ExplorerDetailsPane extends ConsumerStatefulWidget {
  const ExplorerDetailsPane({
    super.key,
    required this.width,
    this.resizable = true,
  });
  final double width;

  /// Whether its left edge can be dragged.
  final bool resizable;

  static const minWidth = 220.0;
  static const maxWidth = 480.0;
  static const defaultWidth = 280.0;

  @override
  ConsumerState<ExplorerDetailsPane> createState() =>
      _ExplorerDetailsPaneState();
}

class _ExplorerDetailsPaneState extends ConsumerState<ExplorerDetailsPane> {
  _Measured? _measured;

  /// Of [_measured], while it is running.
  CompareJob? _job;

  @override
  void dispose() {
    unawaited(_job?.cancel());
    super.dispose();
  }

  void _stop() {
    unawaited(_job?.cancel());
    _job = _measured = null;
  }

  static List<AppCommand> _commandsFor(CommandScope s) => switch (s) {
    _ when s.place != null => [
      AppCommands.open,
      AppCommands.openNewTab,
      AppCommands.pin,
      AppCommands.copyPath,
      AppCommands.saveQuick,
      AppCommands.disconnectQuick,
      AppCommands.testRemote,
      AppCommands.signInAgain,
    ],
    _ when s.remote == null => const [],
    _ when s.groups.isEmpty => [
      AppCommands.copyPath,
      AppCommands.pin,
      AppCommands.storageBreakdown,
    ],
    _ => [
      if (s.files.length == 1) ...[
        AppCommands.open,
        AppCommands.preview,
        AppCommands.openWith,
      ],
      AppCommands.download,
      AppCommands.copyPath,
      AppCommands.publicLink,
      AppCommands.checksums,
      AppCommands.reveal,
      AppCommands.showThumbnail,
    ],
  };

  Future<void> _measure(Object of, Remote remote, String path) async {
    _stop();
    final job = _job = CompareJob();
    setState(() => _measured = (of: of, size: null, files: 0, failed: false));
    _Measured done;
    try {
      final (count, bytes, :sizeless) = await ref
          .read(fileOpsProvider)
          .folderSize('${remote.fs}$path', job: job);
      done = (
        of: of,
        size: SizeTotal.measured(bytes, sizeless: sizeless),
        files: count,
        failed: false,
      );
    } catch (_) {
      done = (of: of, size: null, files: 0, failed: true);
    }
    if (!mounted || _job != job) return;
    setState(() {
      _job = null;
      _measured = done;
    });
  }

  /// What the size of a folder is kept under. Listed again, what is in it may
  /// have changed.
  static Object _sizeOf(CommandScope s, Remote remote, String path) =>
      (remote.fs, path, identityHashCode(s.state.entries));

  static List<EntryLoc> _picked(CommandScope s) => [
    if (s.one case final one?)
      one
    else
      for (final g in s.groups)
        for (final f in g.files)
          EntryLoc(
            parentPath: g.parentPath,
            file: f,
            siblings: const [],
            visibleSiblings: const [],
          ),
  ];

  bool _onlineOnly(Remote remote, EntryLoc e) =>
      !e.file.isDir && wouldHydrateOnRead(remote, e.path, entry: e.file);

  KitDetails? _details(CommandScope s, KitPlace? picked) {
    if (s.state.activeIsConsole) return null;
    final home = explorerHomeName(ref);
    final remote = s.remote;
    if (remote == null) {
      if (picked == null) {
        return homeDetails(
          home,
          folders: ref.watch(pinnedPlacesProvider).length,
          drives: ref.watch(drivePlacesProvider).length,
          remotes: ref.watch(remotePlacesProvider).valueOrNull?.length,
        );
      }
      return placeDetails(
        picked,
        home: home,
        about: ref.watch(placeStorageProvider(picked.remote)),
      );
    }
    final entries = _picked(s);
    // The place this folder is the top of, for its icon.
    KitPlace? place;
    if (entries.isEmpty && s.state.path.isEmpty) {
      place = [
        ...ref.watch(drivePlacesProvider),
        ...?ref.watch(remotePlacesProvider).valueOrNull,
        ...ref.watch(pinnedPlacesProvider),
      ].where((p) => p.remote == remote && p.path.isEmpty).firstOrNull;
    }
    return folderDetails(
      s.state,
      entries,
      home: home,
      place: place,
      name: (f) => shownName(f, ref.watch(layoutOptionsProvider)),
      date: (at) => explorerDate(context, at),
      onlineOnly: (e) => _onlineOnly(remote, e),
      about:
          place?.kind == KitPlaceKind.drive ||
              place?.kind == KitPlaceKind.remote
          ? ref.watch(placeStorageProvider(remote))
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    watchCommands(ref);
    final pane = ref.watch(activePaneProvider);
    final picked = ref.watch(homePickedProvider(pane));
    final style = ExplorerStyle.of(context);
    final s = explorerScope(context, ref);
    final d = _details(s, picked);
    // Something else is shown by now, and nobody waits for the answer.
    if (_job != null &&
        (d?.measures == null ||
            _measured?.of !=
                _sizeOf(s, d!.measures!.remote, d.measures!.path))) {
      _stop();
    }
    final fingers = ExplorerSizing.of(context).touch;
    final closeSize = fingers ? ExplorerSizing.touching : 28.0;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Details',
      child: SizedBox(
        width: widget.width,
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: style.content,
                  border: Border(left: BorderSide(color: style.c.border)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // In a row of its own: on the picture nobody saw it.
                    Padding(
                      padding: fingers
                          ? EdgeInsets.zero
                          : const EdgeInsets.fromLTRB(0, Space.x2, Space.x2, 0),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: ExplorerChromeButton(
                          icon: FluentIcons.dismiss_16_regular,
                          tooltip: 'Close details',
                          width: closeSize,
                          height: closeSize,
                          onPressed: () => ref
                              .read(sidePanesProvider.notifier)
                              .show(SidePane.details, false),
                        ),
                      ),
                    ),
                    Expanded(
                      child: d == null ? _nothing(style) : _body(style, s, d),
                    ),
                  ],
                ),
              ),
            ),
            if (widget.resizable)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                child: ExplorerDetailsEdge(width: widget.width),
              ),
          ],
        ),
      ),
    );
  }

  Widget _nothing(ExplorerStyle s) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Space.x5),
      child: Text(
        'A console has no details.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, color: s.c.textMuted),
      ),
    ),
  );

  Widget _body(ExplorerStyle style, CommandScope s, KitDetails d) {
    final heading = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: style.c.text,
    );
    final commands = [
      for (final c in _commandsFor(s))
        if (c.applies(s) && c.blocked(s) == null) c,
    ];
    return SingleChildScrollView(
      // Another item starts at the top again.
      key: ValueKey((s.remote?.fs, s.state.path, d.title)),
      padding: const EdgeInsets.fromLTRB(20, Space.x1, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 160,
            child: Center(child: ExcludeSemantics(child: _art(style, s, d))),
          ),
          const SizedBox(height: Space.x3),
          Divider(height: 1, thickness: 1, color: style.c.border),
          const SizedBox(height: Space.x4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The picture of a file is not always its icon.
              if (d.art case [final one] when !one.file.isDir) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: ExplorerFileIcon(file: one.file, size: 16),
                ),
                const SizedBox(width: Space.x2),
              ],
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    d.title,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: style.c.text,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (commands.isNotEmpty) ...[
            const SizedBox(height: Space.x3),
            Wrap(
              spacing: Space.x1,
              runSpacing: Space.x1,
              children: [for (final c in commands) _action(style, s, c)],
            ),
          ],
          const SizedBox(height: Space.x5),
          Text('Details', style: heading),
          const SizedBox(height: Space.x2),
          for (final f in d.facts) _fact(style, f),
          if (d.measures case (:final remote, :final path))
            _folderSize(style, s, remote, path),
          if (d.kinds.length > 1) ...[
            const SizedBox(height: Space.x4),
            Text('What is selected', style: heading),
            const SizedBox(height: Space.x2),
            for (final k in d.kinds) _kind(style, k),
          ],
        ],
      ),
    );
  }

  // ---- The picture ----

  Widget _art(ExplorerStyle style, CommandScope s, KitDetails d) {
    if (d.place case final place?) return explorerIconOf(place, 96);
    final remote = s.remote;
    if (remote == null) {
      return const ExplorerHomeIcon(size: 72);
    }
    if (d.art.isEmpty) {
      return s.state.path.isEmpty
          ? ExplorerPlaceIcon(remote: remote, size: 96)
          : const ExplorerFileIcon.folder(size: 128);
    }
    if (d.art case [final one]) return _preview(s, one);
    const step = 14.0;
    const size = 96.0;
    final n = d.art.length;
    return SizedBox.square(
      dimension: size + step * (n - 1),
      child: Stack(
        children: [
          // The first item is painted last, in front.
          for (var i = n - 1; i >= 0; i--)
            Positioned(
              left: step * i,
              top: step * (n - 1 - i),
              child: ExplorerFileIcon(file: d.art[i].file, size: size),
            ),
        ],
      ),
    );
  }

  /// The picture the file area has too, where the app may read the file for it.
  Widget _preview(CommandScope s, EntryLoc one) {
    final icon = ExplorerFileIcon(file: one.file, size: 128);
    if (!thumbnailsOn(s.remote!, ref.watch(thumbnailPrefsProvider))) {
      return icon;
    }
    final request = buildThumbRequest(
      s.state.copyWith(path: one.parentPath),
      ref.watch(engineControllerProvider.select((e) => e.client)),
      one.file,
      size: kLargeThumbPx,
      hydrationAllowed: ref.watch(thumbnailOptInProvider),
    );
    if (request == null) return icon;
    return ThumbnailImage(
      key: ValueKey(request.cacheKey),
      request: request,
      fit: BoxFit.scaleDown,
      playSign: request.isVideo,
      placeholder: Center(child: icon),
    );
  }

  // ---- What can be done ----

  Widget _action(ExplorerStyle style, CommandScope s, AppCommand c) =>
      OutlinedButton.icon(
        key: ValueKey('details ${c.id}'),
        style: OutlinedButton.styleFrom(
          foregroundColor: style.c.text,
          backgroundColor: style.field,
          side: BorderSide(color: style.c.borderStrong),
          minimumSize: Size(0, ExplorerSizing.of(context).touch ? 48 : 30),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
          textStyle: barButtonText(context),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.sm),
          ),
        ),
        icon: explorerCommandArt(c, s, size: 16),
        label: Text(explorerCommandLabel(c, s)),
        // Read again: what is selected may have changed since this was drawn.
        onPressed: () => c.call(explorerScope(context, ref)),
      );

  // ---- Facts ----

  /// The label with its value at the other side, or under it when the text is too
  /// large for both on one line.
  Widget _row(
    ExplorerStyle s,
    String label,
    Widget Function(bool below) value,
  ) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: LayoutBuilder(
        builder: (context, box) {
          final scale = textScaleOf(context);
          final labels = 88 * scale;
          final name = Text(
            label,
            style: TextStyle(fontSize: 12, color: s.c.textMuted),
          );
          if (scale > 1 && box.maxWidth - labels < 120 * scale) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [name, value(true)],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: labels, child: name),
              const SizedBox(width: Space.x2),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  heightFactor: 1,
                  child: value(false),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  static CrossAxisAlignment _side(bool below) =>
      below ? CrossAxisAlignment.start : CrossAxisAlignment.end;
  static TextAlign _align(bool below) =>
      below ? TextAlign.start : TextAlign.end;

  Widget _fact(ExplorerStyle s, KitFact f) {
    final text = TextStyle(fontSize: 12, color: s.c.text);
    return _row(
      s,
      f.label,
      (below) => Column(
        crossAxisAlignment: _side(below),
        children: [
          f.isPath
              ? OverflowName(f.value, align: _align(below), style: text)
              : Text(f.value, textAlign: _align(below), style: text),
          if (f.note case final note?)
            Text(
              note,
              textAlign: _align(below),
              style: TextStyle(fontSize: 11, color: s.c.textMuted),
            ),
        ],
      ),
    );
  }

  /// A listing gives folders no size, so it is only worked out when asked for:
  /// on a remote that can take long.
  Widget _folderSize(
    ExplorerStyle style,
    CommandScope s,
    Remote remote,
    String path,
  ) {
    final of = _sizeOf(s, remote, path);
    final m = _measured?.of == of ? _measured : null;
    if (m?.size case final size?) {
      return _fact(
        style,
        KitFact(
          'Size',
          size.label ?? 'Unknown',
          note: [
            countOf(m!.files, 'file'),
            if (size.unknownFiles > 0) ?size.missing,
          ].join('. '),
        ),
      );
    }
    final busy = m != null && !m.failed;
    return _row(
      style,
      'Size',
      (below) => Column(
        crossAxisAlignment: _side(below),
        children: [
          if (m != null)
            Text(
              busy ? 'Adding up...' : 'Could not be worked out',
              textAlign: _align(below),
              style: TextStyle(fontSize: 12, color: style.c.text),
            ),
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: Size(0, ExplorerSizing.of(context).touch ? 48 : 20),
              padding: const EdgeInsets.symmetric(horizontal: Space.x1),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.standard,
              textStyle: barButtonText(context),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Radii.sm),
              ),
            ),
            onPressed: busy
                ? () => setState(_stop)
                : () => _measure(of, remote, path),
            child: Text(
              busy
                  ? 'Stop'
                  : m == null
                  ? 'Work out'
                  : 'Try again',
            ),
          ),
        ],
      ),
    );
  }

  Widget _kind(ExplorerStyle s, KitKindCount k) {
    final text = TextStyle(fontSize: 12, color: s.c.text);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            ExplorerFileIcon(file: k.sample, size: 16),
            const SizedBox(width: Space.x2),
            Expanded(child: Text(k.label, style: text)),
            Text(groupDigits(k.count), style: text),
          ],
        ),
      ),
    );
  }
}

/// The left edge of the details pane, and of the preview pane in its place:
/// drag it, or give it the keyboard and use Left and Right.
/// Double-click and Home go back to the normal width.
class ExplorerDetailsEdge extends ConsumerStatefulWidget {
  const ExplorerDetailsEdge({
    super.key,
    required this.width,
    this.label = 'Resize details pane',
  });
  final double width;
  final String label;

  @override
  ConsumerState<ExplorerDetailsEdge> createState() => _EdgeState();
}

class _EdgeState extends ConsumerState<ExplorerDetailsEdge> {
  bool _hover = false;
  bool _focused = false;
  bool _dragging = false;
  double _x = 0;
  double _from = 0;

  void _resize(double to) =>
      ref.read(explorerDetailsWidthProvider.notifier).state = to.clamp(
        ExplorerDetailsPane.minWidth,
        ExplorerDetailsPane.maxWidth,
      );
  void _reset() => _resize(ExplorerDetailsPane.defaultWidth);

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (keys.isAltPressed || keys.isControlPressed) {
      return KeyEventResult.ignored;
    }
    final by = keys.isShiftPressed ? 40.0 : 10.0;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _resize(widget.width + by);
      case LogicalKeyboardKey.arrowRight:
        _resize(widget.width - by);
      case LogicalKeyboardKey.home:
        _reset();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final color = AircloneTheme.of(context).primary;
    return Semantics(
      slider: true,
      label: widget.label,
      value: '${widget.width.round()}',
      increasedValue: '${widget.width.round() + 10}',
      decreasedValue: '${widget.width.round() - 10}',
      onIncrease: () => _resize(widget.width + 10),
      onDecrease: () => _resize(widget.width - 10),
      child: Focus(
        onFocusChange: (has) => setState(() => _focused = has),
        onKeyEvent: _key,
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeLeftRight,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            // From the press point, so the edge stays under the pointer.
            dragStartBehavior: DragStartBehavior.down,
            onHorizontalDragStart: (d) => setState(() {
              _dragging = true;
              _x = d.globalPosition.dx;
              _from = widget.width;
            }),
            onHorizontalDragUpdate: (d) =>
                _resize(_from - d.globalPosition.dx + _x),
            onHorizontalDragEnd: (_) => setState(() => _dragging = false),
            onHorizontalDragCancel: () => setState(() => _dragging = false),
            onDoubleTap: _reset,
            child: SizedBox(
              width: 8,
              child: Align(
                alignment: Alignment.centerLeft,
                child: AnimatedContainer(
                  duration: explorerHoverTime(context),
                  width: 2,
                  color: _hover || _focused || _dragging
                      ? color
                      : color.withValues(alpha: 0),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
