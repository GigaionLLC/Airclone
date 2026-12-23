/// Large text: names grow in every view, and their cells with them.
library;

import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_layout.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_tile.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const _name = 'A rather long name of a file that takes two lines.txt';

void main() {
  for (final view in [
    ExplorerView.extraLarge,
    ExplorerView.large,
    ExplorerView.medium,
    ExplorerView.small,
    ExplorerView.list,
    ExplorerView.tiles,
  ]) {
    testWidgets('${view.name}: a name is twice as high at text size 2', (
      t,
    ) async {
      final heights = <double>[];
      for (final text in [1.0, 2.0]) {
        final cell = explorerCellsLayout(
          view,
          const Size(1200, 800),
          text: text,
        ).rect(0).size;
        await t.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(text)),
              child: Scaffold(
                body: Center(
                  child: SizedBox.fromSize(
                    size: cell,
                    child: ExplorerFileItem(
                      file: const RcloneFile(
                        name: _name,
                        path: _name,
                        isDir: false,
                        size: 5,
                      ),
                      view: view,
                      name: _name,
                      art: SizedBox.square(
                        dimension: ExplorerFileItem.artSize(view),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(t.takeException(), isNull);
        final name = t.renderObject<RenderParagraph>(
          find.descendant(
            of: find.text(_name),
            matching: find.byType(RichText),
          ),
        );
        final line = name.getFullHeightForCaret(const TextPosition(offset: 0));
        heights.add(line);
        // All of its lines are inside the cell.
        final drawn = t.getRect(find.text(_name));
        final room = t.getRect(find.byType(ExplorerFileItem));
        expect(drawn.bottom, lessThanOrEqualTo(room.bottom + .01));
        expect(drawn.height, greaterThanOrEqualTo(name.textSize.height - .01));
      }
      expect(heights.last, closeTo(heights.first * 2, 1));
    });
  }
}
