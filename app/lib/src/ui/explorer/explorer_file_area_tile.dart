import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../state/display_name.dart';
import '../../state/explorer_view.dart';
import '../../state/file_type_label.dart';
import '../format.dart';
import '../folder_size_cell.dart';
import '../../state/folder_sizes.dart';
import '../layout_kit/text_size.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import 'explorer_compact_row.dart';
import 'explorer_file_area_details.dart';
import 'explorer_style.dart';

const _font = 12.0;
const _line = 14.5; // under an icon
const _wideLine = 17.0; // tiles

/// One file or folder, in any of the flat views. Fills the box it is given.
class ExplorerFileItem extends StatelessWidget {
  const ExplorerFileItem({
    super.key,
    required this.file,
    required this.view,
    required this.art,
    required this.name,
    this.columns = const {},
    this.sizeAt,
    this.folder,
    this.folderWidth = 0,
    this.editor,
    this.selected = false,
    this.focused = false,
    this.hovered = false,
    this.dropTarget = false,
    this.faded = false,
    this.hidden = false,
    this.box = false,
    this.onBox,
    this.active = true,
    this.leading,
    this.leadingWidth = 0,
    this.expanded,
    this.onKeyboard = false,
    this.compact = false,
    this.ticked,
    this.tapOpens = false,
    this.corner,
    this.onSelect,
    this.onOpen,
  });

  final RcloneFile file;
  final FolderSizeAddress? sizeAt;
  final ExplorerView view;

  /// The icon or picture, [artSize] wide.
  final Widget art;

  /// The name to show, which is the new one while a rename is under way.
  final String name;

  /// The column widths, for Details.
  final Map<ExplorerColumn, double> columns;

  /// The folder it is in, in a column [folderWidth] wide after Name. For Details
  /// with items from more than one folder.
  final String? folder;
  final double folderWidth;

  /// Edits the name in its place.
  final Widget? editor;
  final bool selected;

  /// Draws the keyboard ring.
  final bool focused;
  final bool hovered;

  /// A drop now would go into this folder.
  final bool dropTarget;

  /// It was cut and not pasted yet.
  final bool faded;

  /// A hidden item: its icon is paler.
  final bool hidden;

  /// There is room for a box to tick, which shows under the mouse and while the
  /// item is selected. A press on it goes to [onBox] first.
  final bool box;
  final void Function(PointerDownEvent e)? onBox;

  /// Whether the pane is the one Delete and Cut act on. The other one's
  /// selection is plain grey.
  final bool active;

  /// Before the icon in Details, [leadingWidth] wide: the arrow of a tree.
  final Widget? leading;
  final double leadingWidth;

  /// Whether a folder in a tree is unfolded.
  final bool? expanded;

  /// The keyboard is on it, whether or not the ring shows.
  final bool onKeyboard;

  /// Details with everything under the name, for one narrow column.
  final bool compact;

  /// While fingers pick items: whether this one is. Null otherwise.
  final bool? ticked;

  /// One tap opens it, and a long one selects it.
  final bool tapOpens;

  /// Takes the end of the item: see `ExplorerItemCorner`. [ticked] is drawn by
  /// it then.
  final Widget? corner;

  /// Whether the picture is above the name, with the corner over it.
  static bool isAbove(ExplorerView view) =>
      view == ExplorerView.extraLarge ||
      view == ExplorerView.large ||
      view == ExplorerView.medium;

  /// What a screen reader does with it. The mouse is the file area's.
  final VoidCallback? onSelect;
  final VoidCallback? onOpen;

  static double artSize(ExplorerView view) => switch (view) {
    ExplorerView.extraLarge => 256,
    ExplorerView.large => 96,
    ExplorerView.medium || ExplorerView.tiles => 48,
    ExplorerView.content => 32,
    _ => 16,
  };

  /// What a box and the space after it take before an icon.
  static const boxRoom = 24.0;

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    final picture = faded || hidden ? Opacity(opacity: .5, child: art) : art;
    final listed = compact && view == ExplorerView.details;
    final item = switch (view) {
      _ when listed => _box(
        context,
        s,
        Row(
          children: [
            ?_check(),
            Expanded(
              child: ExplorerCompactRow(
                file: file,
                sizeAt: sizeAt,
                name: name,
                art: picture,
                editor: editor,
                faded: faded,
              ),
            ),
          ],
        ),
        padding: EdgeInsets.only(right: ticked == null ? 0 : 32),
      ),
      ExplorerView.extraLarge ||
      ExplorerView.large ||
      ExplorerView.medium => _iconAbove(context, s, picture),
      ExplorerView.tiles => _tile(context, s, picture),
      ExplorerView.content => _content(context, s, picture),
      ExplorerView.small ||
      ExplorerView.list => _iconBeside(context, s, picture),
      _ => _row(context, s, picture),
    };
    final above = isAbove(view);
    final body = switch (ticked) {
      _ when corner != null =>
        above
            ? Stack(
                fit: StackFit.expand,
                children: [
                  item,
                  Align(alignment: Alignment.topRight, child: corner),
                ],
              )
            : item,
      final on? => Stack(
        fit: StackFit.expand,
        children: [
          item,
          Align(
            alignment: listed ? Alignment.centerRight : Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.all(Space.x1),
              child: ExplorerCompactTick(on: on),
            ),
          ),
        ],
      ),
      // Over the corner of the picture, where it is in nobody's way.
      null when box && (above || view == ExplorerView.tiles) => Stack(
        fit: StackFit.expand,
        children: [
          item,
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(height: ExplorerFileItem.boxRoom, child: _check()),
          ),
        ],
      ),
      null => item,
    };
    final type = fileTypeLabel(file);
    return Semantics(
      container: true,
      selected: selected,
      expanded: expanded,
      focusable: onSelect != null,
      focused: onSelect != null && onKeyboard,
      // Only two of the views have the type in words.
      value:
          columns.isEmpty &&
              view != ExplorerView.tiles &&
              view != ExplorerView.content
          ? type
          : null,
      // As with the mouse: the first press selects and the next one opens.
      onTapHint: tapOpens
          ? 'open'
          : ticked != null
          ? 'select or not'
          : selected
          ? 'open'
          : 'select',
      onTap: editor != null
          ? null
          : tapOpens || selected && ticked == null
          ? onOpen
          : onSelect,
      onLongPressHint: tapOpens ? 'select' : null,
      onLongPress: tapOpens ? onSelect : null,
      customSemanticsActions: editor != null || onOpen == null
          ? null
          : {const CustomSemanticsAction(label: 'Open'): onOpen!},
      child: DefaultTextStyle.merge(
        style: TextStyle(fontSize: _font, letterSpacing: 0, color: s.c.text),
        child: body,
      ),
    );
  }

  Widget? _check() => !box
      ? null
      : _ItemBox(on: selected, shown: selected || hovered, onDown: onBox);

  Text _name(
    ExplorerStyle s, {
    int lines = 1,
    TextAlign? align,
    double? height,
  }) => Text(
    displayName(name),
    maxLines: lines,
    overflow: TextOverflow.ellipsis,
    textAlign: align,
    style: TextStyle(
      height: height == null ? null : height / _font,
      color: faded ? s.c.text.withValues(alpha: .55) : null,
    ),
  );

  Widget _box(
    BuildContext context,
    ExplorerStyle s,
    Widget child, {
    EdgeInsets padding = EdgeInsets.zero,
  }) {
    final dark = s.content.computeLuminance() < .5;
    final picked = active
        ? s.itemSelected
        : dark
        ? const Color(0xFF2B2B2B)
        : const Color(0xFFE2E2E2);
    return CustomPaint(
      foregroundPainter: focused || dropTarget
          ? _RingPainter(dropTarget ? s.c.primary : s.c.text, s.content)
          : null,
      child: AnimatedContainer(
        duration: motionDuration(context, const Duration(milliseconds: 83)),
        decoration: BoxDecoration(
          color: selected
              ? hovered
                    ? Color.alphaBlend(s.c.text.withValues(alpha: .04), picked)
                    : picked
              : hovered
              ? s.itemHover
              : s.itemHover.withValues(alpha: 0),
          borderRadius: BorderRadius.circular(Radii.sm),
        ),
        child: Padding(padding: padding, child: child),
      ),
    );
  }

  Widget _row(BuildContext context, ExplorerStyle s, Widget art) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 1),
    child: _box(
      context,
      s,
      Row(
        children: [
          for (final MapEntry(key: column, value: width)
              in columns.entries) ...[
            Container(
              width: width,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: column == ExplorerColumn.name
                  ? Row(
                      children: [
                        ?_check(),
                        if (leading != null)
                          SizedBox(width: leadingWidth, child: leading),
                        art,
                        const SizedBox(width: 8),
                        Expanded(child: editor ?? _name(s)),
                        ?corner,
                      ],
                    )
                  : column == ExplorerColumn.size &&
                        file.isDir &&
                        sizeAt != null
                  ? FolderSizeCell(
                      at: sizeAt!,
                      style: TextStyle(color: s.c.textMuted),
                    )
                  : Text(
                      column.textOf(context, file),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      textAlign: column == ExplorerColumn.size
                          ? TextAlign.right
                          : TextAlign.left,
                      style: TextStyle(color: s.c.textMuted),
                    ),
            ),
            if (folder case final folder? when column == ExplorerColumn.name)
              Container(
                width: folderWidth,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  displayName(folder),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: s.c.textMuted),
                ),
              ),
          ],
        ],
      ),
    ),
  );

  /// The highlight is as wide as the box but only as tall as the name needs.
  Widget _iconAbove(BuildContext context, ExplorerStyle s, Widget art) => Align(
    alignment: Alignment.topCenter,
    child: _box(
      context,
      s,
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            heightFactor: 1,
            child: FittedBox(fit: BoxFit.scaleDown, child: art),
          ),
          Flexible(
            child:
                editor ??
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: _name(
                    s,
                    lines: 2,
                    align: TextAlign.center,
                    height: _line,
                  ),
                ),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(vertical: 2),
    ),
  );

  Widget _iconBeside(BuildContext context, ExplorerStyle s, Widget art) => _box(
    context,
    s,
    Row(
      children: [
        ?_check(),
        art,
        const SizedBox(width: 6),
        Expanded(child: editor ?? _name(s)),
        ?corner,
      ],
    ),
    padding: EdgeInsets.only(left: 6, right: corner == null ? 6 : 0),
  );

  Widget _tile(BuildContext context, ExplorerStyle s, Widget art) => _box(
    context,
    s,
    Row(
      children: [
        art,
        const SizedBox(width: 6),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              // Never more than three lines: a name on two hides the size.
              final wraps =
                  editor == null &&
                  explorerTextWidth(context, name) > box.maxWidth;
              // Three lines fit in compact tiles too.
              final line = min(
                _wideLine,
                box.maxHeight / 3 / textScaleOf(context),
              );
              return Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  editor ?? _name(s, lines: 2, height: line),
                  _detail(s, fileTypeLabel(file), line),
                  if (!wraps && editor == null && !file.isDir && file.size >= 0)
                    _detail(s, humanSize(file.size), line),
                ],
              );
            },
          ),
        ),
        ?corner,
      ],
    ),
    padding: EdgeInsets.fromLTRB(8, 4, corner == null ? 8 : 0, 4),
  );

  /// The name over the type, and at the end when it was changed and its size. In
  /// a narrow pane the size goes beside the type.
  Widget _content(BuildContext context, ExplorerStyle s, Widget art) {
    final date = explorerDate(context, file.modTime);
    final size = file.isDir || file.size < 0 ? '' : humanSize(file.size);
    final text = MediaQuery.textScalerOf(context).scale(_font) / _font;
    Text fact(String t) => Text(
      t,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: s.c.textMuted, height: _wideLine / _font),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: s.c.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 1),
        child: _box(
          context,
          s,
          LayoutBuilder(
            builder: (context, room) {
              final wide = room.maxWidth >= 480 * text;
              return Row(
                children: [
                  ?_check(),
                  art,
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        editor ?? _name(s, height: _wideLine),
                        fact(
                          [
                            fileTypeLabel(file),
                            if (!wide && size.isNotEmpty) size,
                          ].join('  \u00b7  '),
                        ),
                      ],
                    ),
                  ),
                  if (wide)
                    SizedBox(
                      width: 220 * text,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          fact(date.isEmpty ? '' : 'Date modified: $date'),
                          fact(size.isEmpty ? '' : 'Size: $size'),
                        ],
                      ),
                    ),
                  ?corner,
                ],
              );
            },
          ),
          padding: EdgeInsets.only(left: 8, right: corner == null ? 8 : 0),
        ),
      ),
    );
  }

  Widget _detail(ExplorerStyle s, String text, double line) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(color: s.c.textMuted, height: line / _font),
  );
}

/// The box to tick an item with. Its room is always there, so nothing jumps
/// when it comes and goes.
class _ItemBox extends StatelessWidget {
  const _ItemBox({required this.on, required this.shown, this.onDown});
  final bool on;
  final bool shown;
  final void Function(PointerDownEvent e)? onDown;

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    // The item itself says that it is selected, and can be told to be.
    return ExcludeSemantics(
      child: Listener(
        key: const ValueKey('explorer item box'),
        behavior: HitTestBehavior.opaque,
        onPointerDown: onDown,
        child: SizedBox(
          width: ExplorerFileItem.boxRoom,
          height: double.infinity,
          child: !shown
              ? null
              : Align(
                  alignment: Alignment.centerLeft,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: s.content,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Icon(
                      on
                          ? FluentIcons.checkbox_checked_16_filled
                          : FluentIcons.checkbox_unchecked_16_regular,
                      size: 16,
                      color: on ? s.c.primary : s.c.textMuted,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// The heading of a group: an arrow that folds it, and what is in it.
class ExplorerGroupHeading extends StatelessWidget {
  const ExplorerGroupHeading({
    super.key,
    required this.title,
    required this.folded,
    required this.onFold,
    this.selected = false,
    this.hovered = false,
    this.focused = false,
  });

  final String title;
  final bool folded;

  /// What a screen reader does with it. The mouse is the file area's.
  final VoidCallback onFold;

  /// Every item of it is selected.
  final bool selected;
  final bool hovered;

  /// Draws the keyboard ring.
  final bool focused;

  /// Its height, with the space above it.
  static double heightOf(BuildContext context, {bool compact = false}) =>
      _above + (compact ? 24 : 32) * _grow(context);
  static const _above = 8.0;

  static double _grow(BuildContext context) =>
      max(1, MediaQuery.textScalerOf(context).scale(_font) / _font);

  /// How far from the left edge a press folds the group.
  static const arrow = 28.0;

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    return Semantics(
      container: true,
      header: true,
      expanded: !folded,
      label: title,
      focused: focused,
      onTapHint: folded ? 'unfold' : 'fold',
      onTap: onFold,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(top: _above),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected
                ? s.itemSelected
                : hovered
                ? s.itemHover
                : null,
            borderRadius: BorderRadius.circular(Radii.sm),
          ),
          // Under the title, which reaches the ring in compact rows.
          child: CustomPaint(
            painter: focused ? _RingPainter(s.c.text, s.content) : null,
            child: Row(
              children: [
                SizedBox(
                  width: arrow,
                  child: Icon(
                    folded
                        ? FluentIcons.chevron_right_12_regular
                        : FluentIcons.chevron_down_12_regular,
                    size: 12,
                    color: s.c.textMuted,
                  ),
                ),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      letterSpacing: 0,
                      color: s.c.text,
                    ),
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

/// Two-tone, so it shows on any background, selected or not.
class _RingPainter extends CustomPainter {
  const _RingPainter(this.outer, this.inner);
  final Color outer;
  final Color inner;

  @override
  void paint(Canvas canvas, Size size) {
    void ring(double inset, double width, double radius, Color color) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            (Offset.zero & size).deflate(inset),
            Radius.circular(radius),
          ),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = width
            ..color = color,
        );
    ring(2.5, 1, 2, inner);
    ring(1, 2, Radii.sm - 1, outer);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.outer != outer || old.inner != inner;
}
