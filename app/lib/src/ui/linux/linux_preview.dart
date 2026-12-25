/// The preview: a card over the window that shows what is selected. Space and
/// Escape close it, the arrows go to the next one and select it.
library;

import 'dart:async';
import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/cloud_placeholder.dart';
import '../../state/device_form.dart';
import '../../state/folder_outcome.dart';
import '../../state/thumbnail_rule.dart';
import '../commands/app_commands.dart';
import '../commands/entry_target.dart';
import '../commands/file_actions.dart' show deleteGroups;
import '../format.dart';
import '../layout_kit/facts.dart' show groupDigits;
import '../pane_drag.dart' show joinPath;
import '../preview_dialog.dart';
import '../touch.dart' show textEditingHasFocus;
import 'linux_button.dart';
import 'linux_dialog.dart';
import 'linux_facts.dart';
import 'linux_icons.dart';
import 'linux_item.dart';
import 'linux_keys.dart';
import 'linux_menus.dart';
import 'linux_properties.dart';
import 'linux_style.dart';

/// Looks at what [s] is about: Space, and Preview in the menus. For `linuxSpec`,
/// which every command for it goes through.
void showLinuxPreview(CommandScope s) {
  if (s.place != null) return showLinuxProperties(s);
  final picked = linuxPicked(s);
  if (s.remote == null || picked.isEmpty) return;
  final clicked = s.clicked;
  unawaited(
    showLinuxDialog<void>(
      s,
      label: 'Preview',
      builder: (_) => LinuxPreview(
        window: s,
        first: picked.first,
        several: picked.length > 1,
        own: clicked != null && !_isSelected(s.state, clicked),
      ),
    ),
  );
}

bool _isSelected(BrowserState s, EntryLoc loc) => s.search.inSubfolders
    ? s.search.isSelectedAs(loc.path, loc.file.isDir)
    : s.viewMode.byPath
    ? s.isTreeSelected(loc.path)
    : s.isSelected(loc.file.name);

/// Asked for before it is loaded from a remote when it is larger than this.
const int kLinuxLoadsUnasked = 10 * 1024 * 1024;

/// The same on this computer, where only a text is read as a whole.
const int kLinuxLoadsUnaskedHere = 100 * 1024 * 1024;

/// A line of the view behind the preview.
typedef _Row = ({String folder, RcloneFile file});

extension on _Row {
  String get path => joinPath(folder, file.name);
  bool isAt(_Row other) =>
      file.name == other.file.name &&
      folder == other.folder &&
      file.isDir == other.file.isDir;
}

class LinuxPreview extends ConsumerStatefulWidget {
  const LinuxPreview({
    super.key,
    required this.window,
    required this.first,
    this.several = false,
    this.own = false,
  });

  /// Where it was opened from. What is started in here belongs to that window,
  /// and goes on when this is closed.
  final CommandScope window;
  final EntryLoc first;

  /// It goes through the ones that were selected, and leaves them selected.
  /// Otherwise it goes through the folder.
  final bool several;

  /// [first] was clicked and is not selected. The selection stays as it is.
  final bool own;

  @override
  ConsumerState<LinuxPreview> createState() => _LinuxPreviewState();
}

class _LinuxPreviewState extends ConsumerState<LinuxPreview> {
  late final int _pane = widget.window.pane;
  late final BrowserController _files = ref.read(paneProvider(_pane).notifier);
  late final Object _tab = _files.currentTab;
  late final BrowserState _start = ref.read(paneProvider(_pane));
  late List<_Row> _rows = _rowsOf(_start);
  late _Row _shown = (folder: widget.first.parentPath, file: widget.first.file);
  late int _at = max(0, _rows.indexWhere(_shown.isAt));

  /// Nothing else has been shown yet, so nobody is walking past it.
  bool _first = true;

  /// It is being deleted. Its content is let go of: a file that is open cannot
  /// be deleted on every system.
  bool _deleting = false;

  /// The user deleted the one shown. What the remote lost by itself is no
  /// reason to show another file, which the next key would then be about.
  bool _tidied = false;

  // ---- What there is to show ----

  /// Everything that can be stepped to, in the order it is on the screen.
  List<_Row> _rowsOf(BrowserState s) {
    if (s.search.inSubfolders) {
      return [
        for (final h in s.search.hits) (folder: h.parentPath, file: h.entry),
      ];
    }
    if (s.viewMode.byPath) {
      return [
        for (final r in s.treeRows)
          if (r.isEntry &&
              (!widget.several || s.tree.selected.contains(r.path)))
            (folder: r.parentPath, file: r.file),
      ];
    }
    return [
      for (final f in s.beside(widget.first.file))
        if (!widget.several || s.selected.contains(f.name))
          (folder: s.path, file: f),
    ];
  }

  /// The one selected entry, unless the preview goes its own way.
  _Row? _selected(BrowserState s, List<_Row> rows) {
    if (widget.own || widget.several) return null;
    if (s.search.inSubfolders) {
      final hit = s.search.selectedHit;
      if (hit == null) return null;
      final row = (folder: hit.parentPath, file: hit.entry);
      return _shown.isAt(row) ? null : row;
    }
    final path = s.viewMode.byPath
        ? (s.tree.selected.length == 1 ? s.tree.selected.single : null)
        : s.selected.length == 1
        ? joinPath(s.path, s.selected.single)
        : null;
    if (path == null || path == _shown.path) return null;
    // A file and a folder can share a path, and then it is not said which.
    final there = [
      for (final r in rows)
        if (r.path == path) r,
    ];
    return there.length == 1 ? there.single : null;
  }

  void _changed(BrowserState s) {
    if (s.remote != _start.remote ||
        s.path != _start.path ||
        !identical(_files.currentTab, _tab)) {
      return _close();
    }
    final folder = _shown.folder;
    if (folder == s.path
        ? s.loading || s.error != null
        : s.tree.loading.contains(folder)) {
      return;
    }
    final before = _rows;
    final rows = _rowsOf(s);
    if (_selected(s, rows) case final other?) {
      return setState(() => _show(rows, rows.indexWhere(other.isAt)));
    }
    final still = rows.indexWhere(_shown.isAt);
    if (still >= 0) return setState(() => _show(rows, still));
    if (rows.isEmpty) return _close();
    // One gone and a new one that is the same but for its name: it has another
    // name. Otherwise it is gone, and the one after it is shown, or the last one.
    final known = {for (final r in before) (r.path, r.file.isDir)};
    final fresh = rows.length != before.length
        ? const <_Row>[]
        : [
            for (final r in rows)
              if (!known.contains((r.path, r.file.isDir))) r,
          ];
    final renamed =
        fresh.length == 1 &&
        fresh.single.folder == folder &&
        fresh.single.file.isDir == _shown.file.isDir &&
        fresh.single.file.size == _shown.file.size;
    if (!renamed && !_tidied) return _close();
    _tidied = false;
    final next = renamed
        ? rows.indexOf(fresh.single)
        : min(_at, rows.length - 1);
    setState(() => _show(rows, next));
    // Not in the middle of the change that is being told about.
    scheduleMicrotask(() {
      if (mounted) _select();
    });
  }

  void _show(List<_Row> rows, int at) {
    _rows = rows;
    _at = at;
    if (!_shown.isAt(rows[at])) _first = false;
    _shown = rows[at];
  }

  void _step(int by) {
    final next = _at + by;
    if (_deleting || next < 0 || next >= _rows.length) return;
    setState(() => _show(_rows, next));
    _select();
  }

  /// What is shown is what is selected, so that a key or a menu that is used
  /// afterwards is about it.
  void _select() {
    if (widget.own || widget.several) return;
    final s = ref.read(paneProvider(_pane));
    s.search.inSubfolders
        ? _files.selectSearchHit(_shown.path, isDir: _shown.file.isDir)
        : s.viewMode.byPath
        ? _files.selectTreeOnly(_shown.path)
        : _files.selectOnly(_shown.file.name);
  }

  /// The entry that is shown, with the listing it is from.
  EntryLoc _entry(BrowserState s) {
    if (s.search.inSubfolders) {
      final hit = s.search.hits
          .where(
            (h) =>
                h.absPath == _shown.path && h.entry.isDir == _shown.file.isDir,
          )
          .firstOrNull;
      if (hit != null) return searchHitLoc(ref, _pane, hit);
    }
    final siblings = s.childrenOf(_shown.folder) ?? const <RcloneFile>[];
    return EntryLoc(
      parentPath: _shown.folder,
      file: _shown.file,
      siblings: siblings,
      visibleSiblings: siblings,
    );
  }

  /// Only this preview, whatever lies on top of it.
  void _close() {
    final route = mounted ? ModalRoute.of(context) : null;
    if (route == null || !route.isActive) return;
    route.isCurrent
        ? Navigator.of(context).pop()
        : Navigator.of(context).removeRoute(route);
  }

  /// Asks about the one that is shown, whatever else is selected.
  Future<void> _delete() async {
    if (_deleting) return;
    final s = ref.read(paneProvider(_pane));
    final entry = _entry(s);
    final window = widget.window;
    setState(() => _deleting = true);
    try {
      await deleteGroups(
        window.context,
        window.ref,
        _pane,
        _start.remote!,
        [
          EntryGroup(entry.parentPath, [entry.file]),
        ],
        listing: (folder) =>
            folder == entry.parentPath ? entry.siblings : s.childrenOf(folder),
      );
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  // ---- Keys ----

  KeyEventResult _key(KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final held = HardwareKeyboard.instance;
    if (linuxKeys.of('delete').any((k) => k.accepts(e, held))) {
      if (e is KeyDownEvent) unawaited(_delete());
      return KeyEventResult.handled;
    }
    if (held.isAltPressed ||
        held.isControlPressed ||
        held.isMetaPressed ||
        held.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final key = e.logicalKey;
    // Also with a button in focus, which Enter presses.
    if (key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.escape) {
      // Not when held: that is still the press that opened it.
      if (e is KeyDownEvent) _close();
      return KeyEventResult.handled;
    }
    // In a text that can be selected they move the cursor.
    if (textEditingHasFocus()) return KeyEventResult.ignored;
    final onward = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    final by = switch (key) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      LogicalKeyboardKey.arrowRight => onward,
      LogicalKeyboardKey.arrowLeft => -onward,
      _ => 0,
    };
    if (by == 0) return KeyEventResult.ignored;
    _step(by);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final pane = paneProvider(_pane);
    ref
      ..listen(folderOutcomeProvider, (_, o) {
        if (o != null &&
            o.fs == _start.remote?.fs &&
            o.path == _shown.folder &&
            o.deleted.contains(_shown.file.name)) {
          _tidied = true;
        }
      })
      ..listen(pane, (_, now) => _changed(now));
    watchCommands(ref);
    final entry = _entry(ref.read(pane));
    // About this one, unless it is one of several that are selected.
    final scope = CommandScope(
      widget.window.context,
      widget.window.ref,
      pane: _pane,
      clicked: entry,
    );
    return FocusScope(
      autofocus: true,
      onKeyEvent: (_, e) => _key(e),
      child: LayoutBuilder(
        builder: (context, room) {
          final width = min(
            max(room.maxWidth * LinuxSizes.previewShare, 0.0),
            LinuxSizes.preview.width,
          );
          return LinuxDialogCard(
            width: width,
            height: min(room.maxHeight, LinuxSizes.preview.height),
            child: _card(context, scope, entry, width),
          );
        },
      ),
    );
  }

  Widget _card(
    BuildContext context,
    CommandScope scope,
    EntryLoc entry,
    double width,
  ) {
    final s = LinuxStyle.of(context);
    final narrow = width < LinuxSizes.properties;
    final title = Semantics(
      liveRegion: true,
      container: true,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(child: LinuxName(entry.file.name, style: s.title)),
          if (_rows.length > 1) ...[
            const SizedBox(width: LinuxSizes.cardPadding),
            Text(
              '${groupDigits(_at + 1)} of ${groupDigits(_rows.length)}',
              maxLines: 1,
              style: s.second,
            ),
          ],
        ],
      ),
    );
    final alone = scope.files.length == 1;
    final opens = [
      for (final c in [AppCommands.openWith, AppCommands.openExternal])
        if (alone && c.applies(scope)) c,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LinuxDialogStrip(
          start: [
            LinuxButton(
              glyph: Glyph.chevronLeft,
              label: 'Previous',
              onPressed: _at > 0 ? () => _step(-1) : null,
            ),
            LinuxButton(
              glyph: Glyph.chevronRight,
              label: 'Next',
              onPressed: _at < _rows.length - 1 ? () => _step(1) : null,
            ),
          ],
          title: narrow ? null : title,
          end: [
            for (final c in opens)
              LinuxButton(
                glyph: linuxCommandGlyph(c, scope) ?? Glyph.openWith,
                label: c.label(scope),
                onPressed: () => c.call(scope),
              ),
            // What is in there would be about all that are selected.
            if (alone)
              Builder(
                builder: (context) => LinuxButton(
                  glyph: Glyph.more,
                  label: 'More',
                  onPressed: () => showLinuxMenu(
                    context,
                    LinuxMenu.item,
                    scope,
                    below: linuxPlaceOf(context),
                  ),
                ),
              ),
            LinuxCloseButton(onPressed: _close),
          ],
        ),
        if (narrow)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: LinuxSizes.cardPadding,
              vertical: LinuxSizes.stripInset,
            ),
            child: title,
          ),
        Expanded(child: _content(context, scope, entry)),
      ],
    );
  }

  Widget _content(BuildContext context, CommandScope scope, EntryLoc entry) {
    if (entry.file.isDir || !hasPreview(entry.file)) {
      return _Card(scope: scope, entry: entry);
    }
    if (_deleting) return _Picture(remote: _start.remote!, entry: entry);
    return _Look(
      // Another file is another widget. That drops whatever the one before was
      // loading or playing, and a late answer goes nowhere.
      key: ValueKey((entry.path, entry.file.size, entry.file.modTime)),
      remote: _start.remote!,
      entry: entry,
      waits: !_first,
      onPrevious: _at > 0 ? () => _step(-1) : null,
      onNext: _at < _rows.length - 1 ? () => _step(1) : null,
    );
  }
}

/// What is in a file. It loads once the preview has rested on it, so that
/// holding an arrow key loads the last one only. Sound and film wait for Play.
class _Look extends ConsumerStatefulWidget {
  const _Look({
    super.key,
    required this.remote,
    required this.entry,
    required this.waits,
    this.onPrevious,
    this.onNext,
  });

  final Remote remote;
  final EntryLoc entry;
  final bool waits;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  ConsumerState<_Look> createState() => _LookState();
}

class _LookState extends ConsumerState<_Look> {
  late bool _rested = !widget.waits;
  bool _agreed = false;
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    if (_rested) return;
    _wait = Timer(LinuxStyle.keyWait, () => setState(() => _rested = true));
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  /// What to press before it is loaded, or null when nobody has to be asked.
  String? _question() {
    final file = widget.entry.file;
    final remote = widget.remote;
    if (_agreed) return null;
    if (isAudioPreview(file) || isVideoPreview(file)) return 'Play';
    // It asks by itself, and says more.
    if (wouldHydrateOnRead(remote, widget.entry.path, entry: file)) return null;
    final large =
        file.size >
        (remote.isLocal ? kLinuxLoadsUnaskedHere : kLinuxLoadsUnasked);
    if (large) return 'Load preview (${humanSize(file.size)})';
    if (remote.isLocal) return null;
    if (file.size < 0) return 'Load preview (size not known)';
    return ref.watch(thumbRuleProvider.select((r) => r.saving))
        ? 'Load preview (${humanSize(file.size)})'
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final question = _question();
    if (question != null || !_rested) {
      return _Picture(
        remote: widget.remote,
        entry: entry,
        ask: question,
        onAsk: () => setState(() {
          _wait?.cancel();
          _rested = _agreed = true;
        }),
      );
    }
    return PreviewContent(
      remote: widget.remote,
      parentPath: entry.parentPath,
      file: entry.file,
      siblings: entry.siblings.isEmpty ? null : entry.siblings,
      imageBackground: Colors.transparent,
      onPrevious: widget.onPrevious,
      onNext: widget.onNext,
    );
  }
}

/// The picture of a file, and what to press to see what is in it.
class _Picture extends StatelessWidget {
  const _Picture({
    required this.remote,
    required this.entry,
    this.ask,
    this.onAsk,
  });

  final Remote remote;
  final EntryLoc entry;
  final String? ask;
  final VoidCallback? onAsk;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(LinuxSizes.dialogInset),
      child: Column(
        children: [
          ExcludeSemantics(
            child: SizedBox.square(
              dimension: LinuxSizes.pageIcon,
              child: LinuxItemArt(
                remote: remote,
                folder: entry.parentPath,
                file: entry.file,
                size: LinuxSizes.pageIcon,
              ),
            ),
          ),
          if (ask case final ask?) ...[
            const SizedBox(height: LinuxSizes.dialogInset),
            LinuxTextButton(
              label: ask,
              action: LinuxAction.main,
              onPressed: onAsk,
            ),
          ],
        ],
      ),
    ),
  );
}

/// Facts, where there is nothing to look into: a folder, or a kind of file the
/// app cannot show. With what can be done with it.
class _Card extends StatelessWidget {
  const _Card({required this.scope, required this.entry});
  final CommandScope scope;
  final EntryLoc entry;

  @override
  Widget build(BuildContext context) {
    final remote = scope.remote!;
    final facts = LinuxFacts.of(context, scope.state, [
      entry,
    ], device: scope.ref.read(deviceFormProvider));
    final commands = scope.files.length != 1
        ? const <AppCommand>[]
        : [
            for (final c in [
              AppCommands.open,
              AppCommands.listArchive,
              AppCommands.openWith,
              AppCommands.openExternal,
              AppCommands.download,
            ])
              if (c.applies(scope) && c.blocked(scope) == null) c,
          ];
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(LinuxSizes.dialogInset),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: LinuxSizes.properties),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LinuxFactsHead(
                facts: facts,
                art: LinuxItemArt(
                  remote: remote,
                  folder: entry.parentPath,
                  file: entry.file,
                  size: LinuxSizes.propertiesPicture,
                ),
              ),
              const SizedBox(height: LinuxSizes.dialogInset),
              LinuxCard(
                children: [
                  ?LinuxFolderSize.of(remote, [entry]),
                  for (final f in facts.rest)
                    if (f.label == 'Modified' || f.label == 'Location')
                      LinuxFactRow(f),
                ],
              ),
              if (commands.isNotEmpty) ...[
                const SizedBox(height: LinuxSizes.dialogInset),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: LinuxSizes.cardRadius,
                  runSpacing: LinuxSizes.cardRadius,
                  children: [
                    for (final c in commands)
                      LinuxTextButton(
                        label: c.label(scope),
                        onPressed: () => c.call(scope),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
