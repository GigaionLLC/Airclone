/// Windows Style sorts by date and size with the newest and the largest first,
/// as Windows does, by a click on the title and from the menu alike.
library;

import 'dart:convert';

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/state/pane_search.dart';
import 'package:airclone/src/ui/column_header.dart' show SortKey;
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_tile.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_look_client.dart' show LookClient;
import 'support/shell_harness.dart';

Map<String, dynamic> _entry(String name, int size, int day) => {
  ...LookClient.entry(name, size: size),
  'ModTime': '2026-03-0${day}T12:00:00Z',
};

void main() {
  Future<Shell> start(WidgetTester t, [ExplorerPref? saved]) async {
    final shell = await pumpShell(
      t,
      prefs: {
        'show_experimental_layouts': true,
        'layout_desktop': 'explorer',
        'explorer_view_v1': jsonEncode({
          kDrive.name:
              (saved ??
                      const ExplorerPref(
                        view: ExplorerView.details,
                        sortKey: SortKey.name,
                        ascending: true,
                      ))
                  .toJson(),
        }),
      },
      size: const Size(1400, 900),
      client: LookClient({
        '': [
          _entry('a.txt', 2000, 1),
          _entry('b.txt', 9000, 2),
          _entry('c.txt', 5000, 3),
        ],
      }),
    );
    await t.pumpAndSettle();
    return shell;
  }

  List<String> shown(WidgetTester t) => [
    for (final w in t.widgetList<ExplorerFileItem>(
      find.byType(ExplorerFileItem),
    ))
      w.file.name.substring(0, 1),
  ];

  Future<void> click(WidgetTester t, String title) async {
    await t.tap(find.text(title));
    await t.pumpAndSettle();
  }

  testWidgets('a click on a title', (t) async {
    final shell = await start(t);
    expect(shown(t), ['a', 'b', 'c']);
    await click(t, 'Date modified');
    expect(shown(t), ['c', 'b', 'a']);
    await click(t, 'Date modified');
    expect(shown(t), ['a', 'b', 'c'], reason: 'turned round');
    await click(t, 'Size');
    expect(shown(t), ['b', 'c', 'a']);
    await click(t, 'Size');
    expect(shown(t), ['a', 'c', 'b']);
    await click(t, 'Size');
    expect(shown(t), ['b', 'c', 'a']);
    // Names and types start at A.
    await click(t, 'Type');
    final views = shell.container.read(explorerViewProvider.notifier);
    expect(views.byTypeIn(shell.state(0)), isTrue);
    await click(t, 'Date modified');
    expect(shown(t), ['c', 'b', 'a'], reason: 'from Type too');
    await click(t, 'Name');
    expect(shown(t), ['a', 'b', 'c']);
  }, variant: shellPlatform);

  testWidgets('the menu', (t) async {
    final shell = await start(t);
    void run(AppCommand c) {
      final home = t.element(find.byType(HomeScreen));
      c.call(CommandScope(home, home as WidgetRef, pane: 0));
    }

    (SortKey, bool) order() =>
        (shell.state(0).sortKey, shell.state(0).ascending);

    run(AppCommands.sortModified);
    expect(order(), (SortKey.modified, false));
    run(AppCommands.sortModified);
    expect(order(), (SortKey.modified, false), reason: 'it is on already');
    run(AppCommands.sortAscending);
    expect(order(), (SortKey.modified, true));
    run(AppCommands.sortSize);
    expect(order(), (SortKey.size, false));
    run(AppCommands.sortName);
    expect(order(), (SortKey.name, true));
    await t.pumpAndSettle();
  }, variant: shellPlatform);

  testWidgets('an order that was saved stays', (t) async {
    final shell = await start(
      t,
      const ExplorerPref(
        view: ExplorerView.details,
        sortKey: SortKey.modified,
        ascending: true,
      ),
    );
    expect(shown(t), ['a', 'b', 'c']);
    await shell.pane(0).refresh();
    await t.pumpAndSettle();
    expect(shown(t), ['a', 'b', 'c']);
    await click(t, 'Date modified');
    expect(shown(t), ['c', 'b', 'a']);
  }, variant: shellPlatform);

  testWidgets('the results of a search, by size', (t) async {
    final shell = await start(t);
    shell.pane(0).setFilter('txt');
    shell.pane(0).setSearchScope(SearchScope.subfolders);
    await t.pumpAndSettle();
    await click(t, 'Size');
    expect(shell.state(0).search.order, (by: HitColumn.size, up: false));
    await click(t, 'Size');
    expect(shell.state(0).search.order, (by: HitColumn.size, up: true));
    await click(t, 'Name');
    expect(shell.state(0).search.order, (by: HitColumn.name, up: true));
    final home = t.element(find.byType(HomeScreen));
    AppCommands.sortSize.call(CommandScope(home, home as WidgetRef, pane: 0));
    await t.pumpAndSettle();
    expect(shell.state(0).search.order, (by: HitColumn.size, up: false));
  }, variant: shellPlatform);
}
