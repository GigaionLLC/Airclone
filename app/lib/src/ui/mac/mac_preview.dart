import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../commands/app_commands.dart';
import '../commands/entry_target.dart';
import '../layout_kit/facts.dart' show groupDigits;
import '../layout_kit/text_size.dart';
import '../theme/tokens.dart';
import 'mac_facts.dart';
import 'mac_icons.dart';
import 'mac_item.dart';
import 'mac_look.dart';
import 'mac_menus.dart';
import 'mac_style.dart';
import 'mac_toolbar.dart' show macHomeName;

/// Whether the preview shows every fact, for all that is selected next.
final _allFacts = StateProvider<bool>((_) => false);

/// The preview of what is selected in [pane], as wide as the room it is given:
/// beside the files, and in the column view as the last column. It keeps its
/// room when there is nothing to preview. It draws no edge.
class MacPreview extends ConsumerWidget {
  const MacPreview({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    watchCommands(ref);
    ref.watch(paneProvider(pane));
    final scope = CommandScope(context, ref, pane: pane);
    final s = MacStyle.of(context);
    final picked = scope.remote == null ? const <EntryLoc>[] : macPicked(scope);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Preview',
      child: Material(
        color: s.preview,
        child: picked.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(Space.x4),
                  child: Text(
                    'Nothing selected',
                    textAlign: TextAlign.center,
                    style: s.text(13, color: s.previewLabel),
                  ),
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _Card(scope, picked)),
                  _Actions(pane: pane),
                ],
              ),
      ),
    );
  }
}

class _Card extends ConsumerWidget {
  const _Card(this.scope, this.picked);
  final CommandScope scope;
  final List<EntryLoc> picked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final remote = scope.remote!;
    final facts = MacFacts.of(
      context,
      scope.state,
      picked,
      home: macHomeName(ref),
    );
    final all = ref.watch(_allFacts);
    final one = picked.length == 1 ? picked.single : null;
    // The gallery has the large picture in the middle already.
    final small = one != null && scope.state.viewMode == ViewMode.gallery;
    final line = one == null ? facts.value('Size') : facts.line;
    return LayoutBuilder(
      builder: (context, box) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Not in what scrolls: a picture is zoomed with the wheel.
          if (one != null && !small)
            SizedBox(
              height: box.maxHeight * .46,
              child: MacLook(remote: remote, entry: one, background: s.preview),
            )
          else if (one == null)
            SizedBox(height: box.maxHeight * .3, child: _Pile(picked)),
          Expanded(
            child: ListView(
              // Another item starts at the top again.
              key: ValueKey((remote.fs, picked.first.path, picked.length)),
              primary: false,
              padding: EdgeInsets.symmetric(
                vertical: Space.x3,
                horizontal: max(
                  Space.x3,
                  (box.maxWidth -
                          MacSizes.previewFacts * textScaleOf(context)) /
                      2,
                ),
              ),
              children: [
                Row(
                  children: [
                    if (small) ...[
                      ExcludeSemantics(
                        child: MacFileIcon(
                          file: one.file,
                          size: MacSizes.sidebarIcon * 1.8,
                        ),
                      ),
                      const SizedBox(width: Space.x2),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: MacName(
                              facts.title,
                              lines: 3,
                              style: s.text(13, weight: FontWeight.w600),
                            ),
                          ),
                          if (line != null && line.isNotEmpty)
                            Text(
                              line,
                              style: s.text(11, color: s.previewLabel),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Space.x4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        one == null ? 'What Is Selected' : 'Information',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: s.text(11, weight: FontWeight.w600),
                      ),
                    ),
                    if (facts.more.isNotEmpty)
                      MacTextButton(
                        all ? 'Show Less' : 'Show More',
                        onPressed: () =>
                            ref.read(_allFacts.notifier).state = !all,
                      ),
                  ],
                ),
                const SizedBox(height: Space.x1),
                for (final f in facts.first)
                  // The rest stands under the name.
                  if (f.label != 'Kind' &&
                      (f.label != 'Size' || f.note != null))
                    MacFactRow.of(f),
                if (facts.details.measures case (:final remote, :final path))
                  MacFactRow(
                    'Size',
                    child: MacFolderSize(remote: remote, path: path),
                  ),
                if (one == null && facts.details.kinds.length > 1)
                  for (final k in facts.details.kinds)
                    MacFactRow(
                      k.label,
                      child: MacFactText(groupDigits(k.count)),
                    ),
                if (all)
                  for (final f in facts.more) MacFactRow.of(f),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Several items: the first three on a pile, the first of them on top.
class _Pile extends StatelessWidget {
  const _Pile(this.items);
  final List<EntryLoc> items;

  @override
  Widget build(BuildContext context) {
    const step = 12.0;
    final top = [for (final i in items.take(3)) i.file];
    return ExcludeSemantics(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox.square(
          dimension: MacSizes.lookIcon * .75 + step * (top.length - 1),
          child: Stack(
            children: [
              for (final (n, file) in top.indexed.toList().reversed)
                PositionedDirectional(
                  start: step * n,
                  top: step * (top.length - 1 - n),
                  child: MacFileIcon(file: file, size: MacSizes.lookIcon * .75),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What is done most, at the bottom.
class _Actions extends ConsumerWidget {
  const _Actions({required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final scope = CommandScope(context, ref, pane: pane);
    return Container(
      height: s.size.previewActions,
      decoration: BoxDecoration(
        color: s.content,
        border: Border(top: BorderSide(color: s.barLine)),
      ),
      child: Row(
        children: [
          for (final (c, label) in [
            (AppCommands.share, 'Share'),
            (AppCommands.copy, 'Copy'),
          ])
            Expanded(
              child: _Action(
                glyph: macCommandGlyph(c, scope)!,
                label: label,
                blocked: c.blocked(scope),
                // Read again: something else may be selected since.
                onPressed: (_) =>
                    c.call(CommandScope(context, ref, pane: pane)),
              ),
            ),
          Expanded(
            child: _Action(
              glyph: Glyph.more,
              label: 'More',
              onPressed: (button) => showMacMenu(
                context,
                MacMenu.item,
                CommandScope(context, ref, pane: pane),
                below: button,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.glyph,
    required this.label,
    this.blocked,
    required this.onPressed,
  });

  final Glyph glyph;
  final String label;
  final String? blocked;
  final void Function(Rect button) onPressed;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final color = blocked == null ? s.glyph : s.glyphOff;
    return Tooltip(
      message: blocked ?? label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: blocked == null,
        label: label,
        hint: blocked,
        excludeSemantics: true,
        onTap: blocked == null ? () => _press(context) : null,
        child: InkWell(
          onTap: blocked == null ? () => _press(context) : null,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              MacIcon(glyph, size: MacSizes.toolbarIcon, color: color),
              const SizedBox(height: Space.x1),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: s.text(11, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _press(BuildContext context) {
    final box = context.findRenderObject()! as RenderBox;
    onPressed(box.localToGlobal(Offset.zero) & box.size);
  }
}
