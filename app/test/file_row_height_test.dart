/// File rows are high enough for a finger and for large text in every skin, and
/// what scrolls to a row knows how high it is.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/file_row.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/shell_harness.dart';

const _touch = {TargetPlatform.android, TargetPlatform.iOS};

/// Enough files to scroll.
ShellClient _manyFiles() => ShellClient()
  ..folders = {
    '': [
      for (var i = 10; i < 90; i++)
        {'Name': 'f$i.txt', 'Path': 'f$i.txt', 'IsDir': false, 'Size': 2048},
    ],
  };

void main() {
  for (final skin in Skin.values) {
    for (final (device, size) in const [
      ('phone', Size(390, 844)),
      ('tablet', Size(820, 1180)),
    ]) {
      // The test font is drawn a full em wide, but as high as a real one.
      for (final scale in const [1.0, 2.0]) {
        testWidgets(
          '${skin.name}, $device, text at $scale',
          (tester) async {
            final platform = debugDefaultTargetPlatformOverride!;
            final shell = await pumpShell(
              tester,
              skin: skin,
              size: size,
              textScale: scale,
              client: _manyFiles(),
            );
            // Other parts of the shell do not fit text this wide.
            tester.takeException();
            final row = find.byType(FileRow).first;
            final height = tester.getSize(row).height;
            final least = _touch.contains(platform)
                ? kTouchRowHeight
                : SkinTokens.of(skin).rowHeight;
            expect(height, greaterThanOrEqualTo(least));
            // Nothing changes for a mouse and text of the usual size.
            if (scale == 1 && !_touch.contains(platform)) {
              expect(height, least);
            }
            for (final text
                in find
                    .descendant(of: row, matching: find.byType(RichText))
                    .evaluate()) {
              final box = text.renderObject! as RenderBox;
              // One line of it: neither names nor sizes should wrap.
              final needs = box.getMinIntrinsicHeight(double.infinity);
              expect(box.size.height, greaterThanOrEqualTo(needs));
            }

            // What "Show in folder" scrolls by.
            final home = tester.element(find.byType(HomeScreen));
            expect(AircloneTheme.rowHeightOf(home), height);
            shell.container
                .read(paneScrollProvider(0))
                .jumpTo(40 * AircloneTheme.rowHeightOf(home));
            await tester.pump();
            final list = tester.getRect(
              find.ancestor(of: row, matching: find.byType(Scrollable)).first,
            );
            final shown = find.ancestor(
              of: find.text('f50.txt'),
              matching: find.byType(FileRow),
            );
            expect(tester.getRect(shown).top, moreOrLessEquals(list.top));
            tester.takeException();
          },
          variant: const TargetPlatformVariant({
            TargetPlatform.windows,
            TargetPlatform.android,
            TargetPlatform.iOS,
          }),
        );
      }
    }
  }
}
