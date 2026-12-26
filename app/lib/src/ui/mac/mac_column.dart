/// One column: the rows of a folder, or what there is to say instead.
library;

import 'dart:math' as math;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../state/display_name.dart';
import '../../rclone/models/remote.dart';
import '../../state/column_view.dart';
import '../../state/tree_state.dart' show leafOf;
import 'mac_icons.dart';
import 'mac_item.dart';
import 'mac_style.dart';

/// What the pointer does in a column. [row] is null beside the rows, and [at] is
/// in scrolled coordinates.
typedef MacColumnPress =
    void Function(MacColumnState column, PointerDownEvent e, int? row);

/// The rows of [listing], or [message] while there are none. It selects nothing
/// by itself: the pointer goes to whoever made it.
class MacColumn extends StatefulWidget {
  const MacColumn({
    super.key,
    required this.remote,
    required this.folder,
    required this.name,
    required this.number,
    required this.listing,
    required this.selected,
    required this.message,
    required this.onPress,
    required this.onHold,
    required this.onOpenRow,
    required this.onSelect,
    this.open,
    this.focused,
    this.ringed,
    this.dropOn,
    this.takesDrop = false,
    this.notice,
    this.start = 0,
    this.onScrolled,
    this.box,
    this.renaming,
    this.editor,
    required this.nameOf,
    required this.isFaded,
  });

  final Remote remote;
  final String folder;
  final String name;

  /// Its place among the columns, from 1, as a screen reader says it.
  final int number;
  final ColumnListing? listing;
  final bool Function(String path) selected;
  final Widget message;
  final MacColumnPress onPress;
  final void Function(int? row, Offset global)? onHold;

  /// A press on the open row that the folder does not list.
  final VoidCallback onOpenRow;
  final ValueChanged<String> onSelect;

  /// The row that is open in the next column.
  final String? open;

  /// The row the keyboard is on. It is kept in view.
  final int? focused;

  /// The row a menu is open for.
  final String? ringed;
  final String? dropOn;
  final bool takesDrop;

  /// Above the rows, when they are not the whole truth.
  final Widget? notice;
  final double start;
  final ValueChanged<double>? onScrolled;

  /// The selection box, in scrolled coordinates.
  final Rect? box;
  final String? renaming;
  final Widget Function(RcloneFile file)? editor;

  /// How a name is shown, which can be without its ending.
  final String Function(RcloneFile file) nameOf;

  /// Whether it is drawn paler: hidden, or about to be moved away by a paste.
  final bool Function(RcloneFile file) isFaded;

  /// Whether [open] is a folder this one does not list: it may show only a part
  /// of what is in it.
  static bool isUnlisted(ColumnListing? listing, String? open) =>
      open != null &&
      listing != null &&
      (listing.files != null || listing.error != null) &&
      !listing.hasFolder(open);

  @override
  State<MacColumn> createState() => MacColumnState();
}

class MacColumnState extends State<MacColumn> {
  late final ScrollController _scroll = ScrollController(
    initialScrollOffset: _startAt(),
  )..addListener(() => widget.onScrolled?.call(_scroll.offset));
  final _area = GlobalKey();
  double _rowHeight = 0;

  String get folder => widget.folder;
  ColumnListing? get listing => widget.listing;
  List<RcloneFile> get _rows => widget.listing?.rows ?? const [];

  RenderBox? get area => _area.currentContext?.findRenderObject() as RenderBox?;
  double get offset => _scroll.hasClients ? _scroll.offset : 0;
  double get rowHeight => _rowHeight;
  int get pageRows => _scroll.hasClients
      ? math.max(1, _scroll.position.viewportDimension ~/ _rowHeight - 1)
      : 1;

  /// The rows on screen, for fitting the width to them.
  Iterable<RcloneFile> get inView {
    final rows = _rows;
    if (rows.isEmpty) return rows;
    final first = (offset / _rowHeight).floor().clamp(0, rows.length - 1);
    return rows.skip(first).take(pageRows + 2);
  }

  /// The row at [dy] of the area.
  int? rowAt(double dy) {
    if (dy < 0 || _rowHeight == 0) return null;
    final row = (dy + offset) ~/ _rowHeight;
    return row < _rows.length ? row : null;
  }

  /// Rows between two heights in scrolled coordinates.
  Iterable<String> pathsBetween(double top, double bottom) {
    final paths = widget.listing?.paths ?? const <String>[];
    if (paths.isEmpty || bottom < 0) return const [];
    final from = math.max(0, top ~/ _rowHeight);
    final to = math.min(paths.length, bottom ~/ _rowHeight + 1);
    return from >= to ? const [] : paths.getRange(from, to);
  }

  bool scrollBy(double by) {
    if (by == 0 || !_scroll.hasClients) return false;
    final p = _scroll.position;
    final to = (p.pixels + by).clamp(0.0, p.maxScrollExtent).toDouble();
    if (to == p.pixels) return false;
    _scroll.jumpTo(to);
    return true;
  }

  double _startAt() => math.max(0, widget.start);

  int? get _kept =>
      widget.focused ??
      (widget.open == null ? null : widget.listing?.rowOf(widget.open!));

  @override
  void initState() {
    super.initState();
    _keepInView();
  }

  @override
  void didUpdateWidget(MacColumn oldWidget) {
    super.didUpdateWidget(oldWidget);
    final came =
        (oldWidget.listing?.rows ?? const []).isEmpty && _rows.isNotEmpty;
    if (widget.focused != oldWidget.focused ||
        widget.open != oldWidget.open ||
        came) {
      _keepInView();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _keepInView() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _kept;
      if (!mounted || row == null || !_scroll.hasClients) return;
      final p = _scroll.position;
      final top = row * _rowHeight;
      final to = top < p.pixels
          ? top
          : top + _rowHeight > p.pixels + p.viewportDimension
          ? top + _rowHeight - p.viewportDimension
          : p.pixels;
      if (to != p.pixels) _scroll.jumpTo(to.clamp(0, p.maxScrollExtent));
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    _rowHeight = s.size.columnRow;
    final count = widget.listing?.rows?.length;
    final open = widget.open;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: [
        widget.name,
        'column ${widget.number}',
        if (count != null) count == 1 ? '1 item' : '$count items',
      ].join(', '),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: widget.takesDrop
              ? Border.all(color: s.accent, width: MacSizes.ring)
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ?widget.notice,
            if (open != null && MacColumn.isUnlisted(widget.listing, open))
              _unlisted(context, s, open),
            Expanded(
              child: GestureDetector(
                supportedDevices: const {
                  PointerDeviceKind.touch,
                  PointerDeviceKind.stylus,
                },
                onLongPressStart: widget.onHold == null
                    ? null
                    : (d) => widget.onHold!(
                        rowAt(area!.globalToLocal(d.globalPosition).dy),
                        d.globalPosition,
                      ),
                excludeFromSemantics: true,
                child: Listener(
                  key: _area,
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (e) =>
                      widget.onPress(this, e, rowAt(e.localPosition.dy)),
                  child: _rows.isEmpty
                      ? widget.message
                      : Stack(
                          fit: StackFit.expand,
                          children: [
                            ListView.builder(
                              controller: _scroll,
                              primary: false,
                              padding: EdgeInsets.zero,
                              itemExtent: _rowHeight,
                              itemCount: _rows.length,
                              itemBuilder: (context, i) => _row(context, s, i),
                            ),
                            if (widget.box case final box?) _box(s, box),
                          ],
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _box(MacStyle s, Rect box) => AnimatedBuilder(
    animation: _scroll,
    builder: (context, _) => Stack(
      children: [
        Positioned.fromRect(
          rect: box.shift(Offset(0, -offset)),
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: s.accent.withValues(alpha: .18),
                border: Border.all(color: s.accent),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _row(BuildContext context, MacStyle s, int i) {
    final file = _rows[i];
    final path = widget.listing!.paths[i];
    return MacColumnRow(
      key: ValueKey((path, i)),
      file: file,
      name: widget.nameOf(file),
      faded: widget.isFaded(file),
      art: MacItemArt(
        remote: widget.remote,
        folder: widget.folder,
        file: file,
        size: MacSizes.listIcon,
      ),
      selected: widget.selected(path),
      open: file.isDir && path == widget.open,
      ringed: path == widget.ringed || path == widget.dropOn,
      focused: i == widget.focused,
      editor: path == widget.renaming ? widget.editor?.call(file) : null,
      onTap: () => widget.onSelect(path),
    );
  }

  /// The folder the columns go on with, which its parent does not show us.
  Widget _unlisted(BuildContext context, MacStyle s, String open) =>
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: widget.onOpenRow,
        child: SizedBox(
          height: _rowHeight,
          child: MacColumnRow(
            file: RcloneFile(
              name: leafOf(open),
              path: open,
              isDir: true,
              size: -1,
            ),
            art: const MacIcon(Glyph.folder, size: MacSizes.listIcon),
            selected: false,
            open: true,
            note: 'not listed',
            onTap: widget.onOpenRow,
          ),
        ),
      );
}

/// A file or folder in a column: blue when it is selected, grey when it is the
/// way to the open folder.
class MacColumnRow extends StatelessWidget {
  const MacColumnRow({
    super.key,
    required this.file,
    this.name,
    required this.art,
    required this.selected,
    required this.open,
    this.faded = false,
    this.ringed = false,
    this.focused = false,
    this.note,
    this.editor,
    required this.onTap,
  });

  final RcloneFile file;

  /// Instead of the one of [file].
  final String? name;
  final Widget art;
  final bool selected;
  final bool open;
  final bool faded;
  final bool ringed;
  final bool focused;
  final String? note;

  /// In place of the name.
  final Widget? editor;

  /// For a screen reader; the pointer is the column's.
  final VoidCallback onTap;

  /// Between the edge of the fill and the picture, and the picture and the name.
  static const double pad = 6;

  /// Where the name begins.
  static const double nameStart =
      MacSizes.columnInset + pad + MacSizes.listIcon + pad;

  /// What stands behind the name.
  static const double nameEnd =
      MacSizes.columnArrowFromLine + MacSizes.arrowRoom / 2;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final (fill, color) = selected
        ? (s.selection, s.onSelection)
        : open
        ? (s.openPath, s.onOpenPath)
        : (null, s.name);
    const radius = BorderRadius.all(Radius.circular(MacSizes.columnRadius));
    return Semantics(
      container: true,
      selected: selected,
      focused: focused,
      label: [
        displayName(file.name),
        if (file.isDir) 'folder',
        ?note,
      ].join(', '),
      value: open ? 'open' : null,
      onTap: onTap,
      explicitChildNodes: editor != null,
      child: Opacity(
        opacity: faded ? .5 : 1,
        child: Stack(
          children: [
            if (fill != null || ringed)
              Positioned.fill(
                left: MacSizes.columnInset,
                right: MacSizes.columnInset,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: fill,
                    borderRadius: radius,
                    border: ringed
                        ? Border.all(color: s.accent, width: MacSizes.ring)
                        : null,
                  ),
                ),
              ),
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: MacSizes.columnInset + pad,
                  end: MacSizes.columnArrowFromLine - MacSizes.arrowRoom / 2,
                ),
                child: Row(
                  children: [
                    ExcludeSemantics(child: art),
                    const SizedBox(width: pad),
                    Expanded(
                      child:
                          editor ??
                          ExcludeSemantics(
                            child: MacName(
                              name ?? file.name,
                              style: s.text(13, color: color),
                            ),
                          ),
                    ),
                    if (note case final note?)
                      ExcludeSemantics(
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(start: pad),
                          child: Text(
                            displayText(note),
                            style: s.text(11, color: color),
                          ),
                        ),
                      ),
                    if (file.isDir)
                      MacFolderArrow(color: selected ? color : s.detail)
                    else
                      const SizedBox(width: MacSizes.arrowRoom),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
