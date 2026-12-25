/// The small print of "Back up a folder" says what the box above it is set to.
library;

import 'package:airclone/src/state/scheduling_policy.dart';
import 'package:airclone/src/ui/backup_wizard.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('with and without running while Airclone is closed', (t) async {
    SharedPreferences.setMockInitialValues({});
    t.view
      ..physicalSize = const Size(1000, 1200)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    late BuildContext context;
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (c) {
                context = c;
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    showBackupWizard(context);
    await t.pumpAndSettle();

    final closed = find.textContaining('even with Airclone closed');
    final open = find.textContaining(
      'The schedule runs while Airclone is open.',
    );
    final box = find.text('Also run while Airclone is closed');
    if (!canRunWhileClosed) {
      expect(box, findsNothing);
      expect(open, findsOneWidget);
      return;
    }
    expect(closed, findsOneWidget);
    await t.ensureVisible(box);
    await t.tap(box);
    await t.pumpAndSettle();
    expect(closed, findsNothing);
    expect(open, findsOneWidget);
  });
}
