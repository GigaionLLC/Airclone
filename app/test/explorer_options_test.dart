/// What the options and the new parts of the Explorer layout do to its real
/// window, before any menu offers them.
library;

import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/state/layout_options.dart';
import 'package:airclone/src/state/skin.dart';
import 'package:airclone/src/ui/commands/side_panes.dart';
import 'package:airclone/src/ui/explorer/explorer_details_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_details.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_tile.dart';
import 'package:airclone/src/ui/explorer/explorer_form.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane_row.dart';
import 'package:airclone/src/ui/explorer/explorer_preview_pane.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

const _on = <String, Object>{
  'layout_desktop': 'explorer',
  'layout_tablet': 'explorer',
  'show_experimental_layouts': true,
};

final _windows = TargetPlatformVariant.only(TargetPlatform.windows);
final _items = find.byType(ExplorerFileItem);

Future<void> _show(WidgetTester t, Shell shell, ExplorerView view) async {
  shell.container.read(explorerViewProvider.notifier).choose(0, view);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('compact view', (t) async {
    final shell = await pumpShell(t, prefs: _on);
    await _show(t, shell, ExplorerView.details);
    double pitch() =>
        t.getTopLeft(_items.at(1)).dy - t.getTopLeft(_items.at(0)).dy;
    double titles() => t.getSize(find.byType(ExplorerDetailsHeader)).height;
    double place() => t.getSize(find.byType(ExplorerNavPaneRow).first).height;
    expect((pitch(), titles(), place()), (32, 32, 32));

    final options = shell.container.read(layoutOptionsProvider.notifier);
    options.change((o) => o.copyWith(compact: true));
    await t.pumpAndSettle();
    expect((pitch(), titles(), place()), (21, 26, 24));
    for (final v in ExplorerView.values.where((v) => v.isFlat)) {
      await _show(t, shell, v);
      expect(t.takeException(), isNull, reason: v.name);
    }
    await _show(t, shell, ExplorerView.tiles);
    expect(t.getSize(_items.first).height, 56);

    options.change((o) => o.copyWith(compact: false));
    await t.pumpAndSettle();
    expect(t.getSize(_items.first).height, 71);
  }, variant: _windows);

  test('compact view is for a mouse', () {
    for (final (device, touch, compact) in [
      (DeviceForm.desktop, false, true),
      (DeviceForm.tablet, true, false),
      (DeviceForm.phone, true, false),
      (DeviceForm.tv, false, false),
    ]) {
      final fit = ExplorerFit.of(
        device: device,
        window: const Size(1280, 800),
        touch: touch,
      );
      final scope = ExplorerFormScope(
        fit: fit,
        compact: true,
        child: const SizedBox(),
      );
      expect(
        scope.sizing,
        compact ? ExplorerSizing.compactMouse : fit.sizing,
        reason: device.name,
      );
    }
  });

  testWidgets('the preview and the details share one place', (t) async {
    final shell = await pumpShell(t, prefs: _on);
    final panes = shell.container.read(sidePanesProvider.notifier);
    final preview = find.byType(ExplorerPreviewPane);
    final details = find.byType(ExplorerDetailsPane);
    expect(preview, findsNothing);
    panes.show(SidePane.preview, true);
    await t.pumpAndSettle();
    expect(preview, findsOneWidget);
    panes.show(SidePane.details, true);
    await t.pumpAndSettle();
    expect((preview.evaluate().length, details.evaluate().length), (0, 1));
    panes.show(SidePane.preview, true);
    await t.pumpAndSettle();
    expect((preview.evaluate().length, details.evaluate().length), (1, 0));
    panes.toggle(SidePane.preview);
    await t.pumpAndSettle();
    expect((preview.evaluate().length, details.evaluate().length), (0, 0));
  }, variant: _windows);

  testWidgets('groups are remembered, whatever else changes', (t) async {
    final shell = await pumpShell(t, prefs: _on);
    final views = shell.container.read(explorerViewProvider.notifier);
    ExplorerGroupBy now() => views.groupByIn(shell.state(0));
    expect(now(), ExplorerGroupBy.none);
    views.groupBy(0, ExplorerGroupBy.type);
    await _show(t, shell, ExplorerView.tiles);
    views.sortBy(0, null);
    await t.pumpAndSettle();
    expect(now(), ExplorerGroupBy.type);
    final p = await SharedPreferences.getInstance();
    expect(p.getString('explorer_view_v1'), contains('"groupBy":"type"'));
  }, variant: _windows);

  testWidgets('the box over the check boxes', (t) async {
    final columns = ExplorerColumns();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    var clicks = 0;
    Future<double> pump({VoidCallback? onCheckAll, bool? all = false}) async {
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(Skin.windows, Brightness.light),
          home: Material(
            child: ExplorerDetailsHeader(
              files: const [],
              columns: columns,
              width: 800,
              scroll: scroll,
              sorted: ExplorerColumn.name,
              ascending: true,
              onSort: (_) => fail('sorted'),
              onResized: () {},
              allChecked: all,
              onCheckAll: onCheckAll,
            ),
          ),
        ),
      );
      return t.getTopLeft(find.text('Name')).dx;
    }

    final box = find.byKey(const ValueKey('explorer check all'));
    final without = await pump();
    expect(box, findsNothing);
    expect(await pump(onCheckAll: () => clicks++), without + 24);
    await t.tap(box);
    expect(clicks, 1);
    for (final (all, icon) in [
      (true, FluentIcons.checkbox_checked_16_filled),
      (null, FluentIcons.checkbox_indeterminate_16_regular),
    ]) {
      await pump(onCheckAll: () => clicks++, all: all);
      expect(find.byIcon(icon), findsOneWidget);
    }
  }, variant: _windows);
}
