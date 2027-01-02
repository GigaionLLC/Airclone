/// The start page's filter: Ctrl+F focuses the search field of the start page,
/// and typing narrows the places on it across its groups. The old Home filter
/// test, moved to the remaining styles' start pages (Linux Style's All
/// locations has no search field: see `linux_typing_test.dart`).
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/explorer/explorer_this_pc.dart';
import 'package:airclone/src/ui/mac/mac_start_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final (layout, page) in [
    (AppLayout.explorer, ExplorerThisPc),
    if (AppLayout.mac.isInBuild) (AppLayout.mac, MacStartPage),
  ]) {
    Future<Shell> pump(WidgetTester t) => pumpShell(
      t,
      open: null,
      size: const Size(1100, 800),
      prefs: {'layout_desktop': layout.name, 'show_experimental_layouts': true},
    );

    testWidgets('${layout.name}: Ctrl+F focus lands on the start-page filter', (
      t,
    ) async {
      final shell = await pump(t);
      final c = shell.container;
      final node = c.read(paneFilterFocusProvider(0));
      node.requestFocus();
      await t.pumpAndSettle();
      final field = find.byWidgetPredicate(
        (w) => w is EditableText && w.focusNode == node,
      );
      expect(field, findsOneWidget);
      expect(node.hasFocus, isTrue);
    }, variant: shellPlatform);

    testWidgets('${layout.name}: typing filters the places across sections', (
      t,
    ) async {
      final shell = await pump(t);
      final c = shell.container;
      final onPage = find.descendant(
        of: find.byType(page),
        matching: find.text('work'),
      );
      expect(onPage, findsOneWidget);
      expect(
        find.descendant(of: find.byType(page), matching: find.text('box')),
        findsOneWidget,
      );
      final node = c.read(paneFilterFocusProvider(0));
      node.requestFocus();
      await t.pumpAndSettle();
      final field = find.byWidgetPredicate(
        (w) => w is EditableText && w.focusNode == node,
      );
      await t.enterText(field, 'wor');
      await t.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(page), matching: find.text('work')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: find.byType(page), matching: find.text('box')),
        findsNothing,
      );

      await t.enterText(field, 'zzz-nope');
      await t.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(page), matching: find.text('work')),
        findsNothing,
      );
      expect(
        find.descendant(of: find.byType(page), matching: find.text('box')),
        findsNothing,
      );
    }, variant: shellPlatform);
  }
}
