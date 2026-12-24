import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/listing_error.dart';
import '../commands/entry_target.dart';
import '../commands/file_actions.dart';
import '../layout_kit/address.dart';
import '../layout_kit/known_folders.dart';
import '../layout_kit/places.dart';
import '../theme/tokens.dart';
import 'explorer_form.dart';
import 'explorer_nav_row_button.dart';
import 'explorer_nav_row_crumbs.dart';
import 'explorer_nav_row_path.dart';
import 'explorer_style.dart';

/// Where [pane] is, as crumbs to click or, once clicked beside them, as text to
/// type. [pathEditRequestProvider] of the pane starts typing too (Ctrl+L).
class ExplorerAddressBar extends ConsumerStatefulWidget {
  const ExplorerAddressBar({
    super.key,
    required this.pane,
    required this.remote,
    required this.path,
    required this.loading,
    required this.isConsole,
    this.onLeave,
  });
  final int pane;
  final Remote? remote;
  final String path;
  final bool loading;
  final bool isConsole;

  /// Typing ended without a mouse click elsewhere: the files should get the
  /// keyboard. Without this it goes back to where it was.
  final VoidCallback? onLeave;

  @override
  ConsumerState<ExplorerAddressBar> createState() => _ExplorerAddressBarState();
}

class _ExplorerAddressBarState extends ConsumerState<ExplorerAddressBar> {
  final _text = TextEditingController();
  final _focus = FocusNode(debugLabel: 'explorer address');
  final _link = LayerLink();
  final _portal = OverlayPortalController()..show();
  bool _editing = false;

  /// Finding out whether there is what was typed.
  bool _looking = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  @override
  void didUpdateWidget(ExplorerAddressBar old) {
    super.didUpdateWidget(old);
    // Another tab, pane or folder: back to crumbs.
    if (old.pane != widget.pane ||
        old.remote != widget.remote ||
        old.path != widget.path ||
        old.isConsole != widget.isConsole) {
      _reset();
    }
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_focusChanged)
      ..dispose();
    _text.dispose();
    super.dispose();
  }

  void _focusChanged() {
    if (_editing && !_focus.hasFocus) setState(_reset);
  }

  void _reset() {
    _editing = _looking = false;
    _problem = null;
  }

  void _edit() {
    if (widget.isConsole) return;
    if (!_editing) {
      _text.text = widget.remote == null
          ? ''
          : addressOf(widget.remote!, widget.path);
      setState(() => _editing = true);
    }
    _text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _text.text.length,
    );
    _focus.requestFocus();
  }

  void _leave() {
    if (!_editing) return;
    setState(_reset);
    final onLeave = widget.onLeave;
    if (onLeave != null) return onLeave();
    _focus.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
  }

  void _submit(String typed) {
    final provider = paneProvider(widget.pane);
    // The address as it was offered: nothing to work out, only to list again.
    final same =
        widget.remote != null &&
        typed == addressOf(widget.remote!, widget.path);
    final (:remote, :path, :problem) = same
        ? (remote: widget.remote, path: widget.path, problem: null)
        : readAddress(
            typed,
            current: widget.remote,
            places: allPlaces(ref),
            topFolders: ref
                .read(knownFoldersProvider)
                .atTop(ref.read(provider)),
          );
    if (problem != null) {
      setState(() => _problem = problem);
      _focus.requestFocus();
      return;
    }
    if (remote == null) {
      _leave();
      return ref.read(provider.notifier).goHome();
    }
    if (same || path.isEmpty) {
      _leave();
      final ctrl = ref.read(provider.notifier);
      unawaited(same ? ctrl.refresh() : ctrl.goTo(remote, path));
      return;
    }
    unawaited(_goIfThere(remote, path));
  }

  /// Goes to the folder [path], or opens it when it is a file. When there is no
  /// such thing, what was typed stays to be put right.
  Future<void> _goIfThere(Remote remote, String path) async {
    final client = ref.read(engineControllerProvider).client;
    final text = _text.text;
    setState(() => _looking = true);
    RcloneFile? there;
    var missing = false;
    if (client != null) {
      final ops = RcApi(client).operations;
      try {
        there = await ops.stat(remote.fs, path);
        // Some remotes hold folders that the one above does not show.
        if (there == null) {
          await ops.listOrNull(remote.fs, path, opt: Remote.namesOpt);
        }
      } catch (e) {
        // Any other failure is told in the place of the files.
        missing = looksLikeMissingFolder('$e');
      }
    }
    // Left, changed or closed meanwhile.
    if (!mounted || !_looking) return;
    if (missing) {
      final name = path.split('/').last;
      setState(() {
        _looking = false;
        if (_text.text != text) return;
        _problem =
            'There is no "$name" there. Check the spelling and try '
            'again.';
      });
      _focus.requestFocus();
      return;
    }
    _leave();
    final ctrl = ref.read(paneProvider(widget.pane).notifier);
    if (there == null || there.isDir) return ctrl.goTo(remote, path);
    final slash = path.lastIndexOf('/');
    final folder = slash < 0 ? '' : path.substring(0, slash);
    await ctrl.goTo(remote, folder);
    if (!mounted) return;
    final now = ref.read(paneProvider(widget.pane));
    final name = path.substring(slash + 1);
    final file = now.entries.where((f) => f.name == name).firstOrNull;
    if (now.remote != remote || now.path != folder || file == null) return;
    ctrl.selectOnly(name);
    await openFileEntry(
      context,
      now,
      EntryLoc(
        file: file,
        parentPath: folder,
        siblings: now.entries,
        visibleSiblings: now.visibleEntries,
      ),
      ref: ref,
      index: widget.pane,
    );
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    _leave();
    return KeyEventResult.handled;
  }

  Widget _field(ExplorerStyle s) => Row(
    children: [
      const SizedBox(width: Space.x3),
      Expanded(
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _key,
          child: Semantics(
            label: 'Address',
            child: TextField(
              controller: _text,
              focusNode: _focus,
              style: TextStyle(fontSize: explorerAddressText, color: s.c.text),
              cursorColor: s.c.text,
              cursorWidth: 1,
              autocorrect: false,
              enableSuggestions: false,
              decoration: null,
              onChanged: (_) {
                if (_problem != null || _looking) {
                  setState(() {
                    _problem = null;
                    _looking = false;
                  });
                }
              },
              // Replaces the default, which would drop focus and the text.
              onEditingComplete: () {},
              onSubmitted: _submit,
              onTapOutside: (_) => _focus.unfocus(),
            ),
          ),
        ),
      ),
      TextFieldTapRegion(
        child: ExplorerChromeButton(
          icon: FluentIcons.dismiss_12_regular,
          tooltip: 'Clear the address',
          width: ExplorerSizing.of(context).smallButton + 2,
          height: ExplorerSizing.of(context).smallButton,
          iconSize: 12,
          muted: true,
          skipTab: true,
          onPressed: () => setState(() {
            _text.clear();
            _problem = null;
          }),
        ),
      ),
      const SizedBox(width: Space.x1),
    ],
  );

  Widget _problemCard(ExplorerStyle s, String problem, double width) =>
      Positioned(
        width: width,
        child: CompositedTransformFollower(
          link: _link,
          showWhenUnlinked: false,
          targetAnchor: Alignment.bottomLeft,
          offset: const Offset(0, 4),
          // Keeps a click here from counting as a click outside the field.
          child: TextFieldTapRegion(
            child: Material(
              color: s.flyout,
              elevation: 8,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Radii.md),
                side: BorderSide(color: s.c.border),
              ),
              child: Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.all(Space.x3),
                  child: Row(
                    children: [
                      Icon(
                        FluentIcons.error_circle_20_regular,
                        size: 16,
                        color: s.c.error,
                      ),
                      const SizedBox(width: Space.x2),
                      Expanded(
                        child: Text(
                          problem,
                          style: TextStyle(fontSize: 12, color: s.c.text),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _console(ExplorerStyle s) => Row(
    children: [
      const SizedBox(width: Space.x3),
      Icon(FluentIcons.window_console_20_regular, size: 16, color: s.c.text),
      const SizedBox(width: Space.x3),
      Text(
        'Console',
        style: TextStyle(fontSize: explorerAddressText, color: s.c.text),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    ref.listen(pathEditRequestProvider(widget.pane), (_, _) => _edit());
    final s = ExplorerStyle.of(context);
    return LayoutBuilder(
      builder: (context, box) => OverlayPortal(
        controller: _portal,
        overlayChildBuilder: (_) => switch (_problem) {
          final problem? when _editing => _problemCard(
            s,
            problem,
            box.maxWidth,
          ),
          _ => const SizedBox.shrink(),
        },
        child: CompositedTransformTarget(
          link: _link,
          child: ExplorerFieldBox(
            focused: _editing,
            error: _problem != null,
            line: _looking || widget.loading && !_editing
                ? ExplorerCreepingLine(
                    key: ValueKey((widget.pane, widget.remote, widget.path)),
                  )
                : null,
            child: widget.isConsole
                ? _console(s)
                : _editing
                ? _field(s)
                : ExplorerTrail(
                    pane: widget.pane,
                    remote: widget.remote,
                    path: widget.path,
                    onEdit: _edit,
                  ),
          ),
        ),
      ),
    );
  }
}
