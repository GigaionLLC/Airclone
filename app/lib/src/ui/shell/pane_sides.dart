/// Split in the Airclone layout: its button, the x of a side, and how two sides
/// look. Each pane has tabs and a toolbar of its own.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/pane_layout.dart';
import '../commands/app_commands.dart';
import '../commands/split_commands.dart';
import '../icons/app_glyph.dart';
import '../layout_kit/drag.dart';
import '../layout_kit/sides.dart';
import '../layout_kit/text_size.dart';
import '../theme/tokens.dart';
import '../touch.dart';

/// Whether pane [index] has the Split button in its bar: with both on the
/// screen only the first has, as there is one split.
bool paneHasSplitButton(BuildContext context, WidgetRef ref, int index) =>
    ref.watch(singlePaneProvider) ||
    index == 0 ||
    !(KitSideScope.of(context)?.both ?? false);

/// Whether pane [index] has the x of a side in its bar. With one side at a time
/// it is beside the names.
bool paneHasClose(BuildContext context) =>
    KitSideScope.of(context)?.both ?? false;

/// Whether pane [index] is the side in use, or null while no other side is on
/// the screen beside it.
bool? paneInUse(BuildContext context, WidgetRef ref, int index) =>
    paneHasClose(context) ? ref.watch(activePaneProvider) == index : null;

/// The line under the header of pane [index]: in the accent color for the side
/// in use, so that it does not look like the line between the sides.
BorderSide paneHeadLine(BuildContext context, WidgetRef ref, int index) {
  final c = AircloneTheme.of(context);
  return switch (paneInUse(context, ref, index)) {
    null => BorderSide(color: c.border),
    true => BorderSide(color: c.primary, width: PaneSides.line),
    false => BorderSide(color: c.border, width: PaneSides.line),
  };
}

/// Split, or close the split again: a sign and the word.
class PaneSplitButton extends ConsumerStatefulWidget {
  const PaneSplitButton({super.key, this.word = true, this.touch = false});

  /// Without it there is only the sign.
  final bool word;
  final bool touch;

  static TextStyle _text({required bool touch}) =>
      TextStyle(fontSize: touch ? 14 : 12, fontWeight: FontWeight.w500);

  /// How wide it is with its word.
  static double widthOf(BuildContext context, {bool touch = false}) =>
      (touch ? 20 : 16) +
      6 +
      textWidth(context, SplitButtonLook.label, _text(touch: touch)) +
      2 * (Space.x2 + 1);

  @override
  ConsumerState<PaneSplitButton> createState() => _PaneSplitButtonState();
}

class _PaneSplitButtonState extends ConsumerState<PaneSplitButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final look = SplitButtonLook.watch(context, ref);
    final color = look.dim
        ? c.textFaint
        : look.on
        ? c.primary
        : widget.word
        ? c.text
        : c.textMuted;
    void press() => AppCommands.splitView.run!(CommandScope(context, ref));
    final touch = widget.touch;
    return Tooltip(
      message: look.tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        button: true,
        toggled: look.on,
        label: SplitButtonLook.label,
        hint: look.tooltip,
        onTap: press,
        excludeSemantics: true,
        child: InkWell(
          onTap: press,
          onFocusChange: (on) => setState(() => _focused = on),
          borderRadius: BorderRadius.circular(Radii.sm),
          focusColor: Colors.transparent,
          child: Container(
            constraints: BoxConstraints(
              minWidth: touch ? kMinInteractiveDimension : 32,
              minHeight: touch ? kMinInteractiveDimension : 28,
            ),
            padding: EdgeInsets.symmetric(
              horizontal: widget.word ? Space.x2 : 0,
            ),
            decoration: BoxDecoration(
              color: look.on ? c.primary.withValues(alpha: .14) : null,
              borderRadius: BorderRadius.circular(Radii.sm),
              border: Border.all(
                width: _focused ? 2 : 1,
                color: _focused
                    ? c.primary
                    : widget.word && !look.on
                    ? c.border
                    : Colors.transparent,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AppGlyph(
                  Glyph.splitView,
                  size: touch ? 20 : 16,
                  color: color,
                  style: GlyphStyle.soft,
                ),
                if (widget.word) ...[
                  const SizedBox(width: 6),
                  Text(
                    SplitButtonLook.label,
                    style: PaneSplitButton._text(
                      touch: touch,
                    ).copyWith(color: color),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The x that closes the side of pane [index]. The other one stays.
class PaneCloseButton extends ConsumerWidget {
  const PaneCloseButton({super.key, required this.index, this.touch = false});
  final int index;
  final bool touch;

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    key: ValueKey('close side $index'),
    onPressed: () => closeSplitSide(context, ref, index),
    icon: Icon(
      Icons.close,
      size: touch ? 20 : 15,
      semanticLabel: _nameOf(ref, index),
    ),
    color: AircloneTheme.of(context).textMuted,
    tooltip: 'Close this side',
    visualDensity: touch ? null : VisualDensity.compact,
  );
}

String _nameOf(WidgetRef ref, int index) => ref.watch(
  paneProvider(index).select(
    (s) => s.activeIsConsole
        ? 'Console'
        : s.remote == null
        ? 'Home'
        : s.path.isEmpty
        ? s.remote!.name
        : s.path.split('/').last,
  ),
);

/// Two sides of [BrowserPane]s. The toolbar of a pane is its head, which shows
/// whether it is the side in use, see [paneInUse].
class PaneSides extends StatelessWidget {
  const PaneSides({
    super.key,
    required this.side,
    this.bars = 77 + line,
    this.orientation = PaneSplitOrientation.adaptive,
  });
  final Widget Function(int index) side;

  /// How high the bars of a pane are.
  final double bars;
  final PaneSplitOrientation orientation;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final touch = isTouchPrimary;
    return KitSides(
      look: KitSidesLook(
        heights: (
          head: bars,
          titles: touch ? 0 : scaledHeight(context, 28),
          row: AircloneTheme.rowHeightOf(context),
        ),
        touch: touch,
        grip: touch ? 24 : 7,
        line: c.border,
        accent: c.primary,
        note: TextStyle(fontSize: 13, color: c.text),
        noteFill: c.surface,
        link: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: c.primary,
        ),
        dropLabel: (target) => KitDropLabel(
          target,
          background: c.surfaceRaised,
          border: c.border,
          text: c.text,
          accent: c.primary,
          moveIcon: Icons.arrow_forward,
          copyIcon: Icons.add,
        ),
      ),
      orientation: orientation,
      noted: false,
      head: (_, index, {onShow}) => onShow == null
          ? const SizedBox.shrink()
          : _Name(index: index, onShow: onShow),
      side: (_, index) => side(index),
    );
  }

  /// Under the header of a side, see [paneHeadLine].
  static const double line = 2;
}

/// One of the two names where there is room for one side.
class _Name extends ConsumerWidget {
  const _Name({required this.index, required this.onShow});
  final int index;
  final VoidCallback onShow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final active = ref.watch(activePaneProvider) == index;
    final touch = isTouchPrimary;
    return Material(
      color: c.surface,
      child: Container(
        height: scaledHeight(context, touch ? kMinInteractiveDimension : 34),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(width: 2, color: active ? c.primary : c.border),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Semantics(
                container: true,
                button: true,
                selected: active,
                label: 'Side ${index + 1} of 2',
                child: InkWell(
                  onTap: onShow,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.x3),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        _nameOf(ref, index),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: active ? c.text : c.textMuted,
                          fontWeight: active
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (active) PaneCloseButton(index: index, touch: touch),
          ],
        ),
      ),
    );
  }
}

/// The sentence on a side of a split that has nothing open yet, or nothing.
class PaneNote extends ConsumerWidget {
  const PaneNote({super.key, required this.index});
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(singlePaneProvider)) return const SizedBox.shrink();
    final c = AircloneTheme.of(context);
    return Container(
      width: double.infinity,
      color: c.surface,
      padding: const EdgeInsets.fromLTRB(Space.x5, Space.x2, Space.x5, 0),
      child: Text(
        kChooseForSide,
        style: TextStyle(fontSize: 13, color: c.text),
      ),
    );
  }
}
