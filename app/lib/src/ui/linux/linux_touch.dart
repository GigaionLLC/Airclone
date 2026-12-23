/// What a finger needs beyond the files themselves: the strips that stand there
/// while something is selected. With a mouse every click selects, and there is a
/// menu under its other button.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../commands/app_commands.dart';
import 'linux_button.dart';
import 'linux_icons.dart';
import 'linux_jobs_row.dart';
import 'linux_menu.dart';
import 'linux_menus.dart';
import 'linux_sheets.dart';
import 'linux_style.dart';

/// Whether [s] has a selection the strips are about. A result from the
/// subfolders is not: those are taken one at a time, by the menu of their row.
bool linuxPicking(BrowserState s) =>
    s.remote != null &&
    !s.activeIsConsole &&
    s.hasSelection &&
    !s.search.inSubfolders;

/// In the place of the path: how many are selected, a way out and all of them.
class LinuxPickedHeader extends ConsumerWidget {
  const LinuxPickedHeader({
    super.key,
    required this.pane,
    this.actions = false,
    this.jobs = true,
  });
  final int pane;

  /// The window is too low for a strip at the bottom, so this has its buttons.
  final bool actions;

  /// The side bar, which has the jobs, is not in sight.
  final bool jobs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = LinuxStyle.of(context);
    final (count, all) = ref.watch(
      paneProvider(pane).select(
        (p) => (
          p.selectionCount,
          !p.viewMode.byPath && p.selectionCount >= p.visibleEntries.length,
        ),
      ),
    );
    final scope = CommandScope(context, ref, pane: pane);
    LinuxButton button(AppCommand c, Glyph glyph) => LinuxButton(
      glyph: glyph,
      label: c.label(scope),
      onPressed: () => c.call(CommandScope(context, ref, pane: pane)),
    );
    return Container(
      height: s.size.strip,
      color: s.strip,
      padding: const EdgeInsets.symmetric(horizontal: LinuxSizes.stripInset),
      child: Material(
        type: MaterialType.transparency,
        child: Row(
          children: [
            LinuxButton(
              glyph: Glyph.close,
              label: 'End the selection',
              onPressed: ref.read(paneProvider(pane).notifier).clearSelection,
            ),
            const SizedBox(width: LinuxSizes.stripInset),
            Expanded(
              child: Semantics(
                liveRegion: true,
                // Smaller rather than cut off.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text('$count selected', style: s.title),
                ),
              ),
            ),
            if (jobs) const LinuxJobsButton(),
            all
                ? button(AppCommands.selectNone, Glyph.selectNone)
                : button(AppCommands.selectAll, Glyph.selectAll),
            if (actions)
              SizedBox(width: 320, child: LinuxPickedActions(pane: pane)),
          ],
        ),
      ),
    );
  }
}

/// Copy, Move, Share, Delete and More, about what is selected in [pane].
class LinuxPickedActions extends ConsumerWidget {
  const LinuxPickedActions({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    watchCommands(ref);
    // Not what was so when the strip was drawn.
    CommandScope now() => CommandScope(context, ref, pane: pane);
    final scope = now();

    /// [c] opens the places to send to.
    void places(AppCommand c, String verb) {
      final s = now();
      showLinuxMenuRows(
        context,
        linuxMenuRows(s, c.children!(s)),
        title: '$verb ${linuxFilesTitle(s)} to',
        below: linuxPlaceOf(context),
      );
    }

    Widget button(AppCommand c, String word, VoidCallback run) =>
        LinuxWordButton(
          key: ValueKey('picked ${c.id}'),
          art: LinuxIcon.fit(linuxCommandGlyph(c, scope) ?? Glyph.more),
          label: word,
          name: c.label(scope),
          blocked: c.blocked(scope),
          onPressed: run,
        );
    final buttons = [
      button(
        AppCommands.copyTo,
        'Copy',
        () => places(AppCommands.copyTo, 'Copy'),
      ),
      button(
        AppCommands.moveTo,
        'Move',
        () => places(AppCommands.moveTo, 'Move'),
      ),
      button(AppCommands.share, 'Share', () => AppCommands.share.call(now())),
      button(
        AppCommands.delete,
        'Delete',
        () => AppCommands.delete.call(now()),
      ),
      LinuxWordButton(
        key: const ValueKey('picked more'),
        art: const LinuxIcon.fit(Glyph.more),
        label: 'More',
        onPressed: () => showLinuxMenu(
          context,
          LinuxMenu.item,
          now(),
          below: linuxPlaceOf(context),
        ),
      ),
    ];
    return Row(children: [for (final b in buttons) Expanded(child: b)]);
  }
}

/// [LinuxPickedActions] as the strip at the bottom of the window.
class LinuxPickedBar extends StatelessWidget {
  const LinuxPickedBar({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: s.strip,
        border: Border(top: BorderSide(color: s.color.edge)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: LinuxSizes.sheet),
            child: LinuxPickedActions(pane: pane),
          ),
        ),
      ),
    );
  }
}
