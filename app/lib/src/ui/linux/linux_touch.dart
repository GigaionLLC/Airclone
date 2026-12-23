/// What a finger needs beyond the files themselves: the strips that stand there
/// while something is selected. With a mouse every click selects, and there is a
/// menu under its other button.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/device_form.dart';
import '../commands/app_commands.dart';
import '../commands/touch_commands.dart';
import '../layout_kit/back.dart';
import '../layout_kit/settings_page.dart';
import 'linux_button.dart';
import 'linux_icons.dart';
import 'linux_jobs_row.dart';
import 'linux_menu.dart';
import 'linux_menus.dart';
import 'linux_sheets.dart';
import 'linux_style.dart';

/// A folder in a tab.
typedef LinuxSelectPlace = ({Object tab, String? fs, String path});

/// Where taps select although nothing is selected yet: "Select items" in the
/// menu of the folder, for whom holding a finger still is no way. It ends with
/// the cross, the system's Back, and as soon as something else is open.
class LinuxSelectMode extends FamilyNotifier<LinuxSelectPlace?, int> {
  @override
  LinuxSelectPlace? build(int pane) {
    ref
      ..listen(paneProvider(pane), (_, _) {
        if (state != null && state != _here) end();
      })
      ..onDispose(() => KitFloats.instance.remove(end));
    return null;
  }

  LinuxSelectPlace? get _here {
    final s = ref.read(paneProvider(arg));
    return s.remote == null || s.activeIsConsole || s.search.inSubfolders
        ? null
        : (
            tab: ref.read(paneProvider(arg).notifier).currentTab,
            fs: s.remote!.fs,
            path: s.openFolder,
          );
  }

  void begin() {
    if (state != null || _here == null) return;
    state = _here;
    KitFloats.instance.add(end);
  }

  void end() {
    if (state == null) return;
    state = null;
    KitFloats.instance.remove(end);
  }
}

final linuxSelectModeProvider =
    NotifierProvider.family<LinuxSelectMode, LinuxSelectPlace?, int>(
      LinuxSelectMode.new,
    );

/// Whether taps select in [pane], and the strips are about that. A result from
/// the subfolders is not selected so: those are taken one at a time, by the menu
/// of their row.
bool linuxPicking(WidgetRef ref, int pane) {
  final s = ref.read(paneProvider(pane));
  return s.remote != null &&
      !s.activeIsConsole &&
      !s.search.inSubfolders &&
      (s.hasSelection || ref.read(linuxSelectModeProvider(pane)) != null);
}

/// The same for a widget, which is drawn again when it changes.
bool watchLinuxPicking(WidgetRef ref, int pane) {
  final has = ref.watch(
    paneProvider(pane).select(
      (s) =>
          s.remote != null &&
          !s.activeIsConsole &&
          !s.search.inSubfolders &&
          s.hasSelection,
    ),
  );
  return ref.watch(linuxSelectModeProvider(pane)) != null || has;
}

/// Ends the selection of [pane], and the mode.
void endLinuxPicking(WidgetRef ref, int pane) {
  ref.read(linuxSelectModeProvider(pane).notifier).end();
  ref.read(paneProvider(pane).notifier).clearSelection();
}

/// Shared commands as they work under fingers.
abstract final class LinuxTouchCommands {
  static const _next = 'Open a folder, then choose Paste in its menu.';
  static final _cut = _ending(AppCommands.cut, 'Cut');
  static final _copy = _ending(AppCommands.copy, 'Copied');

  static AppCommand of(AppCommand c) => c == AppCommands.cut
      ? _cut
      : c == AppCommands.copy
      ? _copy
      : c == AppCommands.settings
      ? _settings
      : c;

  /// On a phone a page of its own: a dialog leaves too little of its width.
  static final _settings = AppCommand(
    id: AppCommands.settings.id,
    label: AppCommands.settings.label,
    icon: AppCommands.settings.icon,
    run: (s) {
      if (s.ref.read(deviceFormProvider) != DeviceForm.phone) {
        return AppCommands.settings.run!(s);
      }
      final color = LinuxStyle.of(s.context).color;
      return showSettingsPage(
        s.context,
        background: color.content,
        bar: color.content,
        text: color.text,
      );
    },
  );

  /// While taps select, no folder can be opened to paste in.
  static AppCommand _ending(AppCommand base, String did) {
    final c = TouchCommands.staging(base, did, _next);
    return AppCommand(
      id: c.id,
      label: c.label,
      icon: c.icon,
      blocked: c.blocked,
      run: (s) {
        s.ref.read(linuxSelectModeProvider(s.pane).notifier).end();
        return c.run!(s);
      },
    );
  }
}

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
              onPressed: () => endLinuxPicking(ref, pane),
            ),
            const SizedBox(width: LinuxSizes.stripInset),
            Expanded(
              child: Semantics(
                liveRegion: true,
                // Smaller rather than cut off.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    count == 0 ? 'Select items' : '$count selected',
                    style: s.title,
                  ),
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

    /// [c] opens the places to send to, at the button that is [at].
    void places(BuildContext at, AppCommand c, String verb) {
      final s = now();
      showLinuxMenuRows(
        context,
        linuxMenuRows(s, TouchCommands.send(s, c)),
        title: '$verb ${linuxFilesTitle(s)} to',
        below: linuxPlaceOf(at),
      );
    }

    Widget button(
      AppCommand c,
      String word,
      void Function(BuildContext at) run,
    ) => Builder(
      builder: (at) => LinuxWordButton(
        key: ValueKey('picked ${c.id}'),
        art: LinuxIcon.fit(linuxCommandGlyph(c, scope) ?? Glyph.more),
        label: word,
        name: c.label(scope),
        blocked: c.blocked(scope),
        onPressed: () => run(at),
      ),
    );
    final buttons = [
      button(
        AppCommands.copyTo,
        'Copy',
        (at) => places(at, AppCommands.copyTo, 'Copy'),
      ),
      button(
        AppCommands.moveTo,
        'Move',
        (at) => places(at, AppCommands.moveTo, 'Move'),
      ),
      button(AppCommands.share, 'Share', (_) => AppCommands.share.call(now())),
      button(
        AppCommands.delete,
        'Delete',
        (_) => AppCommands.delete.call(now()),
      ),
      Builder(
        builder: (at) => LinuxWordButton(
          key: const ValueKey('picked more'),
          art: const LinuxIcon.fit(Glyph.more),
          label: 'More',
          blocked: scope.files.isEmpty ? 'Nothing is selected' : null,
          onPressed: () => showLinuxMenu(
            context,
            LinuxMenu.item,
            now(),
            below: linuxPlaceOf(at),
          ),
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
