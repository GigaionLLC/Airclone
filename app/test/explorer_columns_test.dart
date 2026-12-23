/// The column titles of the Explorer layout: their menu, and what is remembered.
library;

import 'dart:convert';

import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_details.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

const _on = <String, Object>{
  'layout_desktop': 'explorer',
  'show_experimental_layouts': true,
};
const _key = 'explorer_columns_v1';
final _windows = TargetPlatformVariant.only(TargetPlatform.windows);
final _header = find.byType(ExplorerDetailsHeader);
Finder _title(String text) =>
    find.descendant(of: _header, matching: find.text(text));

Future<Shell> _pump(WidgetTester t, [Map<String, Object> more = const {}]) =>
    pumpShell(t, prefs: {..._on, ...more});

Future<void> _choose(WidgetTester t, Offset at, String row) async {
  await t.tapAt(at, buttons: kSecondaryButton);
  await t.pumpAndSettle();
  await t.tap(find.text(row).last);
  await t.pumpAndSettle();
}

Map<String, double> _widths(WidgetTester t) {
  final header = t.widget<ExplorerDetailsHeader>(_header);
  return {
    for (final e
        in header.columns.fit(ExplorerColumns.roomIn(header.width)).entries)
      e.key.name: e.value,
  };
}

Future<Map<String, dynamic>> _saved() async =>
    jsonDecode((await SharedPreferences.getInstance()).getString(_key)!)
        as Map<String, dynamic>;

void main() {
  testWidgets('right-click hides and shows columns', (t) async {
    final shell = await _pump(t);
    final at = t.getCenter(_title('Type'));
    await _choose(t, at, 'Type');
    expect(_title('Type'), findsNothing);
    expect(find.text('TXT file'), findsNothing, reason: 'nor in the rows');
    expect((await _saved())['hidden'], ['type']);

    // Name stays.
    await t.tapAt(t.getCenter(_title('Name')), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    await t.tap(find.text('Name').last);
    await t.pumpAndSettle();
    expect(_title('Name'), findsOneWidget);
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();

    // One that sorts can go too, and the order stays.
    shell.container.read(explorerViewProvider.notifier).sortBy(0, null);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    await _choose(t, t.getCenter(_title('Size')), 'Type');
    expect(_title('Type'), findsOneWidget);
    expect((await _saved())['hidden'], isEmpty);
  }, variant: _windows);

  testWidgets('right-click fits one column, or all', (t) async {
    await _pump(t);
    final before = _widths(t);
    await _choose(t, t.getCenter(_title('Type')), 'Size column to fit');
    final one = _widths(t);
    expect(one['type'], isNot(before['type']));
    expect(one['name'], before['name']);
    await _choose(t, t.getCenter(_title('Type')), 'Size all columns to fit');
    final all = _widths(t);
    expect(all['name'], lessThan(before['name']!));
    expect((await _saved())['widths'], all);
    // Beside the titles there is no column to fit, but the rest of the menu.
    await t.tapAt(
      t.getTopRight(_header) + const Offset(-4, 10),
      buttons: kSecondaryButton,
    );
    await t.pumpAndSettle();
    expect(find.text('Size column to fit'), findsNothing);
    expect(find.text('Size all columns to fit'), findsOneWidget);
  }, variant: _windows);

  testWidgets('widths and hidden columns survive a restart', (t) async {
    await _pump(t);
    final edge = find.byKey(const ValueKey('explorer column edge modified'));
    await t.drag(edge, const Offset(60, 0), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    await _choose(t, t.getCenter(_title('Size')), 'Size');
    final widths = _widths(t);
    expect(widths.keys, ['name', 'modified', 'type']);
    final p = (await SharedPreferences.getInstance()).getString(_key)!;
    await t.pumpWidget(const SizedBox());

    await _pump(t, {_key: p});
    expect(_widths(t), widths);
    expect(_title('Size'), findsNothing);
  }, variant: _windows);

  testWidgets('a damaged choice is no choice', (t) async {
    for (final bad in [
      '{',
      '[]',
      '{"widths":{"name":"x"},"hidden":["name"]}',
    ]) {
      await _pump(t, {_key: bad});
      expect(_widths(t).keys, ['name', 'modified', 'type', 'size']);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    }
  }, variant: _windows);

  test('Type takes free room, until someone sizes a column', () {
    final columns = ExplorerColumns();
    double type(double room) => columns.fit(room)[ExplorerColumn.type]!;
    expect(type(700), 130);
    expect(type(850), greaterThan(150));
    expect(type(3000), 200, reason: 'Size must not go far away');
    expect(columns.fit(3000)[ExplorerColumn.name], 420);
    columns.resize(ExplorerColumn.size, 90, 700);
    expect(type(3000), 130);
  });
}
