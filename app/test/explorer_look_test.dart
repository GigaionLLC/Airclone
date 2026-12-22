/// Dialogs and messages of the whole window look alike in the Explorer layout,
/// and are untouched in the others.
library;

import 'package:airclone/src/state/quit_guard.dart';
import 'package:airclone/src/ui/copy_conflict_dialog.dart';
import 'package:airclone/src/ui/explorer/explorer_status_bar.dart';
import 'package:airclone/src/ui/file_op_dialogs.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/quit_dialog.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/shell_harness.dart';

const _explorer = {
  'layout_desktop': 'explorer',
  'show_experimental_layouts': true,
};

void main() {
  /// Corners, title size and buttons of a dialog.
  Future<(ShapeBorder?, double?, Set<OutlinedBorder?>)> look(
    WidgetTester t,
    void Function(BuildContext context) ask,
  ) async {
    final home = t.element(find.byType(HomeScreen));
    ask(home);
    await t.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    final shape = t
        .widget<Material>(
          find.descendant(of: dialog, matching: find.byType(Material)).first,
        )
        .shape;
    final title = t.widget<AlertDialog>(dialog).title! as Text;
    final drawn = t.renderObject<RenderBox>(
      find.descendant(of: dialog, matching: find.text(title.data!)),
    );
    final size = (drawn as dynamic).text.style.fontSize as double?;
    final buttons = {
      for (final m in t.widgetList<Material>(
        find.descendant(
          of: find.descendant(
            of: dialog,
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          ),
          matching: find.byType(Material),
        ),
      ))
        m.shape as OutlinedBorder?,
    };
    Navigator.of(home, rootNavigator: true).pop();
    await t.pumpAndSettle();
    return (shape, size, buttons);
  }

  final asks = <String, void Function(BuildContext)>{
    'conflict': (c) =>
        showCopyConflictDialog(c, collisions: const ['a.txt'], total: 1),
    'quit': (c) => confirmQuitWithTransfers(
      c,
      const QuitCost(running: 1, waiting: 0, mounts: []),
    ),
    'delete': (c) => showDeleteConfirm(
      c,
      [RcloneFile(name: 'a.txt', path: 'a.txt', isDir: false)],
      place: 'box:',
      sharedNames: const [],
    ),
    'new folder': (c) => showNewFolderDialog(c),
  };

  testWidgets('every question has the same corners, titles and buttons', (
    t,
  ) async {
    await pumpApp(t, prefs: _explorer);
    await t.pumpAndSettle();
    expect(find.byType(ExplorerStatusBar), findsOneWidget);
    for (final MapEntry(key: name, value: ask) in asks.entries) {
      final (shape, size, buttons) = await look(t, ask);
      expect(
        shape,
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
        reason: name,
      );
      expect(size, 16, reason: name);
      expect(buttons, {
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm)),
      }, reason: name);
    }
  }, variant: shellPlatform);

  testWidgets('the Airclone layout keeps its own', (t) async {
    await pumpApp(t, prefs: const {'layout_desktop': 'airclone'});
    await t.pumpAndSettle();
    final theme = Theme.of(t.element(find.byType(HomeScreen)));
    expect(theme.dialogTheme, const DialogThemeData());
    expect(theme.snackBarTheme, const SnackBarThemeData());
    expect(theme.filledButtonTheme.style, isNull);
  }, variant: shellPlatform);

  testWidgets('a message leaves the status bar in sight', (t) async {
    await pumpApp(t, prefs: _explorer);
    await t.pumpAndSettle();
    final bar = t.getRect(find.byType(ExplorerStatusBar));
    ScaffoldMessenger.of(
      t.element(find.byType(ExplorerStatusBar)),
    ).showSnackBar(const SnackBar(content: Text('something happened')));
    await t.pumpAndSettle();
    final message = find
        .ancestor(
          of: find.text('something happened'),
          matching: find.byType(Material),
        )
        .first;
    expect(t.getRect(message).bottom, lessThanOrEqualTo(bar.top));
  }, variant: shellPlatform);
}
