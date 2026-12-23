import 'package:airclone/src/ui/file_op_dialogs.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renaming onto an existing name is blocked inline', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () =>
                    showRenameDialog(ctx, 'a.txt', taken: const {'b.txt'}),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Try to rename onto b.txt → blocked, dialog stays, error shown.
    await tester.enterText(find.byType(TextField), 'b.txt');
    await tester.tap(find.widgetWithText(FilledButton, 'Rename'));
    await tester.pumpAndSettle();
    expect(
      find.text('A file or folder named "b.txt" already exists here.'),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsOneWidget); // still open

    // Fix to a free name → the error clears and it submits.
    await tester.enterText(find.byType(TextField), 'c.txt');
    await tester.pump();
    expect(
      find.text('A file or folder named "b.txt" already exists here.'),
      findsNothing,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Rename'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing); // closed
  });

  testWidgets('keeping the same name is allowed (not a self-collision)', (
    tester,
  ) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async => result = await showRenameDialog(
                  ctx,
                  'a.txt',
                  taken: const {'b.txt'},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // Leave the prefilled 'a.txt' unchanged and submit.
    await tester.tap(find.widgetWithText(FilledButton, 'Rename'));
    await tester.pumpAndSettle();
    expect(result, 'a.txt');
  });

  Future<void> open(WidgetTester t, Future<void> Function(BuildContext) show) {
    return t
        .pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => show(ctx),
                child: const Text('open'),
              ),
            ),
          ),
        )
        .then((_) => t.tap(find.text('open')))
        .then((_) => t.pumpAndSettle());
  }

  for (final (name, folder, selected) in [
    ('notes.v2.txt', false, 'notes.v2'),
    ('.profile', false, '.profile'),
    ('Year 20.26', true, 'Year 20.26'),
  ]) {
    testWidgets('renaming $name starts with $selected selected', (t) async {
      await open(t, (c) => showRenameDialog(c, name, isFolder: folder));
      final text = t.widget<TextField>(find.byType(TextField)).controller!;
      expect(text.selection.textInside(text.text), selected);
    });
  }

  testWidgets('on a phone on its side it fits above the keyboard', (t) async {
    t.view
      ..physicalSize = const Size(800, 360)
      ..devicePixelRatio = 1
      ..viewInsets = const FakeViewPadding(bottom: 210);
    addTearDown(t.view.reset);
    await open(t, (c) => showRenameDialog(c, 'a.txt'));
    expect(t.takeException(), isNull);
    final field = t.getRect(find.byType(TextField));
    expect(field.height, greaterThanOrEqualTo(40));
    expect(field.bottom, lessThanOrEqualTo(150));
    for (final word in ['Cancel', 'Rename']) {
      final button = t.getRect(
        find.ancestor(
          of: find.text(word),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        ),
      );
      expect(button.height, greaterThanOrEqualTo(48));
      expect(button.bottom, lessThanOrEqualTo(150));
      expect(button.overlaps(field), isFalse);
    }
  });

  testWidgets('new folder with an existing name is blocked', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () =>
                    showNewFolderDialog(ctx, taken: const {'Work'}),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Work');
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();
    expect(
      find.text('A file or folder named "Work" already exists here.'),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsOneWidget);
  });
}
