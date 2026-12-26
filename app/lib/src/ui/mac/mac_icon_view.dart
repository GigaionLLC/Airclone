import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../state/browser_controller.dart';
import '../layout_kit/item_layout.dart';
import '../layout_kit/text_size.dart';
import 'mac_entries.dart';
import 'mac_item.dart';
import 'mac_style.dart';

/// Pictures with their names below, side by side.
class MacIconView extends StatelessWidget {
  const MacIconView({
    super.key,
    required this.layout,
    required this.scroll,
    required this.count,
    required this.tileAt,
  });

  final KitItemLayout layout;
  final ScrollController scroll;
  final int count;
  final Widget Function(BuildContext context, int index) tileAt;

  /// For pictures of size [icon] in a view of size [area].
  /// [above] them stays blank.
  static KitItemLayout layoutOf(
    BuildContext context,
    Size area,
    double icon, {
    double above = 0,
  }) {
    final sizes = MacStyle.of(context).size;
    return KitItemLayout.cells(
      area,
      MacScope.of(context).compact
          ? sizes.compactCellFor(icon, textScale: textScaleOf(context))
          : sizes.iconCellFor(icon),
      fill: true,
      above: above,
    );
  }

  @override
  Widget build(BuildContext context) => GridView.builder(
    controller: scroll,
    padding: EdgeInsets.fromLTRB(
      layout.inset.dx,
      layout.inset.dy,
      layout.inset.dx,
      28,
    ),
    gridDelegate: layout.grid.delegate,
    itemCount: count,
    itemBuilder: tileAt,
  );
}

/// One item of the icons: when it is selected, a grey square behind the picture
/// and a pill in the accent color behind the name.
class MacIconTile extends StatelessWidget {
  const MacIconTile({super.key, required this.item, required this.icon});
  final MacItem item;
  final double icon;

  static const _side = 4.0;

  /// The parts of [cell] that belong to the item, and are not blank space
  /// between items: the square with the picture, and the name.
  static ({Rect art, Rect name}) partsOf(
    BuildContext context,
    Rect cell,
    String name,
    double icon,
  ) {
    final s = MacStyle.of(context);
    final square = icon + 2 * MacSizes.iconSquareMore;
    final art = Rect.fromLTWH(
      cell.center.dx - square / 2,
      cell.top,
      square,
      square,
    );
    final room = cell.width - 2 * _side - 2 * MacSizes.pillPadding;
    final width = macTextWidth(context, name, s.text(12));
    final lines = width > room ? 2 : 1;
    final wide = (width > room ? room : width) + 2 * MacSizes.pillPadding;
    return (
      art: art,
      name: Rect.fromLTWH(
        cell.center.dx - wide / 2,
        art.bottom + MacSizes.pillGap,
        wide,
        lines * s.size.iconLabelLine + 2,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final square = item.selected || item.dropTarget;
    return MacItemSemantics(
      item: item,
      child: Opacity(
        opacity: item.faded ? .5 : 1,
        child: Column(
          children: [
            Container(
              width: icon + 2 * MacSizes.iconSquareMore,
              height: icon + 2 * MacSizes.iconSquareMore,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: square ? s.iconSquare : null,
                borderRadius: BorderRadius.circular(MacSizes.iconSquareRadius),
              ),
              foregroundDecoration: item.ringed || item.dropTarget
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(
                        MacSizes.iconSquareRadius,
                      ),
                      border: Border.all(color: s.accent, width: MacSizes.ring),
                    )
                  : null,
              child: MacItemArt(
                remote: item.remote,
                folder: item.row.parentPath,
                file: item.file,
                size: icon,
              ),
            ),
            const SizedBox(height: MacSizes.pillGap),
            Flexible(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: _side),
                child:
                    item.editor ??
                    MacNamePill(
                      item: item,
                      lines: 2,
                      height: s.size.iconLabelLine,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The name of an item below its picture, with the selection hugging it.
class MacNamePill extends StatelessWidget {
  const MacNamePill({
    super.key,
    required this.item,
    required this.lines,
    required this.height,
  });
  final MacItem item;
  final int lines;

  /// Of one line.
  final double height;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final style = s.text(12, color: item.selected ? s.onSelection : s.name);
    final scale = MediaQuery.textScalerOf(context).scale(style.fontSize!);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: MacSizes.pillPadding,
        vertical: 1,
      ),
      decoration: BoxDecoration(
        color: item.selected ? s.selection : null,
        borderRadius: BorderRadius.circular(MacSizes.pillRadius),
      ),
      // So that the pill is as wide as the longer of two lines.
      child: DefaultTextStyle.merge(
        textWidthBasis: TextWidthBasis.longestLine,
        child: MacName(
          displayName(item.name),
          lines: lines,
          align: TextAlign.center,
          style: style.copyWith(height: height / scale),
        ),
      ),
    );
  }
}

/// How large the icons of [pane] are, for the end of a bar.
class MacIconSizeSlider extends ConsumerWidget {
  const MacIconSizeSlider({super.key, required this.pane});
  final int pane;

  static const double least = 80;
  static const double most = 304;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final (icons, size) = ref.watch(
      paneProvider(
        pane,
      ).select((p) => (p.viewMode == ViewMode.grid, p.gridSize)),
    );
    if (!icons) return const SizedBox();
    return SizedBox(
      width: MacSizes.iconSlider,
      child: SliderTheme(
        data: SliderThemeData(
          trackHeight: 2,
          activeTrackColor: s.barText,
          inactiveTrackColor: s.barLine,
          thumbColor: s.barText,
          overlayShape: SliderComponentShape.noOverlay,
          thumbShape: const RoundSliderThumbShape(
            enabledThumbRadius: 5,
            elevation: 0,
          ),
        ),
        child: Slider(
          min: least,
          max: most,
          value: size.clamp(least, most),
          semanticFormatterCallback: (v) =>
              'Icons ${MacSizes.iconAt(v).round()} wide',
          onChanged: (v) =>
              ref.read(paneProvider(pane).notifier).setGridSize(v, most: most),
        ),
      ),
    );
  }
}
