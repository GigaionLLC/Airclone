import 'dart:async';

import 'package:airclone/src/state/name_conflict.dart';
import 'package:airclone/src/ui/copy_conflict_dialog.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ConflictChoice?> _openAndTap(
  WidgetTester tester,
  String label, {
  Set<String> folders = const {},
  String? says,
}) async {
  ConflictChoice? result;
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                result = await showCopyConflictDialog(
                  ctx,
                  collisions: ['a.txt', 'b.txt'],
                  total: 3,
                  folders: folders,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  // The collision summary is shown.
  expect(find.text('2 of 3 already exist in the destination'), findsOneWidget);
  expect(
    find.textContaining('everything else stays'),
    says == null ? findsNothing : findsOneWidget,
  );
  if (says != null) expect(find.textContaining(says), findsOneWidget);
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
  return result;
}

void main() {
  testWidgets('each button returns its choice', (tester) async {
    expect(await _openAndTap(tester, 'Skip these'), ConflictChoice.skip);
    expect(await _openAndTap(tester, 'Replace'), ConflictChoice.overwrite);
    expect(await _openAndTap(tester, 'Keep both'), ConflictChoice.keepBoth);
    expect(await _openAndTap(tester, 'Cancel'), ConflictChoice.cancel);
  });

  testWidgets('a folder is merged, and the words say what that does', (
    tester,
  ) async {
    expect(
      await _openAndTap(
        tester,
        'Merge',
        folders: {'a.txt', 'b.txt', 'other'},
        says: 'files with the same name are replaced',
      ),
      ConflictChoice.overwrite,
    );
    expect(
      await _openAndTap(
        tester,
        'Replace and merge',
        folders: {'b.txt'},
        says: 'Folders are merged',
      ),
      ConflictChoice.overwrite,
    );
  });

  Future<void> open(
    WidgetTester tester,
    List<String> collisions,
    int total,
    void Function(ConflictChoice) answer,
  ) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const Scaffold()),
    );
    unawaited(
      showCopyConflictDialog(
        tester.element(find.byType(Scaffold)),
        collisions: collisions,
        total: total,
      ).then(answer),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('it reads well for one item, and for one of several', (
    tester,
  ) async {
    await open(tester, ['a.txt'], 1, (_) {});
    expect(find.text('It already exists in the destination'), findsOneWidget);
    expect(find.textContaining('This has the same name as'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await open(tester, ['a.txt'], 3, (_) {});
    expect(
      find.text('1 of 3 already exists in the destination'),
      findsOneWidget,
    );
  });

  testWidgets('Enter keeps both', (tester) async {
    ConflictChoice? result;
    await open(tester, ['a.txt'], 1, (c) => result = c);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(result, ConflictChoice.keepBoth);
  });

  testWidgets('thousands of names are not all built', (tester) async {
    await open(tester, [for (var i = 0; i < 5000; i++) 'f$i'], 5000, (_) {});
    expect(find.text('f0'), findsOneWidget);
    expect(find.byType(Text).evaluate().length, lessThan(100));
  });
}
