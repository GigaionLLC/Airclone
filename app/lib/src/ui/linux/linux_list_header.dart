import 'package:flutter/material.dart';

import '../../state/linux_options.dart';
import '../column_header.dart' show SortKey;
import 'linux_icons.dart';
import 'linux_list_row.dart' show linuxDateEnd;
import 'linux_list_view.dart';
import 'linux_style.dart';

/// The titles over the list. One sorts by its column, and turns the order round
/// when it is the one already. No menu.
class LinuxListHeader extends StatelessWidget {
  const LinuxListHeader({
    super.key,
    required this.fit,
    required this.sorted,
    required this.ascending,
    this.fullDates = false,
    required this.onSort,
  });

  final LinuxListFit fit;

  /// Null for results, which stand in the order of how well they match.
  final SortKey? sorted;
  final bool ascending;
  final bool fullDates;
  final ValueChanged<SortKey>? onSort;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: LinuxStyle.of(context).size.listHeader,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: LinuxSizes.listInset),
      child: Row(
        // A press above or below the words counts too.
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _title(
              context,
              'Name',
              SortKey.name,
              const EdgeInsetsDirectional.only(start: LinuxSizes.listIconStart),
            ),
          ),
          for (final MapEntry(key: column, value: width) in fit.columns.entries)
            SizedBox(
              width: width,
              child: _title(
                context,
                column.label,
                switch (column) {
                  LinuxColumn.size => SortKey.size,
                  LinuxColumn.type => SortKey.type,
                  LinuxColumn.modified => SortKey.modified,
                },
                column == LinuxColumn.modified
                    ? EdgeInsetsDirectional.only(
                        end: linuxDateEnd(full: fullDates),
                      )
                    : EdgeInsets.zero,
              ),
            ),
        ],
      ),
    ),
  );

  Widget _title(
    BuildContext context,
    String text,
    SortKey key,
    EdgeInsetsGeometry padding,
  ) {
    final s = LinuxStyle.of(context);
    final on = sorted == key;
    final sort = onSort;
    return Semantics(
      button: sort != null,
      header: true,
      label: !on
          ? text
          : '$text, sorted ${ascending ? 'upwards' : 'downwards'}',
      excludeSemantics: true,
      onTap: sort == null ? null : () => sort(key),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: sort == null ? null : () => sort(key),
        child: Padding(
          padding: padding,
          child: Row(
            children: [
              Flexible(
                child: Text(
                  text,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: s.columnTitle,
                ),
              ),
              if (on) ...[
                const SizedBox(width: LinuxSizes.sidebarInset),
                LinuxIcon(
                  ascending ? Glyph.chevronUp : Glyph.chevronDown,
                  size: LinuxStyle.smallSize,
                  color: s.color.second,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
