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

/// 1,200 versions, one deleted each time [step] is completed.
class _Pruner implements BackupPruner {
  Completer<void> step = Completer();

  @override
  Future<PruneResult> prune({
    required String fs,
    required int retentionDays,
    bool dryRun = true,
    int maxPerPass = kMaxPrunePerPass,
    DateTime? now,
    bool Function()? stopped,
    void Function(int deleted)? onDeleted,
  }) async {
    final candidates = [
      for (var i = 0; i < 500; i++)
        RcloneFile(
          name: 'f$i.replaced.txt',
          path: 'f$i.replaced.txt',
          size: 1,
          isDir: false,
        ),
    ];
    var deleted = 0;
    var halt = false;
    while (!dryRun && deleted < 500) {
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
      total: 1200,
      deleted: deleted,
      bytesFreed: deleted,
      stopped: halt,
      error: null,
    );
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('one go of 1,200, stopped on the way', (tester) async {
    final pruner = _Pruner();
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
}
