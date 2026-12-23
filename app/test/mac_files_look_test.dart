/// The list, the icons, the gallery and the search results as they look, with
/// the letters of a real font. The pictures go to `build/explorer_shots/`.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/mac/mac_file_area.dart';
import 'package:airclone/src/ui/mac/mac_icon_view.dart';
import 'package:airclone/src/ui/mac/mac_list_row.dart';
import 'package:airclone/src/ui/mac/mac_list_view.dart';
import 'package:airclone/src/ui/mac/mac_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/mac_files.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

FilesClient _client() {
  final client = FilesClient();
  final top = client.folders!['']!;
  top
    ..removeWhere((e) => e['Name'] == 'unknown.bin')
    ..add(file('A rather long name of a report for 2026 final v2.docx'))
    ..add(file('beach.jpg', size: 3100000))
    ..add(file('Budget.xlsx', size: 48000))
    ..add(file('clip.mp4', size: 91000000))
    ..add(file('song.mp3', size: 5200000))
    ..add(file('backup.zip', size: 120000000));
  return client;
}

Color _painted(WidgetTester t, Finder row) {
  final box = t.widget<Container>(
    find.descendant(of: row, matching: find.byType(Container)).first,
  );
  return (box.decoration! as BoxDecoration).color!;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadMacFonts();
  });

  for (final brightness in Brightness.values) {
    testWidgets('pictures, ${brightness.name}', (t) async {
      final shell = await pumpMac(
        t,
        client: _client(),
        textScale: 1,
        size: const Size(1100, 640),
        brightness: brightness,
      );
      Future<void> shot(String name) async {
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        await macShot(t, 'files_${name}_${brightness.name}');
      }

      await shell.pane(0).expandNode('Photos');
      await t.pumpAndSettle();
      await clickFile(t, 'alpha.pdf');
      await clickFile(t, 'beach.jpg', shift: true);
      await clickFile(t, 'song.mp3', right: true);
      await shot('list_menu');
      await shell.press(LogicalKeyboardKey.escape);
      await shot('list');
      await clickFile(t, 'beach.jpg');
      await shell.press(LogicalKeyboardKey.enter);
      await shot('list_rename');
      await shell.press(LogicalKeyboardKey.escape);

      AppCommands.viewIcons.call(shell.scope());
      await t.pumpAndSettle();
      shell.pane(0).setSelection({
        'beach.jpg',
        'A rather long name of a report for 2026 final v2.docx',
      });
      await shot('icons');
      AppCommands.viewOneLarge.call(shell.scope());
      await t.pumpAndSettle();
      shell.pane(0).selectOnly('clip.mp4');
      await shot('gallery');
      AppCommands.viewFolders.call(shell.scope());
      shell.pane(0)
        ..setFilter('a')
        ..setSearchScope(SearchScope.subfolders);
      await t.pumpAndSettle();
      await shell.press(LogicalKeyboardKey.arrowDown);
      await shot('results');

      shell.pane(0).closeSearch();
      await t.pumpAndSettle();
      await clickFile(t, 'beta.txt');
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/lifecycle',
        const StringCodec().encodeMessage('AppLifecycleState.inactive'),
        (_) {},
      );
      await shot('behind');
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/lifecycle',
        const StringCodec().encodeMessage('AppLifecycleState.resumed'),
        (_) {},
      );
      await t.pumpAndSettle();
    }, variant: shellPlatform);
  }

  testWidgets('the measured sizes and colors', (t) async {
    final shell = await pumpMac(t, client: _client(), textScale: 1);
    await clickFile(t, 'alpha.pdf');
    final list = t.getRect(find.byType(MacListView));
    final row = t.getRect(find.byType(MacListRow).at(2));
    expect(row.height, 20);
    expect(row.top - list.top, 5 + 2 * 20);
    expect(_painted(t, rowOf('alpha.pdf')), const Color(0xFF0064E1));
    // The row beside it leaves its stripe to the one behind all rows.
    expect(
      (t
                  .widget<Container>(
                    find
                        .descendant(
                          of: rowOf('beta.txt'),
                          matching: find.byType(Container),
                        )
                        .first,
                  )
                  .decoration!
              as BoxDecoration)
          .color,
      isNull,
    );
    shell.pane(0).setViewMode(ViewMode.grid);
    await t.pumpAndSettle();
    final tile = find.byType(MacIconTile).first;
    expect(
      t.getSize(
        find.descendant(of: tile, matching: find.byType(Container)).first,
      ),
      const Size.square(72),
    );
    expect(t.getSize(tile).height, MacSizes.iconCell.height);
    // The pill is as wide as the name, not as the cell.
    final pill = find.descendant(
      of: rowOf('alpha.pdf'),
      matching: find.byType(MacNamePill),
    );
    final name = t.getSize(find.text('alpha.pdf').first);
    expect(t.getSize(pill).width, name.width + 2 * MacSizes.pillPadding);
    expect(t.getSize(pill).height, 18);
  }, variant: shellPlatform);

  testWidgets('names in any script, at 200% text, in a narrow pane', (t) async {
    const names = [
      '\u5199\u771f\u5e33.txt',
      '\u0645\u0644\u0641.pdf',
      '\u{1F3D6}\u{FE0F} beach.jpg',
    ];
    final client = FilesClient()
      ..folders = {
        '': [for (final n in names) file(n)],
      };
    final shell = await pumpMac(
      t,
      client: client,
      textScale: 2,
      size: const Size(900, 700),
      brightness: Brightness.dark,
    );
    for (final mode in [ViewMode.list, ViewMode.grid, ViewMode.gallery]) {
      shell.pane(0).setViewMode(mode);
      // The preview of the gallery goes on loading: nobody answers it here.
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(t.takeException(), isNull);
      expect(namesOf(t).toSet(), names.toSet());
      for (final e in rowOf(names.first).evaluate()) {
        expect(e.size!.height, greaterThan(30));
      }
    }
    expect(find.byType(MacFileArea), findsOneWidget);
  }, variant: shellPlatform);
}
