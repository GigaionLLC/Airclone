import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../state/browser_controller.dart';
import '../../state/device_form.dart';
import '../../state/window_tabs.dart';
import '../commands/app_commands.dart';
import '../commands/split_commands.dart';
import '../theme/motion.dart';
import 'linux_button.dart';
import 'linux_dialog.dart' show LinuxCloseButton;
import 'linux_fit.dart';
import 'linux_header.dart' show linuxPlaces;
import 'linux_icons.dart';
import 'linux_item.dart' show LinuxName;
import 'linux_menus.dart';
import 'linux_style.dart';

/// All tabs as cards, over the whole window. For `linuxSpec`.
void showLinuxTabOverview(CommandScope s) {
  final fit = LinuxFit.of(
    MediaQuery.sizeOf(s.context),
    s.ref.read(deviceFormProvider),
  );
  Navigator.of(s.context).push<void>(
    PageRouteBuilder(
      transitionDuration: motionDuration(s.context, LinuxStyle.fade),
      reverseTransitionDuration: motionDuration(s.context, LinuxStyle.fade),
      transitionsBuilder: (_, shown, _, child) =>
          FadeTransition(opacity: shown, child: child),
      pageBuilder: (_, _, _) => LinuxScope(
        input: fit.input,
        narrow: fit.isNarrow,
        sheets: fit.sheets,
        child: LinuxTabOverview(window: s),
      ),
    ),
  );
}

/// A card for each tab, with a picture of its folder. That is drawn from what is
/// known: nothing is listed for it, and a tab that was not shown yet has none.
class LinuxTabOverview extends ConsumerWidget {
  const LinuxTabOverview({super.key, required this.window});

  /// What is behind this. The commands act there.
  final CommandScope window;

  /// The tab at [i] as its pane has it, or null while the two do not agree.
  static BrowserState? _viewOf(WidgetRef ref, WindowTab tab, int i) => ref
      .read(paneProvider(tab.side).notifier)
      .openTabs
      .elementAtOrNull(i)
      ?.view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = LinuxStyle.of(context);
    final state = ref.watch(windowTabsProvider);
    final tabs = ref.read(windowTabsProvider.notifier);
    // What is in them can come while this is open.
    ref
      ..watch(paneProvider(0))
      ..watch(paneProvider(1));
    void done() {
      if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.pop(context);
    }

    final count = state.tabs.length;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): done},
      child: Material(
        color: s.color.sidebar,
        // Nothing above a page of its own gives it the font of the app.
        textStyle: Theme.of(context).textTheme.bodyMedium!.merge(s.body),
        child: SafeArea(
          child: FocusScope(
            autofocus: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(LinuxSizes.stripInset),
                  child: Row(
                    children: [
                      // As wide as the button at the other side, so that the
                      // title is in the middle.
                      SizedBox(width: s.size.button),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            count == 1 ? '1 tab' : '$count tabs',
                            textAlign: TextAlign.center,
                            style: s.title,
                          ),
                        ),
                      ),
                      LinuxCloseButton(onPressed: done),
                    ],
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) => GridView.builder(
                      padding: const EdgeInsets.all(LinuxSizes.cardRadius),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: max(
                          2,
                          box.maxWidth ~/ LinuxSizes.tabCard,
                        ),
                        mainAxisExtent: LinuxSizes.tabPicture + s.size.button,
                        crossAxisSpacing: LinuxSizes.cardRadius,
                        mainAxisSpacing: LinuxSizes.cardRadius,
                      ),
                      itemCount: count,
                      itemBuilder: (_, i) {
                        final tab = state.tabs[i];
                        return _Card(
                          key: ValueKey(tab.id),
                          tab: tab,
                          view: _viewOf(ref, tab, i),
                          front: i == state.current,
                          onOpen: () {
                            done();
                            tabs.select(tab.id);
                          },
                          // The last one leaves an empty tab behind.
                          onClose: () => tabs.close(tab.id),
                          onMenu: (at) => showLinuxMenu(
                            context,
                            LinuxMenu.tab,
                            CommandScope(
                              window.context,
                              window.ref,
                              clickedTab: tab.id,
                            ),
                            at: at,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(LinuxSizes.cardRadius),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: LinuxSizes.cardRadius,
                    runSpacing: LinuxSizes.cardRadius,
                    children: [
                      LinuxTextButton(
                        label: 'New tab',
                        action: LinuxAction.main,
                        autofocus: true,
                        onPressed: () {
                          done();
                          AppCommands.newTab.call(
                            CommandScope(window.context, window.ref),
                          );
                        },
                      ),
                      LinuxTextButton(
                        label: state.tabs[state.current].split
                            ? 'Close the split'
                            : SplitButtonLook.label,
                        onPressed: () {
                          done();
                          toggleSplit(CommandScope(window.context, window.ref));
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Card extends StatefulWidget {
  const _Card({
    super.key,
    required this.tab,
    required this.view,
    required this.front,
    required this.onOpen,
    required this.onClose,
    required this.onMenu,
  });
  final WindowTab tab;
  final BrowserState? view;
  final bool front;
  final VoidCallback onOpen;
  final VoidCallback onClose;
  final ValueChanged<Offset> onMenu;

  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> {
  bool _keys = false;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final tab = widget.tab;
    final name = tab.front.isHome ? linuxPlaces : displayName(tab.label);
    final corners = BorderRadius.circular(LinuxSizes.cardRadius);
    final close = s.size.button;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Semantics(
                button: true,
                selected: widget.front,
                label: [
                  name,
                  if (tab.split) 'two sides',
                  if (tab.loading) 'loading',
                ].join(', '),
                excludeSemantics: true,
                onTap: widget.onOpen,
                child: GestureDetector(
                  onSecondaryTapUp: (d) => widget.onMenu(d.globalPosition),
                  onLongPressStart: (d) => widget.onMenu(d.globalPosition),
                  child: Material(
                    color: s.color.content,
                    shape: RoundedRectangleBorder(
                      borderRadius: corners,
                      side: widget.front || _keys
                          ? BorderSide(
                              color: _keys ? s.color.frame : s.color.accent,
                              width: LinuxSizes.frame,
                            )
                          : BorderSide(color: s.color.groupLine),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      splashFactory: NoSplash.splashFactory,
                      hoverColor: s.color.hover,
                      focusColor: s.color.hover,
                      onFocusChange: (has) => setState(
                        () => _keys =
                            has &&
                            FocusManager.instance.highlightMode ==
                                FocusHighlightMode.traditional,
                      ),
                      onTap: widget.onOpen,
                      child: _Picture(tab: tab, view: widget.view),
                    ),
                  ),
                ),
              ),
              PositionedDirectional(
                top: 0,
                end: 0,
                width: close,
                height: close,
                child: LinuxCloseButton(
                  label: 'Close ${displayName(name)}',
                  onPressed: widget.onClose,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: s.size.button,
          child: Center(
            child: ExcludeSemantics(
              child: LinuxName(
                name,
                align: TextAlign.center,
                style: widget.front ? s.title : s.body,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The first files of a folder, small.
class _Picture extends StatelessWidget {
  const _Picture({required this.tab, required this.view});
  final WindowTab tab;
  final BrowserState? view;

  static const _icon = 30.0;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final view = this.view;
    final files = view == null || view.remote == null
        ? const <Never>[]
        : view.visibleEntries;
    Widget sign(Glyph glyph) =>
        Center(child: LinuxIcon(glyph, size: 48, color: s.color.offIcon));
    if (tab.kind == PaneKind.console) return sign(Glyph.console);
    if (tab.front.isHome) return sign(Glyph.network);
    if (files.isEmpty) return sign(Glyph.folder);
    return Padding(
      // Beside the button that closes it.
      padding: EdgeInsets.fromLTRB(12, 12, s.size.button, 4),
      child: LayoutBuilder(
        builder: (context, box) {
          final columns = max(1, box.maxWidth ~/ (_icon + 10));
          final rows = max(1, box.maxHeight ~/ (_icon + 8));
          return Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              for (final f in files.take(columns * rows))
                LinuxFileIcon(file: f, size: _icon),
            ],
          );
        },
      ),
    );
  }
}
