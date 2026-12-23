/// Searching in the files of Linux Style.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/layout_options.dart';
import 'package:airclone/src/ui/linux/linux_list_row.dart';
import 'package:airclone/src/ui/linux/linux_search_results.dart';
import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

/// Lists everything below a folder at once when it is asked to.
class _Client extends LinuxFilesClient {
  _Client() {
    folders = linuxFiles().folders;
  }

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'operations/list' &&
        (params?['opt'] as Map?)?['recurse'] == true) {
      calls.add((method, params!));
      return {
        'list': [
          for (final files in folders!.values)
            for (final f in files) {...f}..remove('ModTime'),
        ],
      };
    }
    return super.rpc(method, params);
  }
}

void main() {
  Future<Shell> pump(WidgetTester t) => pumpLinux(t, client: _Client());
  int scans(Shell shell) => shell.client
      .sent('operations/list')
      .where((p) => (p['opt'] as Map?)?['recurse'] == true)
      .length;
  EditableTextState field(WidgetTester t) =>
      t.state(find.byType(EditableText).first);

  testWidgets('a letter begins it, and the next one goes on', (t) async {
    final shell = await pump(t);
    await shell.type(_K.keyU, 'u');
    expect(shell.state(0).filter, 'u');
    expect(field(t).widget.focusNode.hasFocus, isTrue);
    final now = field(t).textEditingValue;
    expect(
      (now.text, now.selection),
      ('u', const TextSelection.collapsed(offset: 1)),
    );
    expect(shell.names, ['dune.txt']);
    // The first result is selected, so that Enter opens it.
    expect(shell.selected, {'dune.txt'});
    // Nothing was asked of the remote for it.
    expect(scans(shell), 0);
  }, variant: shellPlatform);

  testWidgets('"/" and a letter with Ctrl begin none', (t) async {
    final shell = await pump(t);
    await t.sendKeyDownEvent(_K.controlLeft);
    await shell.type(_K.keyU, 'u');
    await t.sendKeyUpEvent(_K.controlLeft);
    await shell.type(_K.minus, '-');
    expect(shell.state(0).filter, '');
  }, variant: shellPlatform);

  testWidgets('at its end the selection and the place are back', (t) async {
    final shell = await pump(t);
    await shell.click('apple.txt');
    await shell.click('Trip', hold: _K.controlLeft);
    shell.pane(0).setFilter('dune');
    await t.pumpAndSettle();
    expect(shell.selected, {'dune.txt'});
    shell.pane(0).setFilter('');
    await t.pumpAndSettle();
    expect(shell.selected, {'apple.txt', 'Trip'});
    // What was picked among the results stays picked.
    shell.pane(0).setFilter('txt');
    await t.pumpAndSettle();
    await shell.click('dune.txt');
    shell.pane(0).setFilter('');
    await t.pumpAndSettle();
    expect(shell.selected, {'dune.txt'});
  }, variant: shellPlatform);

  testWidgets('a search waits behind All locations, and its end brings back '
      'what was selected before it', (t) async {
    final shell = await pump(t);
    await shell.click('apple.txt');
    await shell.click('Trip', hold: _K.controlLeft);
    await shell.type(_K.keyU, 'u');
    expect(shell.selected, {'dune.txt'});
    await shell.press(_K.keyT, ctrl: true);
    shell.pane(0).goHome();
    await t.pumpAndSettle();
    expect(shell.names, isEmpty);
    await shell.press(_K.tab, ctrl: true);
    expect(shell.state(0).filter, 'u');
    await shell.press(_K.keyF, ctrl: true);
    await shell.press(_K.escape);
    expect(shell.selected, {'apple.txt', 'Trip'});
  }, variant: shellPlatform);

  testWidgets('of the results below, one from this folder stays selected; one '
      'from another folder selects nothing here', (t) async {
    final shell = await pump(t);
    await shell.click('zebra.pdf');
    Future<void> pick(String path) async {
      shell.pane(0)
        ..setFilter('apple')
        ..setSearchScope(SearchScope.subfolders);
      await t.pumpAndSettle();
      await shell.click(path);
      await shell.press(_K.escape);
      expect(shell.state(0).search.inSubfolders, isFalse);
    }

    await pick('apple.txt');
    expect(shell.selected, {'apple.txt'});
    await pick('Beach/apple.txt');
    expect(shell.selected, {'apple.txt'});
    await shell.press(_K.delete);
    await shell.sayYes();
    expect(shell.deleted, ['deletefile apple.txt']);
  }, variant: shellPlatform);

  testWidgets('no result: it offers the subfolders, and does not start by '
      'itself', (t) async {
    final shell = await pump(t);
    shell.pane(0).setFilter('shell');
    await t.pumpAndSettle();
    expect(find.text('No results'), findsOneWidget);
    expect(shell.selected, isEmpty);
    expect(scans(shell), 0);
    await t.tap(find.text('Search in subfolders'));
    await t.pumpAndSettle();
    expect(scans(shell), 1);
    expect(shell.names, ['Beach/Deep/shell.txt']);
    expect(shell.state(0).search.selectedPath, 'Beach/Deep/shell.txt');
    expect(find.text('Beach / Deep'), findsOneWidget);
    expect(shell.pill, startsWith('"shell.txt" selected'));
  }, variant: shellPlatform);

  testWidgets('results stand in the view in use, and Delete takes the one '
      'that is selected, from its own folder', (t) async {
    final shell = await pump(t);
    shell.pane(0)
      ..setFilter('apple')
      ..setSearchScope(SearchScope.subfolders);
    await t.pumpAndSettle();
    expect(shell.names, ['apple.txt', 'Beach/apple.txt']);
    expect(find.byType(LinuxListRow), findsNWidgets(2));
    await shell.grid();
    expect(find.byType(LinuxListRow), findsNothing);
    expect(shell.names, ['apple.txt', 'Beach/apple.txt']);
    await shell.click('apple.txt');
    await shell.press(_K.arrowRight, shift: true);
    // One at a time.
    expect(shell.state(0).search.selectedPath, 'Beach/apple.txt');
    await shell.press(_K.delete);
    await shell.sayYes();
    expect(shell.deleted, ['deletefile Beach/apple.txt']);
  }, variant: shellPlatform);

  testWidgets('a result that was deleted is gone, also with folders open in '
      'place', (t) async {
    final shell = await pump(t);
    await shell.options((o) => o.copyWith(foldersOpen: true));
    for (final open in [false, true]) {
      if (open) await shell.pane(0).expandNode('Beach');
      final name = open ? 'shell' : 'sand';
      final folder = open ? 'Beach/Deep' : 'Beach';
      shell.pane(0)
        ..setFilter(name)
        ..setSearchScope(SearchScope.subfolders);
      await t.pumpAndSettle();
      expect(shell.names, ['$folder/$name.txt']);
      await shell.click('$folder/$name.txt');
      await shell.press(_K.delete);
      shell.client.folders![folder]!.removeWhere(
        (f) => f['Name'] == '$name.txt',
      );
      await shell.sayYes();
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(shell.names, isEmpty);
      expect(shell.state(0).search.selectedPath, isNull);
      // Nor does a new search find it in what the last one had listed.
      shell.pane(0).closeSearch();
      shell.pane(0)
        ..setFilter(name)
        ..setSearchScope(SearchScope.subfolders);
      await t.pumpAndSettle();
      expect(shell.names, isEmpty);
      shell.pane(0).closeSearch();
      await t.pumpAndSettle();
    }
  }, variant: shellPlatform);

  testWidgets('hidden files that are not shown are counted, not listed', (
    t,
  ) async {
    final shell = await pump(t);
    shell.container
        .read(layoutOptionsProvider.notifier)
        .change((o) => o.copyWith(hiddenItems: false));
    shell.pane(0).setFilter('profile');
    await t.pumpAndSettle();
    expect(shell.names, isEmpty);
    expect(find.textContaining('1 hidden file is not shown.'), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('what was not searched is said over the results', (t) async {
    Future<void> show(PaneSearch search) => t.pumpWidget(
      MaterialApp(
        home: Material(child: LinuxResultsNote(search: search)),
      ),
    );
    await show(
      const PaneSearch(
        scope: SearchScope.subfolders,
        status: SearchScanStatus.done,
        truncated: true,
        scanned: 250000,
        hiddenNames: 2,
      ),
    );
    // Without a result the page in the middle says it.
    expect(find.byType(Text), findsNothing);
    await show(
      PaneSearch(
        scope: SearchScope.subfolders,
        status: SearchScanStatus.done,
        hits: hitsFromListing([RcloneFile.fromJson(linuxEntry('a'))], '').$1,
        truncated: true,
        scanned: 250000,
        hiddenNames: 2,
      ),
    );
    expect(
      find.text(
        'Only the first 250000 items were searched. '
        '2 names could not be read.',
      ),
      findsOneWidget,
    );
  });
}
