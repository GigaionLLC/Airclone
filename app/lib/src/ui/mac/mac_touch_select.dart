/// Select mode: a tap picks an item or lets it go, and what is done with them is
/// in a bar. On a phone that is the one at the bottom, and on a tablet it stands
/// in the place of the toolbar.
library;

import '../../state/display_name.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../commands/app_commands.dart';
import '../commands/touch_commands.dart';
import '../layout_kit/back.dart';
import '../layout_kit/facts.dart' show groupDigits;
import 'mac_button.dart';
import 'mac_icons.dart';
import 'mac_menu.dart';
import 'mac_menus.dart';
import 'mac_style.dart';
import 'mac_touch_form.dart';

/// One folder in one tab, which is where the mode was switched on.
typedef MacPickPlace = (Object tab, String? fs, String path);

/// Where items of a pane are being picked, or null. Going anywhere else ends it,
/// and so does the system's Back.
class MacSelecting extends FamilyNotifier<MacPickPlace?, int> {
  /// Something was done with the items. Once none is left, so is the mode.
  bool _done = false;

  @override
  MacPickPlace? build(int arg) {
    ref.listen(paneProvider(arg), (_, now) {
      if (state == null) return;
      if (state != _placeOf(now) || _done && !now.hasSelection) _stop();
    });
    ref.onDispose(() => KitFloats.instance.remove(end));
    return null;
  }

  MacPickPlace _placeOf(BrowserState s) =>
      (ref.read(paneProvider(arg).notifier).currentTab, s.remote?.fs, s.path);

  void start() {
    final s = ref.read(paneProvider(arg));
    if (s.remote == null || s.activeIsConsole || s.search.inSubfolders) return;
    _done = false;
    if (state == null) KitFloats.instance.add(end);
    state = _placeOf(s);
  }

  /// Lets go of what was picked as well.
  void end() {
    if (state == null) return;
    _stop();
    ref.read(paneProvider(arg).notifier).clearSelection();
  }

  void _stop() {
    KitFloats.instance.remove(end);
    state = null;
  }

  void acted() => _done = true;

  /// The user goes on picking.
  void picked() => _done = false;
}

final macSelectingProvider =
    NotifierProvider.family<MacSelecting, MacPickPlace?, int>(MacSelecting.new);

/// Whether items of [s] are being picked: the mode is [on], or a command selected
/// some, such as Select All. In the columns something always is selected, and
/// results of a search are taken one at a time.
bool macPicks(BrowserState s, MacPickPlace? on) =>
    on != null ||
    s.hasSelection &&
        !s.search.inSubfolders &&
        s.viewMode != ViewMode.columns &&
        s.viewMode != ViewMode.gallery;

/// Never with a mouse, for which every click selects.
bool watchMacPicks(WidgetRef ref, int pane) {
  if (!ref.watch(macFitProvider.select((f) => f?.touch ?? false))) return false;
  final on = ref.watch(macSelectingProvider(pane));
  return ref.watch(paneProvider(pane).select((s) => macPicks(s, on)));
}

void macStopPicking(WidgetRef ref, int pane) {
  ref.read(macSelectingProvider(pane).notifier).end();
  ref.read(paneProvider(pane).notifier).clearSelection();
}

abstract final class MacTouchCommands {
  static final select = AppCommand(
    id: 'mac.select',
    label: (_) => 'Select',
    blocked: (s) => s.remote == null || s.state.activeIsConsole
        ? 'Open a folder first'
        : s.state.search.inSubfolders
        ? 'What was found is taken one at a time'
        : s.state.shownIn(s.state.openFolder, s.state.openEntries).isEmpty
        ? 'There is nothing in here'
        : null,
    run: (s) => s.ref.read(macSelectingProvider(s.pane).notifier).start(),
  );

  static const _next = 'Open a folder, then choose Paste in the "..." menu.';
  static final _cut = TouchCommands.staging(AppCommands.cut, 'Cut', _next);
  static final _copy = TouchCommands.staging(AppCommands.copy, 'Copied', _next);

  /// [c] as it works under fingers.
  static AppCommand of(AppCommand c) => c == AppCommands.cut
      ? _ending(_cut)
      : c == AppCommands.copy
      ? _ending(_copy)
      : c;

  /// [c], which is what the items were picked for.
  static AppCommand _ending(AppCommand c) => AppCommand(
    id: c.id,
    label: c.label,
    icon: c.icon,
    blocked: c.blocked,
    run: (s) {
      s.ref.read(macSelectingProvider(s.pane).notifier).acted();
      return c.run!(s);
    },
  );
}

/// How many are picked, for the title of a bar.
class MacPickedCount extends ConsumerWidget {
  const MacPickedCount({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(paneProvider(pane).select((s) => s.selectionCount));
    return Semantics(
      liveRegion: true,
      header: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          n == 0 ? 'Select items' : '${groupDigits(n)} selected',
          maxLines: 1,
          style: MacStyle.of(context).titleText,
        ),
      ),
    );
  }
}

/// A word to press in a bar.
class MacBarWord extends StatelessWidget {
  const MacBarWord(
    this.word, {
    super.key,
    required this.onPressed,
    this.strong = false,
  });
  final String word;
  final VoidCallback? onPressed;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    return MacPressable(
      label: word,
      onPressed: onPressed,
      radius: s.size.capsule / 2,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: MacSizes.finger,
          minHeight: s.size.capsule,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Center(
            widthFactor: 1,
            child: Text(
              word,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: s.text(
                14,
                color: onPressed == null ? s.glyphOff : s.accent,
                weight: strong ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// All of the open folder, or none of it.
class MacPickAll extends ConsumerWidget {
  const MacPickAll({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(
      paneProvider(pane).select(
        (s) =>
            s.selectionCount > 0 && s.selectionCount >= s.visibleEntries.length,
      ),
    );
    final ctrl = ref.read(paneProvider(pane).notifier);
    return MacBarWord(
      all ? 'Select None' : 'Select All',
      onPressed: () {
        // None is still picking. All without the mode is as well.
        ref.read(macSelectingProvider(pane).notifier)
          ..start()
          ..picked();
        all ? ctrl.clearSelection() : ctrl.selectAll();
      },
    );
  }
}

/// What can be done with the items that are picked, each under its icon. With
/// nothing picked they are grey, and say so.
class MacPickActions extends ConsumerWidget {
  const MacPickActions({super.key, required this.pane, required this.words});
  final int pane;

  /// With the word below each icon, and as wide as there is room for.
  final bool words;

  /// The target is the selection of this moment.
  CommandScope _scope(BuildContext context, WidgetRef ref) =>
      CommandScope(context, ref, pane: pane);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    watchCommands(ref);
    final now = _scope(context, ref);
    void acted() => ref.read(macSelectingProvider(pane).notifier).acted();
    final none = now.files.isEmpty ? 'Select something first' : null;

    Widget button(
      AppCommand c,
      String word,
      void Function(CommandScope s, Rect button) run,
    ) => MacCompactButton(
      glyph: macCommandGlyph(c, now)!,
      label: word,
      words: words,
      blocked: none ?? c.blocked(now),
      onPressed: (button) => run(_scope(context, ref), button),
    );

    void send(CommandScope s, Rect button, {required bool move}) {
      acted();
      final to = move ? AppCommands.moveTo : AppCommands.copyTo;
      unawaited(
        showMacMenuRows(
          context,
          macMenuRows(s, TouchCommands.send(s, to)),
          below: button,
          title: '${move ? 'Move' : 'Copy'} ${macWhat(s)} to',
        ),
      );
    }

    final buttons = [
      // Always there: a button that comes and goes moves the others away from
      // under the finger.
      button(AppCommands.share, 'Share', (s, _) => AppCommands.share.call(s)),
      button(AppCommands.copyTo, 'Copy', (s, at) => send(s, at, move: false)),
      button(AppCommands.moveTo, 'Move', (s, at) => send(s, at, move: true)),
      button(AppCommands.delete, 'Delete', (s, _) {
        acted();
        AppCommands.delete.call(s);
      }),
      MacCompactButton(
        glyph: Glyph.more,
        label: 'More',
        words: words,
        blocked: none,
        onPressed: (at) {
          final s = _scope(context, ref);
          unawaited(showMacMenu(context, MacMenu.item, s, below: at));
        },
      ),
    ];
    return Row(
      mainAxisSize: words ? MainAxisSize.max : MainAxisSize.min,
      children: [for (final b in buttons) words ? Expanded(child: b) : b],
    );
  }
}

/// "report.pdf" or "3 items".
String macWhat(CommandScope s) => switch (s.files) {
  [final one] => '"${displayName(one.name)}"',
  final many => '${many.length} items',
};

/// A button of a bar at the bottom: an icon with a word under it, or alone. When
/// it cannot be used now, pressing it says why.
class MacCompactButton extends StatelessWidget {
  const MacCompactButton({
    super.key,
    required this.glyph,
    required this.label,
    this.tooltip,
    this.selected,
    this.words = true,
    this.blocked,
    this.color,
    this.around,
    required this.onPressed,
  });

  final Glyph glyph;
  final String label;
  final String? tooltip;

  /// It is one of several, and this one is on screen.
  final bool? selected;
  final bool words;
  final String? blocked;
  final Color? color;

  /// Something drawn around the icon.
  final Widget Function(Widget icon)? around;

  /// With where the button is on the screen.
  final void Function(Rect button) onPressed;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final color = blocked != null
        ? s.glyphOff
        : this.color ?? (selected ?? true ? s.accent : s.detail);
    final icon = MacIcon(glyph, size: MacSizes.compactIcon, color: color);
    return MacPressable(
      label: label,
      tooltip: blocked ?? tooltip ?? label,
      selected: selected,
      onPressed: () {
        if (blocked case final why?) {
          ScaffoldMessenger.maybeOf(context)
            ?..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(displayText(why))));
          return;
        }
        final box = context.findRenderObject()! as RenderBox;
        onPressed(box.localToGlobal(Offset.zero) & box.size);
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: s.size.capsule,
          minWidth: MacSizes.finger,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 2, vertical: words ? 6 : 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              around?.call(icon) ?? icon,
              if (words) ...[
                const SizedBox(height: 2),
                // As in the bars of the system it grows only a little with the
                // text size, and gets narrower rather than being cut.
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.3,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: s.text(11, color: color, weight: FontWeight.w500),
                    ),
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
