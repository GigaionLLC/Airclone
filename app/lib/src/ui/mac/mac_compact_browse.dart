/// The pages of the narrow form that are lists of places: Browse, which has what
/// the side bar has in a larger window, and Recents.
library;

import '../../state/display_name.dart';
import 'dart:async';
import 'dart:math' show min;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/quick/quick_connections.dart';
import '../../rclone/models/remote.dart';
import '../../state/android_native.dart';
import '../../state/browser_controller.dart';
import '../../state/local_locations.dart' show foldersNeedGrantProvider;
import '../../state/recent_locations.dart';
import '../../state/remotes_provider.dart';
import '../../state/side_bar_order.dart';
import '../../state/window_tabs.dart';
import '../commands/app_commands.dart';
import '../engine_gate.dart' show StorageAccessBanner;
import '../layout_kit/cloud_tree.dart';
import '../layout_kit/places.dart';
import '../layout_kit/side_order.dart';
import '../layout_kit/service_logo.dart';
import '../layout_kit/service_name.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart';
import 'mac_button.dart';
import 'mac_compact_menus.dart';
import 'mac_compact_sheet.dart';
import 'mac_icons.dart';
import 'mac_menu.dart';
import 'mac_side.dart';
import 'mac_search_field.dart';
import 'mac_sidebar.dart' show macMountsOf;
import 'mac_sidebar_sections.dart';
import 'mac_split_button.dart';
import 'mac_style.dart';
import 'mac_touch_select.dart' show MacCompactButton;

/// What the start page is called on a phone.
const macBrowse = 'Browse';

/// Favorites, Cloud and Locations as grouped lists. An empty group is not there,
/// except that a remote can always be added.
class MacCompactBrowse extends ConsumerWidget {
  const MacCompactBrowse({super.key, required this.pane, this.whole = true});
  final int pane;

  /// The page is about nothing else. A side of a split has no title and no
  /// buttons of its own.
  final bool whole;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(paneProvider(pane).select((p) => p.filter));
    final filtering = filter.trim().isNotEmpty;
    List<KitPlace> shown(List<KitPlace> places) => filtering
        ? [
            for (final p in places)
              if (matchesName(p.label, filter)) p,
          ]
        : places;
    final remotes = ref.watch(remotePlacesProvider);
    // This page is where a phone shows its places, so here all start open.
    final folded = ref.watch(macFoldedProvider) ?? const <String>{};
    final mounts = macMountsOf(context, ref);
    final needsAccess = ref.watch(needsFileAccessProvider);
    final clouds = filtering
        ? const <CloudRow>[]
        : ref.watch(cloudRowsProvider).valueOrNull ?? const [];
    void open(KitPlace p) => unawaited(
      ref.read(paneProvider(pane).notifier).goTo(p.remote, p.path, place: true),
    );

    Widget row(KitPlace p, {required bool accent}) {
      final mount = !p.remote.isLocal && p.path.isEmpty
          ? mounts.where((m) => m.fs == p.remote.fs).firstOrNull
          : null;
      return MacPlaceLine(
        key: ValueKey(p.address),
        glyph: macPlaceGlyph(p),
        remote: p.path.isEmpty ? p.remote : null,
        label: p.label,
        // Which remote a folder is on, and what a remote is.
        about: p.remote.isLocal
            ? null
            : p.path.isNotEmpty
            ? p.remote.name
            : p.kind == KitPlaceKind.remote
            ? serviceName(p.remote.type)
            : null,
        accent: accent,
        onTap: () => open(p),
        onMenu: (at) =>
            showMacPlaceMenu(context, ref, p, side: macCompactSide, at: at),
        trailing: p.path.isNotEmpty
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MacTransferRing(remote: p.remote),
                  if (mount != null)
                    MacToolbarButton(
                      glyph: Glyph.eject,
                      label: 'Eject ${mount.mountPoint}',
                      onPressed: () => macEject(context, ref, mount),
                    ),
                ],
              ),
      );
    }

    // Shows what is in it below it, and has no page of its own.
    Widget folder(CloudRow r) => Semantics(
      expanded: r.empty ? null : r.open,
      child: MacPlaceLine(
        glyph: r.open && !r.empty ? Glyph.folderOpen : Glyph.folder,
        label: displayName(r.name),
        about: r.says,
        accent: false,
        leads: false,
        onTap: () => foldCloudRow(ref, r),
        onMenu: (at) => unawaited(
          showMacMenuRows(
            context,
            kitCloudFolderRows(ref, macCompactSide, r.folder),
            at: at,
            title: displayName(r.name),
          ),
        ),
        trailing: r.empty
            ? null
            : MacIcon(
                r.open ? Glyph.chevronUp : Glyph.chevronDown,
                size: 16,
                color: MacStyle.of(context).glyphOff,
              ),
      ),
    );

    final needsGrant = ref.watch(foldersNeedGrantProvider);
    final groups = [
      for (final g in macCompactSide.watchGroups(ref))
        (
          macCompactSide.nameOf(g)!,
          switch (g) {
            SideBarGroup.pins => shown(macCompactSide.watchPins(ref)),
            SideBarGroup.clouds => shown(
              remotes.valueOrNull ?? const <KitPlace>[],
            ),
            SideBarGroup.explorer => shown(
              ref.watch(explorerPlacesOnceProvider),
            ),
            SideBarGroup.computer => shown(ref.watch(drivePlacesProvider)),
          },
          g != SideBarGroup.computer,
        ),
    ];
    return MacCompactPage(
      title: macBrowse,
      bar: whole,
      buttons: [
        // The bar has nothing else to show there.
        const MacSplitButton(plain: true, word: true),
        MacCompactButton(
          glyph: Glyph.settings,
          label: 'Settings',
          words: false,
          onPressed: (_) => macSettingsPage.call(CommandScope(context, ref)),
        ),
        const MacCompactMore(title: macBrowse),
      ],
      onPull: () => ref.refresh(remotesProvider.future),
      children: [
        if (needsAccess) const StorageAccessBanner(),
        if (whole)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.x4, Space.x2, Space.x4, 0),
            child: MacSearchField(pane: pane),
          ),
        for (final (title, places, accent) in groups)
          if (places.isNotEmpty ||
              title == 'Cloud' ||
              title == 'Favorites' && needsGrant) ...[
            _GroupTitle(
              title,
              key: ValueKey('title $title'),
              folded: folded.contains(title),
              onFold: () => ref
                  .read(macFoldedProvider.notifier)
                  .fold(title, !folded.contains(title), shown: folded),
            ),
            if (!folded.contains(title))
              _Card(
                key: ValueKey('group $title'),
                children: [
                  if (title == 'Cloud')
                    for (final r in clouds)
                      Padding(
                        key: ValueKey(r.key),
                        padding: EdgeInsetsDirectional.only(
                          start: 22.0 * min(r.depth, 6),
                        ),
                        child: switch (r.place) {
                          final p? => row(p, accent: accent),
                          null => folder(r),
                        },
                      )
                  else
                    for (final p in places) row(p, accent: accent),
                  if (title == 'Favorites' && needsGrant)
                    MacPlaceLine(
                      key: const ValueKey('addFolder'),
                      glyph: Glyph.add,
                      label: kMacAddFolder,
                      accent: true,
                      leads: false,
                      onTap: () => AppCommands.addLocation.call(
                        CommandScope(context, ref),
                      ),
                    ),
                  if (title == 'Cloud') ...[
                    if (ref.watch(cloudsNoteProvider) case final note?)
                      Padding(
                        key: const ValueKey('note'),
                        padding: const EdgeInsets.all(Space.x4),
                        child: Text(
                          note,
                          style: MacStyle.of(
                            context,
                          ).text(15, color: MacStyle.of(context).detail),
                        ),
                      )
                    else if (remotes.hasError && places.isEmpty)
                      MacPlaceLine(
                        key: const ValueKey('retry'),
                        glyph: Glyph.warning,
                        label: 'Not loaded. Try again',
                        accent: false,
                        onTap: () => ref.invalidate(remotesProvider),
                      ),
                    MacPlaceLine(
                      key: const ValueKey('add'),
                      glyph: Glyph.add,
                      label: 'Add a remote\u2026',
                      accent: true,
                      leads: false,
                      onTap: () => AppCommands.addRemote.call(
                        CommandScope(context, ref),
                      ),
                    ),
                    if (ref.watch(quickConnectAllowedProvider))
                      MacPlaceLine(
                        key: const ValueKey('quick'),
                        glyph: Glyph.bolt,
                        label: 'Quick Connect\u2026',
                        accent: true,
                        leads: false,
                        onTap: () => AppCommands.quickConnect.call(
                          CommandScope(context, ref),
                        ),
                      ),
                  ],
                ],
              ),
          ],
      ],
    );
  }
}

/// The folders that were open, the latest first. Only while the user has
/// switched that on, and only until the app closes.
class MacCompactRecents extends ConsumerWidget {
  const MacCompactRecents({super.key, required this.onOpen});
  final void Function(RecentLocation at) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(recentLocationsProvider);
    final s = MacStyle.of(context);
    return MacCompactPage(
      title: 'Recents',
      buttons: const [MacCompactMore(title: 'Recents')],
      children: [
        if (all.isEmpty)
          Padding(
            padding: const EdgeInsets.all(Space.x5),
            child: Text(
              'Folders you open are listed here until the app closes.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: s.detail),
            ),
          )
        else
          _Card(
            children: [
              for (final at in all)
                MacPlaceLine(
                  key: ValueKey(at.key),
                  glyph: macFolderGlyph(at.remote, at.path),
                  remote: at.path.isEmpty ? at.remote : null,
                  label: at.path.isEmpty
                      ? at.remote.name
                      : at.path.split('/').last,
                  about: at.path.isEmpty ? null : at.label,
                  accent: true,
                  onTap: () => onOpen(at),
                ),
            ],
          ),
      ],
    );
  }
}

/// A page with a large title that scrolls away under a bar with [buttons].
class MacCompactPage extends StatefulWidget {
  const MacCompactPage({
    super.key,
    required this.title,
    this.bar = true,
    this.buttons = const [],
    this.onPull,
    required this.children,
  });
  final String title;

  /// With the title and the bar.
  final bool bar;
  final List<Widget> buttons;

  /// Pulled down at its top.
  final Future<void> Function()? onPull;
  final List<Widget> children;

  /// Behind the cards, and the cards themselves.
  static Color behind(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? MacStyle.of(context).content
      : MacStyle.of(context).sidebar;
  static Color card(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? MacStyle.of(context).sidebar
      : MacStyle.of(context).content;

  @override
  State<MacCompactPage> createState() => _MacCompactPageState();
}

class _MacCompactPageState extends State<MacCompactPage> {
  final _scroll = ScrollController();

  /// The large title is out of sight, so the bar has it.
  bool _passed = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final passed = _scroll.offset > 32;
      if (passed != _passed) setState(() => _passed = passed);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    // Low, a large title would take a third of the page.
    final low = MediaQuery.sizeOf(context).height < 480;
    final list = CustomScrollView(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            MacSizes.compactInset,
            0,
            MacSizes.compactInset,
            Space.x5,
          ),
          // Not a list that builds what is in sight: these are few, and a name
          // that takes a second line may not move the others while scrolling.
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!low && widget.bar) MacLargeTitle(widget.title),
                ...widget.children,
              ],
            ),
          ),
        ),
      ],
    );
    return Material(
      color: MacCompactPage.behind(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.bar)
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: s.size.compactBar),
              child: Row(
                children: [
                  const SizedBox(width: MacSizes.compactInset),
                  Expanded(
                    child: _passed || low
                        ? Semantics(
                            header: true,
                            child: Text(widget.title, style: s.titleText),
                          )
                        : const SizedBox.shrink(),
                  ),
                  const MacTabsButton(),
                  ...widget.buttons,
                  const SizedBox(width: Space.x1),
                ],
              ),
            ),
          Expanded(
            key: const ValueKey('list'),
            child: switch (widget.onPull) {
              final pull? => RefreshIndicator(
                color: s.accent,
                onRefresh: pull,
                child: list,
              ),
              null => list,
            },
          ),
        ],
      ),
    );
  }
}

/// Grows only a little with the text of the system: it is large already.
class MacLargeTitle extends StatelessWidget {
  const MacLargeTitle(this.text, {super.key});
  final String text;

  /// The style that comes out right with the text size of the system.
  static TextStyle styleOf(BuildContext context) {
    const size = MacSizes.compactTitle;
    final scale = MediaQuery.textScalerOf(context).scale(size) / size;
    final wanted = scale.clamp(0.0, MacSizes.compactTitleScale);
    return TextStyle(
      fontSize: size * wanted / scale,
      height: 1.2,
      fontWeight: FontWeight.w700,
      color: MacStyle.of(context).name,
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.x1),
    child: Semantics(header: true, child: Text(text, style: styleOf(context))),
  );
}

/// How many tabs there are, which opens the list of them. Nothing while there is
/// one: as in a larger window, tabs show from two on.
class MacTabsButton extends ConsumerWidget {
  const MacTabsButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(windowTabsProvider.select((t) => t.tabs.length));
    if (n < 2) return const SizedBox.shrink();
    final s = MacStyle.of(context);
    return MacPressable(
      label: '$n tabs',
      onPressed: () => unawaited(showMacTabsSheet(context, ref)),
      radius: s.size.capsule / 2,
      child: SizedBox.square(
        dimension: s.size.capsule,
        child: Center(
          child: Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: s.accent, width: 1.8),
            ),
            child: Text(
              n > 99 ? '99' : '$n',
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontSize: 11,
                height: 1,
                fontWeight: FontWeight.w700,
                color: s.accent,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(
    this.text, {
    super.key,
    required this.folded,
    required this.onFold,
  });
  final String text;
  final bool folded;
  final VoidCallback onFold;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    return Semantics(
      header: true,
      button: true,
      expanded: !folded,
      child: InkWell(
        onTap: onFold,
        borderRadius: BorderRadius.circular(MacSizes.compactCard),
        child: Container(
          constraints: BoxConstraints(minHeight: s.size.capsule),
          padding: const EdgeInsets.symmetric(horizontal: Space.x1),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: s.name,
                  ),
                ),
              ),
              MacIcon(
                folded ? Glyph.chevronRight : Glyph.chevronDown,
                size: 18,
                color: s.accent,
              ),
              const SizedBox(width: Space.x2),
            ],
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.x3),
    child: Material(
      color: MacCompactPage.card(context),
      borderRadius: BorderRadius.circular(MacSizes.compactCard),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (n, child) in children.indexed)
            // The key goes with the row, or a list that comes in while a finger
            // is down would hand the press on to another one.
            DecoratedBox(
              key: child.key,
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                border: n == 0
                    ? null
                    : Border(
                        top: BorderSide(color: MacStyle.of(context).barLine),
                      ),
              ),
              child: child,
            ),
        ],
      ),
    ),
  );
}

/// A place in a card: a tap opens it, and a hold its menu.
class MacPlaceLine extends StatefulWidget {
  const MacPlaceLine({
    super.key,
    required this.glyph,
    this.remote,
    required this.label,
    this.about,
    required this.accent,
    this.leads = true,
    required this.onTap,
    this.onMenu,
    this.trailing,
  });

  final Glyph glyph;

  /// The remote this line is the top of. Its logo is in the place of [glyph].
  final Remote? remote;

  /// Never cut, and neither is [about]: either can be the name of a remote.
  final String label;
  final String? about;
  final bool accent;

  /// There is a page behind it.
  final bool leads;
  final VoidCallback onTap;
  final void Function(Offset at)? onMenu;
  final Widget? trailing;

  @override
  State<MacPlaceLine> createState() => _MacPlaceLineState();
}

class _MacPlaceLineState extends State<MacPlaceLine> {
  Offset _at = Offset.zero;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final menu = widget.onMenu;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTapDown: (d) => _at = d.globalPosition,
          onTap: widget.onTap,
          onSecondaryTapUp: menu == null ? null : (d) => menu(d.globalPosition),
          onLongPress: menu == null
              ? null
              : () {
                  unawaited(HapticFeedback.selectionClick());
                  menu(_at);
                },
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: s.size.compactPlace),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(
                start: 14,
                end: 12,
                top: Space.x1,
                bottom: Space.x1,
              ),
              child: Row(
                children: [
                  ServiceLogo(
                    widget.remote,
                    child: MacIcon(
                      widget.glyph,
                      size: MacSizes.compactIcon,
                      color: widget.accent ? s.favoriteIcon : s.locationIcon,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        OverflowName(
                          widget.label,
                          style: TextStyle(
                            fontSize: MacSizes.compactName,
                            color: s.name,
                          ),
                        ),
                        if (widget.about case final about?)
                          OverflowName(
                            about,
                            style: TextStyle(
                              fontSize: MacSizes.compactFact,
                              color: s.detail,
                            ),
                          ),
                      ],
                    ),
                  ),
                  ?widget.trailing,
                  if (widget.leads) ...[
                    const SizedBox(width: 6),
                    MacIcon(Glyph.chevronRight, size: 16, color: s.glyphOff),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
