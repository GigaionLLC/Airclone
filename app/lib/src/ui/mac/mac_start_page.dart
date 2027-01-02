import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../state/browser_controller.dart';
import '../../state/device_form.dart';
import '../../state/explorer_view.dart'
    show ExplorerFileAsk, explorerFileAskProvider;
import '../../state/local_locations.dart' show foldersNeedGrantProvider;
import '../../state/remote_about.dart';
import '../../state/remotes_provider.dart';
import '../commands/app_commands.dart';
import '../commands/primary_key.dart';
import '../format.dart';
import '../layout_kit/home_pick.dart';
import '../layout_kit/places.dart';
import '../layout_kit/service_logo.dart';
import '../layout_kit/side_list.dart';
import '../layout_kit/service_name.dart';
import '../layout_kit/storage.dart';
import '../layout_kit/text_size.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart';
import '../touch.dart' show textEditingHasFocus;
import 'mac_button.dart' show macIsMenuKey;
import 'mac_icons.dart';
import 'mac_place_drop.dart';
import 'mac_side.dart';
import 'mac_sidebar_sections.dart' show kMacAddFolder;
import 'mac_style.dart';

/// How much of [about] is free, or null where the remote does not say.
int? macFree(RemoteAbout? about) => switch (about) {
  RemoteAbout(:final free?) => max(0, free),
  RemoteAbout(:final total?, :final used?) => max(0, total - used),
  _ => null,
};

/// What [pane] shows without a remote: the remotes and the disks, each with what
/// it is and what is free on it. A click selects, a second one opens, and so
/// does Enter: nothing here can be renamed.
class MacStartPage extends ConsumerStatefulWidget {
  const MacStartPage({super.key, required this.pane});
  final int pane;

  @override
  ConsumerState<MacStartPage> createState() => _MacStartPageState();
}

class _MacStartPageState extends ConsumerState<MacStartPage> {
  final _focus = FocusNode(debugLabel: 'start page');
  final _keys = <KitPlace, GlobalKey>{};
  List<List<KitPlace>> _rows = const [];
  bool _has = false;

  /// The one that was clicked a moment ago: a second click opens it.
  KitPlace? _clicked;
  Timer? _clickTime;

  KitPlace? get _picked => ref.read(homePickedProvider(widget.pane));
  void _pick(KitPlace? place) =>
      ref.read(homeSelectedProvider(widget.pane).notifier).select(place);

  @override
  void initState() {
    super.initState();
    // A new tab asks for the keyboard before its page is there.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          ref.read(activePaneProvider) != widget.pane ||
          textEditingHasFocus()) {
        return;
      }
      if (ModalRoute.of(context)?.isCurrent ?? true) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _clickTime?.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _open(KitPlace p) => unawaited(
    ref
        .read(paneProvider(widget.pane).notifier)
        .goTo(p.remote, p.path, place: true),
  );

  void _press(KitPlace p) {
    _focus.requestFocus();
    _clickTime?.cancel();
    if (_clicked == p) {
      _clicked = null;
      return _open(p);
    }
    _clicked = p;
    _clickTime = Timer(kDoubleTapTimeout, () => _clicked = null);
    _pick(p);
  }

  void _menu(KitPlace p, Offset at) =>
      showMacPlaceMenu(context, ref, p, pane: widget.pane, at: at);

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent || _rows.isEmpty) return KeyEventResult.ignored;
    final picked = _picked;
    final all = [for (final row in _rows) ...row];
    final keys = HardwareKeyboard.instance;
    if (macIsMenuKey(e)) {
      final box = _keys[picked]?.currentContext?.findRenderObject();
      if (picked == null || box is! RenderBox) return KeyEventResult.ignored;
      _menu(picked, box.localToGlobal(box.size.center(Offset.zero)));
      return KeyEventResult.handled;
    }
    final key = e.logicalKey;
    final down = key == LogicalKeyboardKey.arrowDown;
    final opens =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        primaryPressed() && (down || key == LogicalKeyboardKey.keyO);
    if (opens && !keys.isAltPressed && !keys.isShiftPressed) {
      if (picked == null) return KeyEventResult.ignored;
      if (e is KeyDownEvent) _open(picked);
      return KeyEventResult.handled;
    }
    if (keys.isControlPressed || keys.isMetaPressed || keys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final at = picked == null ? -1 : all.indexOf(picked);
    KitPlace beside(int by) =>
        all[at < 0 ? 0 : (at + by).clamp(0, all.length - 1)];
    KitPlace over(int by) {
      if (at < 0) return all.first;
      final row = _rows.indexWhere((r) => r.contains(picked));
      if (row + by < 0 || row + by >= _rows.length) return picked!;
      final to = _rows[row + by];
      return to[min(_rows[row].indexOf(picked!), to.length - 1)];
    }

    final KitPlace? to;
    if (key == LogicalKeyboardKey.arrowRight) {
      to = beside(rtl ? -1 : 1);
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      to = beside(rtl ? 1 : -1);
    } else if (down) {
      to = over(1);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      to = over(-1);
    } else if (key == LogicalKeyboardKey.home) {
      to = all.first;
    } else if (key == LogicalKeyboardKey.end) {
      to = all.last;
    } else if (key == LogicalKeyboardKey.escape && picked != null) {
      to = null;
    } else {
      return KeyEventResult.ignored;
    }
    _pick(to);
    final shown = _keys[to]?.currentContext;
    if (shown != null) {
      for (final policy in [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        unawaited(Scrollable.ensureVisible(shown, alignmentPolicy: policy));
      }
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(explorerFileAskProvider(widget.pane), (_, ask) {
      if (ask != null && ask.$1 != ExplorerFileAsk.rename) {
        _focus.requestFocus();
      }
    });
    final s = MacStyle.of(context);
    final filter = ref.watch(paneProvider(widget.pane).select((p) => p.filter));
    List<KitPlace> shown(List<KitPlace> places) => filter.trim().isEmpty
        ? places
        : [
            for (final p in places)
              if (matchesName(p.label, filter)) p,
          ];
    final remotes = ref.watch(remotePlacesProvider);
    final picked = ref.watch(homePickedProvider(widget.pane));
    final needsGrant = ref.watch(foldersNeedGrantProvider);
    final groups = [
      ('Cloud', shown(remotes.valueOrNull ?? const <KitPlace>[])),
      ('Locations', shown(ref.watch(drivePlacesProvider))),
      // The own folders of this computer, and what was pinned.
      ('Favorites', shown(ref.watch(pinnedPlacesProvider))),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final scale = textScaleOf(context);
        final wide = max(MacSizes.iconCell.width, 100 + 50 * scale);
        final count = max(1, (box.maxWidth - 2 * Space.x4) ~/ wide);
        _rows = [
          for (final (_, places) in groups)
            for (var i = 0; i < places.length; i += count)
              places.sublist(i, min(i + count, places.length)),
        ];
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            _pick(null);
            _focus.requestFocus();
          },
          child: ColoredBox(
            color: s.content,
            child: Focus(
              focusNode: _focus,
              onKeyEvent: _key,
              onFocusChange: (has) => setState(() => _has = has),
              child: SingleChildScrollView(
                primary: false,
                padding: const EdgeInsets.all(Space.x4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (title, places) in groups)
                      if (places.isNotEmpty ||
                          title == 'Cloud' ||
                          title == 'Favorites' && needsGrant) ...[
                        Padding(
                          padding: const EdgeInsetsDirectional.only(
                            start: Space.x2,
                            bottom: Space.x2,
                          ),
                          child: Semantics(
                            header: true,
                            child: Text(title, style: s.sectionText),
                          ),
                        ),
                        Wrap(
                          children: [
                            for (final p in places)
                              SizedBox(
                                key: _keys.putIfAbsent(p, GlobalKey.new),
                                width: wide,
                                child: KitSideDraggable(
                                  place: p,
                                  name: p.label,
                                  picture: macSidePicture,
                                  onHold: (at) => _menu(p, at),
                                  child: _Place(
                                    place: p,
                                    picked: p == picked,
                                    focused: _has,
                                    onPress: () => _press(p),
                                    onOpen: () => _open(p),
                                    onMenu: (at) => _menu(p, at),
                                    onNewTab: () => openPlaceInTab(ref, p),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (title == 'Cloud') _cloudEnd(s, remotes),
                        if (title == 'Favorites' && needsGrant)
                          _addFolder(s, isFirst: places.isEmpty),
                        const SizedBox(height: Space.x5),
                      ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Where the system shows the app only the folders that the user adds.
  Widget _addFolder(MacStyle s, {required bool isFirst}) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton.icon(
          onPressed: () =>
              AppCommands.addLocation.call(CommandScope(context, ref)),
          icon: MacIcon(Glyph.add, size: 16, color: s.locationIcon),
          label: Text(kMacAddFolder, style: s.rowText),
        ),
        if (isFirst)
          Text(
            'Airclone opens only the folders that you add.',
            style: s.text(13, color: s.detail),
          ),
      ],
    ),
  );

  Widget _cloudEnd(MacStyle s, AsyncValue<List<KitPlace>> remotes) {
    final note = ref.watch(cloudsNoteProvider);
    final failed = note == null && remotes.hasError && !remotes.hasValue;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (note != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.x2),
              child: Text(note, style: s.text(13, color: s.detail)),
            ),
          if (failed) ...[
            Text(
              'The remotes could not be read.',
              style: s.text(13, color: s.detail),
            ),
            TextButton(
              onPressed: () => ref.invalidate(remotesProvider),
              child: const Text('Try again'),
            ),
          ],
          TextButton.icon(
            onPressed: () =>
                AppCommands.addRemote.call(CommandScope(context, ref)),
            icon: MacIcon(Glyph.add, size: 16, color: s.locationIcon),
            label: Text('Add a remote\u2026', style: s.rowText),
          ),
        ],
      ),
    );
  }
}

/// A place as an icon with its name, what it is, and what is free on it.
class _Place extends ConsumerWidget {
  const _Place({
    required this.place,
    required this.picked,
    required this.focused,
    required this.onPress,
    required this.onOpen,
    required this.onMenu,
    required this.onNewTab,
  });
  final KitPlace place;
  final bool picked;

  /// The page has the keyboard.
  final bool focused;
  final VoidCallback onPress;
  final VoidCallback onOpen;
  final ValueChanged<Offset> onMenu;
  final VoidCallback onNewTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final whole =
        place.kind == KitPlaceKind.drive || place.kind == KitPlaceKind.remote;
    final free = whole
        ? macFree(ref.watch(placeStorageProvider(place.remote)).valueOrNull)
        : null;
    final kind = switch (place.kind) {
      KitPlaceKind.remote => serviceName(place.remote.type),
      KitPlaceKind.drive => 'On ${ref.watch(deviceFormProvider).thisOne}',
      // Which remote a pinned folder is on.
      KitPlaceKind.favorite when !place.remote.isLocal => place.remote.name,
      _ => null,
    };
    final facts = [?kind, if (free != null) '${humanSize(free)} available'];
    final quiet = s.text(11, color: s.detail);
    final touch = s.size.input != MacInput.mouse;
    final blue = picked && focused;
    return Semantics(
      container: true,
      button: true,
      selected: picked,
      label: [place.label, ...facts].map(displayName).join(', '),
      onTap: onOpen,
      excludeSemantics: true,
      child: MacPlaceDropArea(
        place: place,
        borderRadius: BorderRadius.circular(MacSizes.sidebarRadius),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: touch ? null : (_) => onPress(),
          onTap: touch ? onOpen : () {},
          onTertiaryTapUp: (_) => onNewTab(),
          onSecondaryTapUp: (d) => onMenu(d.globalPosition),
          onLongPressStart: touch ? (d) => onMenu(d.globalPosition) : null,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(Space.x1),
            child: Column(
              children: [
                Container(
                  width: MacSizes.iconBox + 2 * MacSizes.iconSquareMore,
                  height: MacSizes.iconBox + 2 * MacSizes.iconSquareMore,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: picked ? s.iconSquare : null,
                    borderRadius: BorderRadius.circular(
                      MacSizes.iconSquareRadius,
                    ),
                  ),
                  child: ServiceLogo(
                    place.remote,
                    path: place.path,
                    child: MacIcon(
                      macPlaceGlyph(place),
                      size: MacSizes.iconBox * .75,
                      color: place.kind == KitPlaceKind.drive
                          ? s.locationIcon
                          : s.favoriteIcon,
                    ),
                  ),
                ),
                const SizedBox(height: MacSizes.pillGap),
                Container(
                  constraints: BoxConstraints(minHeight: s.size.pill),
                  padding: const EdgeInsets.symmetric(
                    horizontal: MacSizes.pillPadding,
                  ),
                  decoration: BoxDecoration(
                    color: !picked
                        ? null
                        : blue
                        ? s.selection
                        : s.openPath,
                    borderRadius: BorderRadius.circular(MacSizes.pillRadius),
                  ),
                  child: OverflowName(
                    place.label,
                    align: TextAlign.center,
                    style: s.text(12, color: blue ? s.onSelection : s.name),
                  ),
                ),
                for (final fact in facts)
                  OverflowName(fact, align: TextAlign.center, style: quiet),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
