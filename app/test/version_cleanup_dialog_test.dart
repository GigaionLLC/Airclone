/// The cleanup window says how much one go deletes, and Stop ends it between
/// files.
library;

import 'dart:async';

import 'package:airclone/src/state/backup_prune.dart';
import 'package:airclone/src/state/tasks_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/ui/backup_actions.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 1,200 versions, one deleted each time [step] is completed, and [plain]
/// files whose names carry no time.
class _Pruner implements BackupPruner {
  _Pruner({this.stamped = 1200, this.plain = 0});
  final int stamped;
  final int plain;
  bool? took;
  Completer<void> step = Completer();

  @override
  Future<PruneResult> prune({
    required String fs,
    required int retentionDays,
    bool dryRun = true,
    bool includeUnstamped = false,
    int maxPerPass = kMaxPrunePerPass,
    DateTime? now,
    bool Function()? stopped,
    void Function(int deleted)? onDeleted,
  }) async {
    RcloneFile file(String name, int minute) => RcloneFile(
      name: name,
      path: name,
      size: 1,
      isDir: false,
      modTime: DateTime(2025, 1, 1, 0, minute),
    );
    final all = [
      for (var i = 0; i < plain; i++) file('mine$i.replaced.txt', i),
      for (var i = 0; i < stamped; i++)
        file('f$i.replaced-20260101-000000000.txt', i),
    ];
    final (:candidates, :total) = pickVersions(
      all,
      includeUnstamped: includeUnstamped,
    );
    if (!dryRun) took = includeUnstamped;
    var deleted = 0;
    var halt = false;
    while (!dryRun && deleted < candidates.length) {
      if (stopped!()) {
        halt = true;
        break;
      }
      await step.future;
      step = Completer();
      onDeleted!(++deleted);
    }
    return (
      candidates: candidates,
      total: total,
      all: all,
      deleted: deleted,
      bytesFreed: deleted,
      stopped: halt,
      error: null,
    );
  }
}

Future<void> _open(WidgetTester tester, _Pruner pruner) async {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [backupPrunerProvider.overrideWithValue(pruner)],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => showVersionCleanup(
                context,
                ref,
                const TransferTask(
                  id: '1',
                  name: 'Back up',
                  srcFs: 'a:',
                  srcLabel: 'a:',
                  dstFs: 'b:',
                  dstLabel: 'b:',
                  options: TransferOptions(),
                ),
              ),
              child: const Text('clean'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('clean'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('one go of 1,200, stopped on the way', (tester) async {
    final pruner = _Pruner();
    await _open(tester, pruner);
    expect(find.textContaining('There are 1,200 old versions'), findsOneWidget);
    expect(find.textContaining('the 500 oldest'), findsOneWidget);
    expect(
      find.textContaining('Run it again for the other 700'),
      findsOneWidget,
    );
    await tester.tap(find.text('Delete 500'));
    await tester.pumpAndSettle();
    expect(find.text('0 of 500'), findsOneWidget);
    pruner.step.complete();
    await tester.pumpAndSettle();
    expect(find.text('1 of 500'), findsOneWidget);
    await tester.tap(find.text('Stop'));
    await tester.pump();
    pruner.step.complete();
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Stopped. Deleted 2 old versions'),
      findsOneWidget,
    );
    expect(
      find.textContaining('1,198 are left: run it again.'),
      findsOneWidget,
    );
  });

  testWidgets('files without a date are left unless ticked', (tester) async {
    final pruner = _Pruner(stamped: 2, plain: 3);
    await _open(tester, pruner);
    expect(find.textContaining('3 files without a date'), findsOneWidget);
    expect(find.textContaining('mine0.replaced.txt'), findsOneWidget);
    expect(find.textContaining('Delete 2 old versions'), findsOneWidget);
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isFalse,
    );
    await tester.ensureVisible(find.text('Delete these too'));
    await tester.tap(find.text('Delete these too'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Delete 5 old versions'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(pruner.took, isNull);
    // Off again the next time.
    await tester.tap(find.text('clean'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Delete 2 old versions'), findsOneWidget);
  });

  testWidgets('only files without a date: nothing to delete until ticked', (
    tester,
  ) async {
    await _open(tester, _Pruner(stamped: 0, plain: 1));
    expect(find.textContaining('1 file without a date'), findsOneWidget);
    expect(find.text('Delete them'), findsNothing);
    await tester.tap(find.text('Delete these too'));
    await tester.pumpAndSettle();
    expect(find.text('Delete them'), findsOneWidget);
  });
}
