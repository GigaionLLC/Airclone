import 'dart:async';
import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/device_form.dart';
import '../../state/engine_controller.dart';
import '../commands/app_commands.dart';
import '../commands/window_scope.dart';
import '../go_to_folder_dialog.dart';
import '../layout_kit/address.dart';
import '../layout_kit/places.dart';
import '../layout_kit/service_logo.dart';
import '../layout_kit/text_size.dart';
import '../pane_drag.dart' show joinPath;
import 'mac_button.dart';
import 'mac_icons.dart';
import 'mac_item.dart';
import 'mac_menus.dart';
import 'mac_place_drop.dart';
import 'mac_region.dart';
import 'mac_style.dart';
import 'mac_toolbar.dart' show macHomeGlyph, macHomeOn;
import 'mac_touch_form.dart';

/// The pane whose path bar is a text field now, or null.
final macPathEditingProvider = StateProvider<int?>((_) => null);

/// Go to Folder, for `macSpec`: the path bar becomes a text field, and is shown
/// for that long if it was hidden. A narrow window has none, and under fingers the
/// keyboard on the screen would cover it: these ask in a dialog.
void macGoToFolder(CommandScope s) {
  if (macIsCompact(s.ref) || macIsTouch(s.ref)) {
    unawaited(showGoToFolderDialog(s.context, s.ref, s.pane));
    return;
  }
  if (s.state.activeIsConsole) return;
  s.ref.read(macPathEditingProvider.notifier).state = s.pane;
}

/// Where the path bar leads: the folder, and behind it the one [item] that is
/// selected in there. A folder that is open in a column of its own is not an
/// item but the end of [folder].
typedef MacTrail = ({Remote? remote, String folder, RcloneFile? item});

MacTrail macTrail(BrowserState s) {
  final remote = s.remote;
  MacTrail at(String folder, [RcloneFile? item]) =>
      (remote: remote, folder: folder, item: item);
  if (remote == null || s.activeIsConsole) {
    return (remote: null, folder: '', item: null);
  }
  final search = s.search;
  if (search.inSubfolders) {
    final hit = search.selectedHit;
    return hit == null ? at(s.openFolder) : at(hit.parentPath, hit.entry);
  }
  if (s.selectionCount != 1) return at(s.openFolder);
  if (!s.viewMode.byPath) return at(s.path, s.selectedEntries.firstOrNull);
  final path = s.tree.selected.single;
  if (path == s.openFolder) return at(path);
  final parent = parentOf(path);
  final name = leafOf(path);
  final item = s.childrenOf(parent)?.where((f) => f.name == name).firstOrNull;
  return item == null ? at(s.openFolder) : at(parent, item);
}

/// Shows [folder] of the remote that is open in [pane], and puts the keyboard
/// there. In columns that are open already, only those behind it go away.
void _goTo(WidgetRef ref, int pane, Remote remote, String folder) {
  final ctrl = ref.read(paneProvider(pane).notifier);
  final s = ref.read(paneProvider(pane));
  if (s.viewMode == ViewMode.columns &&
      !s.search.inSubfolders &&
      s.columnPaths.contains(folder)) {
    ctrl
      ..closeColumnsAfter(folder)
      ..clearSelection();
  } else if (folder != s.openFolder || s.search.inSubfolders) {
    unawaited(ctrl.goTo(remote, folder));
  }
  macFocusFiles(ref, pane: pane);
}

/// Opens [path] in [pane]. One that is a file opens its folder, with the file
/// selected there.
Future<void> macGoToFile(
  WidgetRef ref,
  int pane,
  Remote remote,
  String path,
) async {
  final ctrl = ref.read(paneProvider(pane).notifier);
  final tab = ctrl.currentTab;
  final folder = parentOf(path);
  final going = ctrl.goTo(remote, folder);
  final visit = ctrl.place.visit;
  await going;
  final s = ref.read(paneProvider(pane));
  // Somewhere else by now, or something else was selected meanwhile: a file
  // nobody picked must not be under the Delete key.
  if (!identical(ctrl.currentTab, tab) ||
      ctrl.place.visit != visit ||
      s.openFolder != folder ||
      s.hasSelection ||
      macIsSearch(s)) {
    return;
  }
  final name = leafOf(path);
  if (!s.shownIn(folder, s.openEntries).any((f) => f.name == name)) return;
  s.viewMode.byPath
      ? ctrl.selectTreeOnly(joinPath(folder, name))
      : ctrl.selectOnly(name);
}

bool macIsSearch(BrowserState s) =>
    s.search.inSubfolders || s.filter.trim().isNotEmpty;

/// Where [pane], or the active one, is: part by part, with what is selected at
/// the end. A press goes there, files can be dropped on a part, and each has the
/// menu of its folder.
class MacPathBar extends ConsumerWidget {
  const MacPathBar({super.key, this.pane});

  /// Null follows the active pane. In a split each side has one of its own.
  final int? pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final int pane = this.pane ?? ref.watch(activePaneProvider);
    final editing = ref.watch(macPathEditingProvider) == pane;
    final console = ref.watch(
      paneProvider(pane).select((p) => p.activeIsConsole),
    );
    return Container(
      height: s.size.bar,
      decoration: BoxDecoration(
        color: s.bar,
        border: Border(top: BorderSide(color: s.barLine)),
      ),
      child: console
          ? const SizedBox.expand()
          : editing
          ? _Field(key: ValueKey(pane), pane: pane)
          : _Trail(pane: pane),
    );
  }
}

/// One part: its full width, and its width as an icon.
typedef _Part = ({
  String label,
  Glyph glyph,
  RcloneFile? item,
  String folder,
  double full,
  double small,
});

class _Trail extends ConsumerWidget {
  const _Trail({required this.pane});
  final int pane;

  static const double _arrow = 10;
  static const double _pad = 4;

  /// The last one and the remote are not cut shorter than this. A longer path scrolls.
  static const double _least = 72;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final MacTrail(:remote, :folder, :item) = ref.watch(
      paneProvider(pane).select(macTrail),
    );
    final device = ref.watch(deviceFormProvider);
    final icon = 14 * textScaleOf(context);
    final finger = s.size.input == MacInput.touch ? MacSizes.finger : 0.0;
    final names = [
      for (final n in folder.split('/'))
        if (n.isNotEmpty) n,
    ];
    _Part part(String label, Glyph glyph, String folder, [RcloneFile? item]) =>
        (
          label: displayName(label),
          glyph: glyph,
          item: item,
          folder: folder,
          full: max(
            finger,
            icon +
                3 * _pad +
                macTextWidth(
                  context,
                  displayName(label),
                  s.smallText,
                ).ceilToDouble() +
                1,
          ),
          small: max(finger, icon + 2 * _pad),
        );
    final parts = [
      if (remote == null)
        part(macHomeOn(device), macHomeGlyph(device), '')
      else ...[
        part(remote.name, macFolderGlyph(remote, ''), ''),
        for (var i = 0; i < names.length; i++)
          part(names[i], Glyph.folder, pathAtCrumb(names, i)),
        if (item != null)
          part(
            item.name,
            item.isDir ? Glyph.folder : Glyph.file,
            joinPath(folder, item.name),
            item,
          ),
      ],
    ];
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Path',
      child: LayoutBuilder(
        builder: (context, box) {
          final room = box.maxWidth - 2 * MacSizes.toolbarGap;
          final last = parts.length - 1;
          final widths = [for (final p in parts) p.full];
          double sum() =>
              widths.fold(last * _arrow, (all, width) => all + width);
          // The middle gives way first, then the end, and the remote only when
          // nothing else is left.
          for (var i = 1; i < last; i++) {
            if (sum() <= room) break;
            widths[i] = parts[i].small;
          }
          for (final i in {last, 0}) {
            final over = sum() - room;
            if (over <= 0) break;
            widths[i] = max(min(_least, widths[i]), widths[i] - over);
          }
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            primary: false,
            // Its end is what matters.
            reverse: true,
            padding: const EdgeInsets.symmetric(
              horizontal: MacSizes.toolbarGap,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: max(0, room)),
              child: Row(
                children: [
                  for (final (i, p) in parts.indexed) ...[
                    if (i > 0)
                      ExcludeSemantics(
                        child: MacIcon(
                          Glyph.chevronRight,
                          size: _arrow,
                          color: s.barText,
                        ),
                      ),
                    SizedBox(
                      width: widths[i],
                      child: _part(
                        context,
                        ref,
                        remote,
                        p,
                        icon: icon,
                        whole: widths[i] >= p.full,
                        named: widths[i] > p.small || widths[i] >= p.full,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _part(
    BuildContext context,
    WidgetRef ref,
    Remote? remote,
    _Part p, {
    required double icon,
    required bool whole,
    required bool named,
  }) {
    final s = MacStyle.of(context);
    final file = p.item != null && !p.item!.isDir;
    final place = remote == null || file
        ? null
        : KitPlace(
            kind: p.folder.isEmpty && !remote.isLocal
                ? KitPlaceKind.remote
                : KitPlaceKind.folder,
            remote: remote,
            path: p.folder,
            label: p.label,
          );
    void menu(BuildContext context, Rect at) => unawaited(
      p.item != null
          // It is what is selected.
          ? showMacMenu(
              context,
              MacMenu.item,
              CommandScope(context, ref, pane: pane),
              at: at.topLeft,
            )
          : showMacMenu(
              context,
              MacMenu.place,
              CommandScope(context, ref, pane: pane, place: macPlace(place!)),
              at: at.topLeft,
            ),
    );
    return MacPlaceDropArea(
      place: place,
      borderRadius: BorderRadius.circular(MacSizes.pillRadius),
      child: MacPressable(
        label: p.label,
        tooltip: whole ? null : p.label,
        onPressed: place == null
            ? null
            : () => _goTo(ref, pane, remote!, p.folder),
        onMenu: remote == null ? null : menu,
        child: SizedBox(
          // All of the height of the bar, under fingers.
          height: s.size.input == MacInput.touch ? s.size.bar - 1 : null,
          child: Row(
            children: [
              const SizedBox(width: _pad),
              p.item == null
                  ? ServiceLogo(
                      remote,
                      path: p.folder,
                      child: MacIcon(
                        p.glyph,
                        size: icon,
                        color: s.favoriteIcon,
                      ),
                    )
                  : MacFileIcon(file: p.item!, size: icon),
              if (named) ...[
                const SizedBox(width: _pad),
                Expanded(
                  // The end of its name is what tells a remote from others.
                  child: p.folder.isEmpty && p.item == null
                      ? MacName(p.label, style: s.smallText)
                      : Text(
                          p.label,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: s.smallText,
                        ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The path as text, all of it selected.
class _Field extends ConsumerStatefulWidget {
  const _Field({super.key, required this.pane});
  final int pane;

  @override
  ConsumerState<_Field> createState() => _FieldState();
}

class _FieldState extends ConsumerState<_Field> {
  late final BrowserState _from = ref.read(paneProvider(widget.pane));
  late final Object _tab = ref
      .read(paneProvider(widget.pane).notifier)
      .currentTab;
  late final _text = TextEditingController(
    text: _from.remote == null
        ? ''
        : addressOf(_from.remote!, _from.openFolder),
  );
  final _focus = FocusNode(debugLabel: 'path');
  late final _editing = ref.read(macPathEditingProvider.notifier);
  String? _problem;

  /// The remote is asked whether it is a file.
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    _text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _text.text.length,
    );
    _focus
      ..addListener(_focusChanged)
      ..requestFocus();
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_focusChanged)
      ..dispose();
    _text.dispose();
    super.dispose();
  }

  bool _had = false;
  void _focusChanged() {
    if (_focus.hasFocus) {
      _had = true;
    } else if (_had && !_asking) {
      _close();
    }
  }

  void _close() {
    if (mounted && _editing.state == widget.pane) _editing.state = null;
  }

  void _leave() {
    _close();
    macFocusFiles(ref, pane: widget.pane);
  }

  Future<void> _go(String typed) async {
    if (_asking) return;
    final to = readTyped(ref, typed, from: _from);
    final remote = to.remote;
    if (to.problem case final why?) {
      setState(() => _problem = why);
      _focus.requestFocus();
      return;
    }
    final ctrl = ref.read(paneProvider(widget.pane).notifier);
    if (remote == null) {
      _leave();
      return ctrl.goHome();
    }
    // A slash at the end says that it is a folder.
    final mayBeFile =
        to.path.isNotEmpty &&
        !typed.endsWith('/') &&
        !(remote.isLocal && typed.endsWith(r'\')) &&
        !(remote == _from.remote && _from.columnPaths.contains(to.path));
    var isFile = false;
    if (mayBeFile) {
      setState(() => _asking = true);
      isFile = await _isFile(remote, to.path);
      // Given up, or another tab: what was typed was for the one before.
      if (!mounted || !identical(ctrl.currentTab, _tab)) return;
      setState(() => _asking = false);
    }
    final window = windowOf(context, ref).ref;
    _leave();
    unawaited(
      isFile
          ? macGoToFile(window, widget.pane, remote, to.path)
          : ctrl.goTo(remote, to.path),
    );
  }

  /// Not knowing counts as a folder: the listing then says what is wrong.
  Future<bool> _isFile(Remote remote, String path) async {
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return false;
    try {
      final found = await RcApi(client).operations
          .stat(remote.listFs, path)
          .timeout(const Duration(seconds: 8));
      return found != null && !found.isDir;
    } catch (_) {
      return false;
    }
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    _leave();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    // Another tab or folder: back to the parts.
    ref.listen(
      paneProvider(widget.pane).select((p) => (p.remote, p.openFolder)),
      (_, _) => _close(),
    );
    return Row(
      children: [
        const SizedBox(width: MacSizes.toolbarGap),
        Text('Go to', style: s.smallText),
        const SizedBox(width: MacSizes.toolbarGap),
        Expanded(
          flex: 2,
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _key,
            child: Semantics(
              label: 'Path',
              child: TextField(
                controller: _text,
                focusNode: _focus,
                readOnly: _asking,
                style: s.text(11),
                cursorColor: s.accent,
                autocorrect: false,
                enableSuggestions: false,
                decoration: null,
                onChanged: (_) {
                  if (_problem != null) setState(() => _problem = null);
                },
                // Instead of the default, which drops the keyboard and the text.
                onEditingComplete: () {},
                onSubmitted: _go,
                onTapOutside: (_) => _focus.unfocus(),
              ),
            ),
          ),
        ),
        if (_asking)
          SizedBox.square(
            dimension: 12,
            child: CircularProgressIndicator(strokeWidth: 2, color: s.barText),
          ),
        if (_problem case final problem?) ...[
          const SizedBox(width: MacSizes.toolbarGap),
          MacIcon(Glyph.warning, size: 12, color: s.app.error),
          const SizedBox(width: 4),
          Expanded(
            child: Tooltip(
              message: problem,
              child: Semantics(
                liveRegion: true,
                child: Text(
                  problem,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: s.text(11, color: s.app.error),
                ),
              ),
            ),
          ),
        ],
        const SizedBox(width: MacSizes.toolbarGap),
      ],
    );
  }
}
