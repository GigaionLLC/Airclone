import 'dart:async';
import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/listing_error.dart';
import '../commands/app_commands.dart';
import '../commands/primary_key.dart';
import '../layout_kit/address.dart';
import '../layout_kit/known_folders.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/place_drop.dart';
import '../layout_kit/places.dart';
import '../layout_kit/service_logo.dart';
import '../layout_kit/text_size.dart';
import '../op_failure.dart';
import '../overflow_name.dart';
import '../pane_drag.dart' show joinPath;
import 'linux_button.dart';
import 'linux_drag.dart';
import 'linux_header.dart';
import 'linux_icons.dart';
import 'linux_item.dart' show LinuxName, linuxTextSize, linuxTextWidth;
import 'linux_menu.dart';
import 'linux_menus.dart';
import 'linux_path_text.dart';
import 'linux_style.dart';

/// Where [pane] is, part by part. A press on a part above goes there, and one
/// anywhere else makes it a field to type in; so does a change of
/// `pathEditRequestProvider(pane)`.
class LinuxPathField extends ConsumerStatefulWidget {
  const LinuxPathField({super.key, required this.pane});
  final int pane;

  @override
  ConsumerState<LinuxPathField> createState() => _LinuxPathFieldState();
}

class _LinuxPathFieldState extends ConsumerState<LinuxPathField> {
  final _text = TextEditingController();
  final _focus = FocusNode(debugLabel: 'path');
  final _link = LayerLink();
  final _below = OverlayPortalController();

  bool _typing = false;
  List<PathSuggestion> _offers = const [];

  /// The one the arrow keys are on; -1 before they were used.
  int _at = -1;
  String? _problem;

  /// Asks of the engine whether what was typed is there. A new one, or a change
  /// of the text, makes the one before it worthless.
  int _asked = 0;
  bool _asking = false;

  BrowserController get _pane => ref.read(paneProvider(widget.pane).notifier);
  BrowserState get _state => ref.read(paneProvider(widget.pane));

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusMoved);
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_focusMoved)
      ..dispose();
    _text.dispose();
    super.dispose();
  }

  void _focusMoved() {
    // Someone who fetches a path from another window comes back to what they
    // had typed: the keyboard returns by itself.
    if (_typing && !_focus.hasFocus && linuxWindowIsActive()) setState(_stop);
  }

  void _stop() {
    _typing = false;
    _asked++;
    _asking = false;
    _offer(const []);
    _problem = null;
  }

  void _offer(List<PathSuggestion> all) {
    _offers = all;
    _at = -1;
  }

  void _edit() {
    final s = _state;
    if (s.activeIsConsole) return;
    if (!_typing) {
      _text.text = s.remote == null ? '' : addressOf(s.remote!, s.openFolder);
      setState(() => _typing = true);
    }
    _focus.requestFocus();
    _selectAll();
    // The field was not there yet, and chooses for itself when it comes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _typing) _selectAll();
    });
  }

  void _selectAll() => _text.selection = TextSelection(
    baseOffset: 0,
    extentOffset: _text.text.length,
  );

  void _leave() {
    if (!_typing) return;
    setState(_stop);
    linuxFocusFiles(ref, widget.pane);
  }

  void _changed(String typed) => setState(() {
    _asked++;
    _asking = false;
    _problem = null;
    final known = ref.read(knownFoldersProvider);
    _offer(
      typed.isEmpty
          ? const []
          : suggestPaths(
              typed,
              current: _state.remote,
              places: allPlaces(ref),
              home: homePlace(ref),
              foldersIn: (remote, path) => known.known(_state, remote, path),
            ),
    );
  });

  void _take(PathSuggestion s) {
    _text.value = TextEditingValue(
      text: s.text,
      selection: TextSelection.collapsed(offset: s.text.length),
    );
    _changed(s.text);
    _focus.requestFocus();
  }

  void _submit() {
    final typed = _text.text;
    if (_at >= 0) return _take(_offers[_at]);
    if (takesSuggestion(typed, _offers, current: _state.remote)) {
      return _take(_offers.first);
    }
    unawaited(_go(typed));
  }

  void _say(String problem) {
    setState(() {
      _asking = false;
      _offer(const []);
      _problem = problem;
    });
    _focus.requestFocus();
  }

  Future<void> _go(String typed) async {
    final here = _state;
    if (here.remote != null &&
        typed == addressOf(here.remote!, here.openFolder)) {
      return _leave();
    }
    final (:remote, :path, :problem) = readTyped(ref, typed, from: here);
    if (problem != null) return _say(problem);
    if (remote == null) {
      _leave();
      return _pane.goHome();
    }
    final tab = _pane.currentTab;
    final ask = ++_asked;
    setState(() {
      _asking = true;
      _offer(const []);
    });
    final (:found, problem: missing) = await _find(remote, path);
    if (!mounted ||
        !_typing ||
        ask != _asked ||
        !identical(tab, _pane.currentTab)) {
      return;
    }
    if (found == null) return _say(missing!);
    final open = found.isDir ? found.path : _parentOf(found.path);
    _leave();
    final pane = _pane;
    final now = _state;
    if (now.remote != remote || now.openFolder != open) {
      final going = pane.goTo(remote, open);
      final visit = pane.place.visit;
      await going;
      // The user went on meanwhile.
      if (!mounted ||
          !identical(tab, pane.currentTab) ||
          pane.place.visit != visit) {
        return;
      }
    }
    if (!found.isDir) _select(open, found.path.split('/').last);
  }

  /// Selects the file that was typed, unless the user picked something since.
  void _select(String folder, String name) {
    final s = _state;
    if (s.openFolder != folder || s.search.inSubfolders) return;
    final files = s.childrenOf(folder) ?? const <RcloneFile>[];
    if (!s.shownIn(folder, files).any((f) => f.name == name)) return;
    _pane
      ..rememberPlace(_pane.place.visit, focused: name)
      ..selectOnly(name);
    linuxFocusFiles(ref, widget.pane);
  }

  static String _parentOf(String path) =>
      path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';

  /// What is at [path], from what is known or else from the folder it is in. A
  /// folder nobody may look into can still be opened itself, such as a bucket.
  Future<({({String path, bool isDir})? found, String? problem})> _find(
    Remote remote,
    String path,
  ) async {
    ({({String path, bool isDir})? found, String? problem}) at(
      String path, {
      bool isDir = true,
    }) => (found: (path: path, isDir: isDir), problem: null);
    if (path.isEmpty) return at('');
    final folder = _parentOf(path);
    final name = path.split('/').last;

    ({({String path, bool isDir})? found, String? problem})? among(
      Iterable<RcloneFile> files,
    ) {
      final real = findName(remote, files.map((f) => f.name), name);
      if (real == null) return null;
      // An object store may have both; the folder is what can be opened.
      return at(
        joinPath(folder, real),
        isDir: files.any((f) => f.name == real && f.isDir),
      );
    }

    final s = _state;
    final known = ref.read(knownFoldersProvider);
    if (s.remote == remote && s.knownNamesIn(folder) != null) {
      if (among(s.childrenOf(folder)!) case final hit?) return hit;
    }
    if (known.known(s, remote, folder)?.contains(name) ?? false) {
      return at(path);
    }
    final where = addressOf(remote, folder);
    final client = ref.read(engineControllerProvider).client;
    if (client == null) {
      return (found: null, problem: 'The engine is not ready yet.');
    }
    final files = RcApi(client).operations;
    try {
      final all = await files.list(remote.listFs, folder, opt: Remote.listOpt);
      return among(all) ??
          (
            found: null,
            problem:
                'There is no "${displayName(name)}" in ${displayName(where)}.',
          );
    } catch (_) {
      try {
        await files.list(remote.listFs, path, opt: Remote.listOpt);
        return at(path);
      } catch (e) {
        return (
          found: null,
          problem: looksLikeMissingFolder('$e')
              ? 'There is no ${displayName(addressOf(remote, path))}.'
              : '${displayName(addressOf(remote, path))} could not be opened: ${failureReason(e)}',
        );
      }
    }
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent || _text.value.isComposingRangeValid) {
      return KeyEventResult.ignored;
    }
    switch (e.logicalKey) {
      case LogicalKeyboardKey.escape:
        _leave();
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        // Held down it would take the suggestion and go there at once.
        if (e is KeyDownEvent) _submit();
      case LogicalKeyboardKey.arrowDown when _offers.isNotEmpty:
        setState(() => _at = (_at + 1) % _offers.length);
      case LogicalKeyboardKey.arrowUp when _offers.isNotEmpty:
        setState(() => _at = _at <= 0 ? _offers.length - 1 : _at - 1);
      case LogicalKeyboardKey.tab
          when _offers.isNotEmpty && !HardwareKeyboard.instance.isShiftPressed:
        _take(_offers[max(0, _at)]);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Widget _field(LinuxStyle s, double width) {
    final small = width < LinuxSizes.searchLeast;
    return Row(
      children: [
        const SizedBox(width: LinuxSizes.pathText),
        Expanded(
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _key,
            child: Semantics(
              label: 'Path',
              child: TextField(
                controller: _text,
                focusNode: _focus,
                style: s.body,
                cursorColor: s.color.text,
                cursorWidth: 1,
                autocorrect: false,
                enableSuggestions: false,
                // Whatever way the window reads, a path reads this way.
                textDirection: TextDirection.ltr,
                textInputAction: TextInputAction.go,
                keyboardType: TextInputType.url,
                decoration: null,
                onChanged: _changed,
                // Replaces the default, which drops the focus and the text.
                onEditingComplete: _submit,
                onTapOutside: (_) => _focus.unfocus(),
              ),
            ),
          ),
        ),
        if (_asking)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: SizedBox.square(
              dimension: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                semanticsLabel: 'Looking for it',
              ),
            ),
          ),
        if (!small)
          TextFieldTapRegion(
            child: LinuxButton(
              glyph: Glyph.chevronRight,
              label: 'Go there',
              tooltip: 'Go there (Enter)',
              width: LinuxSizes.searchWidth,
              onPressed: _submit,
            ),
          ),
        TextFieldTapRegion(
          child: LinuxButton(
            glyph: Glyph.close,
            label: 'Cancel',
            tooltip: 'Cancel (Esc)',
            iconSize: 12,
            width: LinuxSizes.folderMenuWidth,
            onPressed: _leave,
          ),
        ),
      ],
    );
  }

  /// Under the field: what was typed may be one of these, or why it leads
  /// nowhere.
  Widget _card(BuildContext context, double width) {
    final s = LinuxStyle.of(context);
    final problem = _problem;
    return Positioned(
      width: width,
      child: CompositedTransformFollower(
        link: _link,
        showWhenUnlinked: false,
        targetAnchor: Alignment.bottomLeft,
        // A press here is not one beside the field.
        child: TextFieldTapRegion(
          child: Container(
            decoration: BoxDecoration(
              color: s.color.menu,
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(LinuxSizes.cardRadius),
              ),
              border: s.lines ? Border.all(color: s.color.text) : null,
              boxShadow: s.shadow,
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              type: MaterialType.transparency,
              textStyle: DefaultTextStyle.of(context).style.merge(s.body),
              child: problem != null
                  ? Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: const EdgeInsets.all(LinuxSizes.pathText),
                        child: Row(
                          children: [
                            LinuxIcon(Glyph.error, color: s.color.dangerText),
                            const SizedBox(width: LinuxSizes.pathText),
                            Expanded(
                              child: Text(displayText(problem), style: s.body),
                            ),
                          ],
                        ),
                      ),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: LinuxSizes.menuPadding),
                        for (final (i, offer) in _offers.indexed)
                          _offerRow(s, i, offer),
                        const SizedBox(height: LinuxSizes.menuPadding),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _offerRow(LinuxStyle s, int i, PathSuggestion offer) => Semantics(
    selected: i == _at,
    child: InkWell(
      canRequestFocus: false,
      hoverColor: s.color.menuHover,
      splashFactory: NoSplash.splashFactory,
      onTap: () => _take(offer),
      // A long name goes on below: the end tells remotes apart.
      child: Container(
        constraints: BoxConstraints(minHeight: s.size.suggestion),
        color: i == _at ? s.color.menuHover : null,
        padding: const EdgeInsets.symmetric(
          horizontal: LinuxSizes.pathText,
          vertical: 4,
        ),
        alignment: Alignment.centerLeft,
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(text: offer.head, style: s.second),
              TextSpan(text: '${displayName(offer.name)}${offer.tail}'),
            ],
          ),
          textDirection: TextDirection.ltr,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final provider = paneProvider(widget.pane);
    ref.listen(pathEditRequestProvider(widget.pane), (_, _) => _edit());
    ref.listen(provider, (was, now) {
      if (was == null ||
          was.remote == now.remote && was.openFolder == now.openFolder) {
        return;
      }
      // What was listed is what can be offered later.
      ref.read(knownFoldersProvider).remember(was);
      if (_typing) setState(_stop);
    });
    final (remote, folder, console) = ref.watch(
      provider.select((p) => (p.remote, p.openFolder, p.activeIsConsole)),
    );
    final s = LinuxStyle.of(context);
    final below = _typing && (_offers.isNotEmpty || _problem != null);
    if (below != _below.isShowing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final show = _typing && (_offers.isNotEmpty || _problem != null);
        show ? _below.show() : _below.hide();
      });
    }
    return LayoutBuilder(
      builder: (context, box) => OverlayPortal(
        controller: _below,
        overlayChildBuilder: (context) => _card(context, box.maxWidth),
        child: CompositedTransformTarget(
          link: _link,
          child: Container(
            height: s.size.button,
            clipBehavior: Clip.antiAlias,
            foregroundDecoration:
                linuxFrame(s, _typing) ??
                (s.lines
                    ? BoxDecoration(
                        border: Border.all(color: s.color.text),
                        borderRadius: BorderRadius.circular(LinuxSizes.radius),
                      )
                    : null),
            decoration: BoxDecoration(
              color: s.field,
              borderRadius: BorderRadius.circular(LinuxSizes.radius),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: _typing
                  ? _field(s, box.maxWidth)
                  : Row(
                      children: [
                        Expanded(
                          child: _isShort(context, box.maxWidth)
                              ? _ShortTrail(
                                  key: ValueKey((remote, folder)),
                                  pane: widget.pane,
                                  remote: remote,
                                  folder: folder,
                                  console: console,
                                  onEdit: _edit,
                                )
                              : _Trail(
                                  key: ValueKey((remote, folder)),
                                  pane: widget.pane,
                                  remote: remote,
                                  folder: folder,
                                  console: console,
                                  onEdit: _edit,
                                ),
                        ),
                        if (remote != null) const LinuxFolderMenuButton(),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A finger cannot use names that are cut to a few letters: on a phone, and on a
/// tablet that is held upright, where [width] is little.
bool _isShort(BuildContext context, double width) {
  final look = LinuxScope.of(context);
  return look.input == LinuxInput.touch &&
      (look.narrow || width < 400 * textScaleOf(context));
}

/// Where one is, on a phone: the open folder, and under it the remote, whole
/// where two small lines are enough for that. A tap types a path; held, it has
/// the folders above.
class _ShortTrail extends ConsumerWidget {
  const _ShortTrail({
    super.key,
    required this.pane,
    required this.remote,
    required this.folder,
    required this.console,
    required this.onEdit,
  });
  final int pane;
  final Remote? remote;
  final String folder;
  final bool console;
  final VoidCallback onEdit;

  static const _small = 11.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = LinuxStyle.of(context);
    final remote = this.remote;
    final names = [
      for (final n in folder.split('/'))
        if (n.isNotEmpty) n,
    ];
    final last = remote == null
        ? (console ? 'Console' : linuxPlaces)
        : names.lastOrNull ?? remote.name;
    final under = names.isEmpty ? null : remote?.name;
    void above(Offset at) {
      if (remote == null || names.isEmpty) return;
      showLinuxMenuRows(
        context,
        [
          for (var i = names.length - 2; i >= -1; i--)
            KitMenuItem(
              label: displayName(i < 0 ? remote.name : names[i]),
              onSelected: () => ref
                  .read(paneProvider(pane).notifier)
                  .goTo(remote, pathAtCrumb(names, i)),
            ),
        ],
        title: 'Folders above',
        at: at,
      );
    }

    final title = s.text(bold: true).copyWith(height: 1.15);
    final small = s
        .text(size: _small, color: s.color.second)
        .copyWith(height: 1.15);
    return Semantics(
      button: !console,
      header: true,
      label: displayName(under == null ? last : '$last, in $under'),
      hint: console ? null : 'Type a path',
      onTap: console ? null : onEdit,
      onLongPress: names.isEmpty
          ? null
          : () => above(linuxPlaceOf(context).bottomLeft),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: console ? null : onEdit,
        onLongPressStart: (d) => above(d.globalPosition),
        child: Padding(
          padding: const EdgeInsetsDirectional.only(start: LinuxSizes.pathText),
          child: LayoutBuilder(
            builder: (context, box) {
              /// Whole on as many lines as there is height for.
              Widget name(String text, TextStyle style, double height) {
                final wide = linuxTextWidth(
                  context,
                  text,
                  style.copyWith(
                    fontSize: OverflowName.smallerSize(style.fontSize!),
                  ),
                );
                final line = linuxTextSize(context, 'Ag', style).height;
                final lines = (wide * 1.08 / max(1, box.maxWidth)).ceil();
                return lines <= 1 || lines * line <= height
                    ? OverflowName(text, style: style)
                    : LinuxName(text, ofRemote: true, style: style);
              }

              final first = linuxTextSize(context, 'Ag', title).height;
              return Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: under == null
                    ? [
                        if (remote == null)
                          LinuxName(last, style: title)
                        else
                          name(last, title, box.maxHeight),
                      ]
                    : [
                        LinuxName(last, style: title),
                        name(under, small, box.maxHeight - first),
                      ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The parts of the path. The remote stays at its start. When the rest is too
/// long it scrolls, and starts with the open folder in sight.
class _Trail extends ConsumerStatefulWidget {
  const _Trail({
    super.key,
    required this.pane,
    required this.remote,
    required this.folder,
    required this.console,
    required this.onEdit,
  });
  final int pane;
  final Remote? remote;
  final String folder;
  final bool console;
  final VoidCallback onEdit;

  @override
  ConsumerState<_Trail> createState() => _TrailState();
}

class _TrailState extends ConsumerState<_Trail> {
  /// Counted from the end, where the open folder is: it stays in sight when the
  /// window gets smaller.
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _wheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || !_scroll.hasClients) return;
    final most = _scroll.position.maxScrollExtent;
    if (most <= 0) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      final by = e.scrollDelta.dy + e.scrollDelta.dx;
      _scroll.jumpTo((_scroll.offset - by).clamp(0.0, most));
    });
  }

  Glyph _glyph(Remote remote) {
    for (final p in [
      ...ref.watch(drivePlacesProvider),
      ...ref.watch(locationPlacesProvider),
    ]) {
      if (p.remote == remote && p.path.isEmpty) return linuxPlaceGlyph(p);
    }
    return linuxFolderGlyph(remote, '');
  }

  /// Nothing is cut hard at an edge that hides more of the path.
  Widget _faded(Widget child) => ListenableBuilder(
    listenable: _scroll,
    builder: (context, child) {
      final at = _scroll.hasClients && _scroll.position.hasContentDimensions
          ? _scroll.position
          : null;
      final start = at != null && at.pixels < at.maxScrollExtent - .5;
      final end = at != null && at.pixels > .5;
      final ltr = Directionality.of(context) == TextDirection.ltr;
      Color ink(bool hidden) => hidden ? Colors.transparent : Colors.black;
      return ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) {
          final part = min(.4, LinuxSizes.pathFade / max(1, r.width));
          return LinearGradient(
            colors: [
              ink(ltr ? start : end),
              Colors.black,
              Colors.black,
              ink(ltr ? end : start),
            ],
            stops: [0, part, 1 - part, 1],
          ).createShader(r);
        },
        child: child,
      );
    },
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final remote = widget.remote;
    final names = [
      for (final n in widget.folder.split('/'))
        if (n.isNotEmpty) n,
    ];
    final last = remote == null
        ? (widget.console ? 'Console' : linuxPlaces)
        : names.lastOrNull ?? remote.name;
    final glyph = remote != null
        ? _glyph(remote)
        : widget.console
        ? Glyph.console
        : Glyph.network;
    // What the open folder needs beside a long name of the remote.
    final here =
        linuxTextWidth(context, last, s.text(bold: true)) +
        2 * _pad +
        LinuxSizes.pathText;
    return MouseRegion(
      cursor: widget.console ? MouseCursor.defer : SystemMouseCursors.text,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: widget.onEdit,
        child: Listener(
          onPointerSignal: _wheel,
          child: LayoutBuilder(
            builder: (context, all) => Row(
              children: [
                // The folders in the middle give way first, and the remote last.
                if (remote != null && names.isNotEmpty) ...[
                  const SizedBox(width: LinuxSizes.pathText - _pad),
                  _Parent(
                    pane: widget.pane,
                    glyph: glyph,
                    name: remote.name,
                    remote: remote,
                    path: '',
                    room: max(
                      24,
                      max(all.maxWidth * .5, all.maxWidth - here) -
                          LinuxSizes.pathText -
                          4 * _pad,
                    ),
                  ),
                  _slash(s),
                ],
                Expanded(child: _folders(s, remote, names, last, glyph)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _folders(
    LinuxStyle s,
    Remote? remote,
    List<String> names,
    String last,
    Glyph glyph,
  ) => LayoutBuilder(
    builder: (context, box) {
      // One name never takes more than there is.
      final beside = names.isEmpty
          ? 2 * LinuxSizes.pathText
          : _pad + LinuxSizes.pathText;
      final room = max(24.0, box.maxWidth - beside);
      return NotificationListener<ScrollMetricsNotification>(
        onNotification: (_) {
          // The fade follows a window that changes its size.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() {});
          });
          return true;
        },
        child: _faded(
          SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            reverse: true,
            primary: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: box.maxWidth),
              child: Row(
                children: [
                  if (names.isEmpty)
                    const SizedBox(width: LinuxSizes.pathText - _pad),
                  if (remote != null)
                    for (var i = 0; i < names.length - 1; i++) ...[
                      _Parent(
                        pane: widget.pane,
                        glyph: null,
                        name: names[i],
                        remote: remote,
                        path: pathAtCrumb(names, i),
                        room: room,
                      ),
                      _slash(s),
                    ],
                  _Here(
                    name: last,
                    glyph: names.isEmpty ? glyph : null,
                    remote: remote,
                    room: room,
                    onEdit: widget.console ? null : widget.onEdit,
                  ),
                  const SizedBox(width: LinuxSizes.pathText - _pad),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _slash(LinuxStyle s) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: _pad),
    child: ExcludeSemantics(child: Text('/', style: s.second)),
  );
}

/// On both sides of a name, inside what can be pressed.
const double _pad = 6;

/// A name with its icon, no wider than [room]. One that does not fit loses its
/// middle: remotes often differ only at the end.
///
/// Only the first part, which is the remote, has a [glyph].
Widget _name(
  LinuxStyle s,
  String name,
  Glyph? glyph,
  Remote? remote,
  double room,
  Color ink,
) => ConstrainedBox(
  constraints: BoxConstraints(maxWidth: room),
  child: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (glyph != null) ...[
        ServiceLogo(remote, child: LinuxIcon(glyph, color: ink)),
        const SizedBox(width: _pad),
      ],
      Flexible(
        child: LinuxName(
          name,
          ofRemote: glyph != null,
          style: s.text(color: ink, bold: true),
        ),
      ),
    ],
  ),
);

/// The folder that is open. It has no menu; a press edits the path.
class _Here extends StatefulWidget {
  const _Here({
    required this.name,
    required this.glyph,
    required this.remote,
    required this.room,
    required this.onEdit,
  });
  final String name;
  final Glyph? glyph;
  final Remote? remote;
  final double room;
  final VoidCallback? onEdit;

  @override
  State<_Here> createState() => _HereState();
}

class _HereState extends State<_Here> {
  bool _keys = false;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    return Semantics(
      button: widget.onEdit != null,
      label: displayName(widget.name),
      hint: widget.onEdit == null ? null : 'Type a path',
      excludeSemantics: true,
      onTap: widget.onEdit,
      child: FocusableActionDetector(
        enabled: widget.onEdit != null,
        mouseCursor: MouseCursor.defer,
        onShowFocusHighlight: (on) => setState(() => _keys = on),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => widget.onEdit?.call(),
          ),
        },
        child: Container(
          foregroundDecoration: linuxFrame(s, _keys),
          padding: const EdgeInsets.all(_pad),
          child: _name(
            s,
            widget.name,
            widget.glyph,
            widget.remote,
            widget.room,
            s.color.text,
          ),
        ),
      ),
    );
  }
}

/// A folder above the open one. It opens, has a menu, and takes files.
class _Parent extends ConsumerStatefulWidget {
  const _Parent({
    required this.pane,
    required this.glyph,
    required this.name,
    required this.remote,
    required this.path,
    required this.room,
  });
  final int pane;
  final Glyph? glyph;
  final String name;
  final Remote remote;
  final String path;
  final double room;

  @override
  ConsumerState<_Parent> createState() => _ParentState();
}

class _ParentState extends ConsumerState<_Parent> {
  bool _keys = false;
  bool _hover = false;

  CommandScope get _scope => CommandScope(
    context,
    ref,
    pane: widget.pane,
    place: CommandPlace(PlaceKind.favorite, widget.remote, path: widget.path),
  );

  void _open() => primaryPressed()
      ? AppCommands.openNewTab.call(_scope)
      : AppCommands.open.call(_scope);

  void _menu(Offset at) => showLinuxMenuRows(
    context,
    linuxMenuRows(_scope, [
      [AppCommands.open, AppCommands.openNewTab],
      [AppCommands.getInfo],
    ]),
    at: at,
  );

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    final menu =
        e.logicalKey == LogicalKeyboardKey.contextMenu ||
        e.logicalKey == LogicalKeyboardKey.f10 &&
            HardwareKeyboard.instance.isShiftPressed;
    if (e is! KeyDownEvent || !menu) return KeyEventResult.ignored;
    _menu(linuxPlaceOf(context).bottomLeft);
    return KeyEventResult.handled;
  }

  void _focused(bool on) {
    setState(() => _keys = on);
    if (on) Scrollable.ensureVisible(context, alignment: .5);
  }

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    return KitPlaceDropArea(
      place: KitPlace(
        kind: KitPlaceKind.folder,
        remote: widget.remote,
        path: widget.path,
        label: displayName(widget.name),
      ),
      borderRadius: BorderRadius.circular(LinuxSizes.radius),
      highlight: s.color.dropFrame,
      label: LinuxDropLabel.new,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _key,
        child: Semantics(
          button: true,
          label: displayName(widget.name),
          excludeSemantics: true,
          onTap: _open,
          child: FocusableActionDetector(
            mouseCursor: SystemMouseCursors.click,
            onShowFocusHighlight: _focused,
            onShowHoverHighlight: (on) => setState(() => _hover = on),
            actions: {
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) => _open(),
              ),
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _open,
              onTertiaryTapUp: (_) => AppCommands.openNewTab.call(_scope),
              onSecondaryTapUp: (d) => _menu(d.globalPosition),
              onLongPressStart: (d) => _menu(d.globalPosition),
              child: Container(
                foregroundDecoration: linuxFrame(s, _keys),
                padding: const EdgeInsets.all(_pad),
                child: _name(
                  s,
                  widget.name,
                  widget.glyph,
                  widget.remote,
                  widget.room,
                  _hover ? s.color.text : s.color.second,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
