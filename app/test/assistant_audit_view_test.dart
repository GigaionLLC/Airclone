/// "What the assistant did": newest five here, all of both lists in a lazy
/// dialog, plain words, short times and the allowed-in-a-question line.
library;

import 'package:airclone/src/assistant/activity_log.dart';
import 'package:airclone/src/ui/assistant_audit_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_page_rig.dart';

ActivityEntry entry(
  String action, {
  String path = '',
  String client = 'robot 1',
  Outcome outcome = Outcome.done,
  bool looking = false,
  int repeats = 1,
  int ms = 12,
  String note = '',
  String? error,
  bool dryRun = false,
  DateTime? time,
}) => ActivityEntry(
  time: time ?? DateTime.now(),
  client: client,
  action: action,
  place: path.isEmpty ? '' : 'gd',
  path: path,
  note: note,
  outcome: outcome,
  looking: looking,
  dryRun: dryRun,
  repeats: repeats,
  ms: ms,
  error: error,
);

void main() {
  test('auditTimeShort uses Today, Yesterday and a date', () {
    final now = DateTime(2026, 12, 26, 12);
    expect(
      auditTimeShort(DateTime(2026, 12, 26, 10, 31), now: now),
      'Today 10:31',
    );
    expect(
      auditTimeShort(DateTime(2026, 12, 25, 9, 5), now: now),
      'Yesterday 09:05',
    );
    expect(
      auditTimeShort(DateTime(2026, 12, 20, 8, 7), now: now),
      '20.12.2026 08:07',
    );
  });

  test('words instead of codes', () {
    expect(
      auditActionWords(entry('copy', path: 'Work/report.txt')),
      'Copied gd / Work/report.txt',
    );
    expect(
      auditStatusWords(
        entry('delete', outcome: Outcome.refused, error: 'approval_declined'),
      ),
      'You said no',
    );
    expect(
      auditStatusWords(
        entry('delete', outcome: Outcome.refused, error: 'approval_timeout'),
      ),
      'Nobody answered',
    );
    expect(
      auditStatusWords(
        entry('delete', outcome: Outcome.refused, error: 'asked_enough'),
      ),
      'Not asked again',
    );
    expect(
      auditStatusWords(
        entry(
          'delete',
          outcome: Outcome.refused,
          error: 'not_allowed_permission',
        ),
      ),
      'Not allowed',
    );
    expect(auditStatusWords(entry('copy', outcome: Outcome.failed)), 'Failed');
    expect(auditActionWords(entry('tasks')), 'Ran a task');
    for (final none in [
      entry('list', looking: true),
      entry('mcp.allow'),
      entry('delete', outcome: Outcome.refused, error: 'approval_declined'),
    ]) {
      expect(auditQuestionWords(none), null);
    }
  });

  testWidgets('a dry run call is marked dry run', (tester) async {
    final rig = AssistantPageRig();
    await rig.log.add(
      entry('copy', path: 'Work/a.txt', looking: true, dryRun: true),
    );
    await pumpAssistant(tester, rig, child: const AssistantAuditView());
    expect(find.text('Copied gd / Work/a.txt'), findsOneWidget);
    expect(find.text('dry run'), findsOneWidget);
    await tester.tap(find.text('Copied gd / Work/a.txt'));
    await tester.pumpAndSettle();
    expect(find.text('Dry run'), findsOneWidget);
    expect(find.text('yes'), findsOneWidget);
  });

  testWidgets('preview shows the newest five of both lists together', (
    tester,
  ) async {
    final rig = AssistantPageRig();
    final base = DateTime.now();
    await rig.log.add(entry('copy', path: 'one.txt', time: base));
    await rig.log.add(
      entry(
        'delete',
        path: 'two.txt',
        outcome: Outcome.refused,
        error: 'approval_declined',
        time: base.subtract(const Duration(minutes: 1)),
      ),
    );
    await rig.log.add(
      entry(
        'delete',
        path: 'three.txt',
        outcome: Outcome.refused,
        error: 'approval_timeout',
        time: base.subtract(const Duration(minutes: 2)),
      ),
    );
    await rig.log.add(
      entry(
        'copy',
        path: 'four.txt',
        outcome: Outcome.failed,
        time: base.subtract(const Duration(minutes: 3)),
      ),
    );
    await rig.log.add(
      entry(
        'list',
        path: 'Work',
        looking: true,
        repeats: 3,
        time: base.subtract(const Duration(minutes: 4)),
      ),
    );
    await rig.log.add(
      entry(
        'rename',
        path: 'old.txt',
        time: base.subtract(const Duration(minutes: 5)),
      ),
    );
    await pumpAssistant(tester, rig, child: const AssistantAuditView());

    expect(find.text('What the assistant did'), findsOneWidget);
    expect(find.text('Copied gd / one.txt'), findsOneWidget);
    expect(find.text('You said no'), findsOneWidget);
    expect(find.text('Nobody answered'), findsOneWidget);
    expect(find.text('Failed'), findsOneWidget);
    expect(find.text('Looked in gd / Work'), findsOneWidget);
    expect(find.text('3 times'), findsOneWidget);
    expect(find.textContaining('Today '), findsWidgets);
    // The sixth, older entry is only in the full list.
    expect(find.text('Renamed gd / old.txt'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('assistant.showAll')));
    await tester.pumpAndSettle();
    expect(find.text('Changes and refusals'), findsOneWidget);
    expect(find.text('Looked at and read'), findsOneWidget);
    expect(find.text('Renamed gd / old.txt'), findsOneWidget);
    // Built lazily.
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is ListView && w.childrenDelegate is SliverChildBuilderDelegate,
      ),
      findsNWidgets(2),
    );
  });

  testWidgets('a row opens its detail, and says when the user allowed it', (
    tester,
  ) async {
    final rig = AssistantPageRig();
    ActivityEntry moved({required bool allowed}) => ActivityEntry(
      time: DateTime.now().subtract(Duration(minutes: allowed ? 0 : 1)),
      client: 'robot 2',
      action: allowed ? 'delete' : 'move',
      place: 'gd',
      path: allowed ? 'Work/a.txt' : 'Work/b.txt',
      toPlace: allowed ? '' : 'nas',
      toPath: allowed ? '' : 'Old/b.txt',
      others: allowed ? [for (var i = 1; i < 23; i++) 'Work/$i.txt'] : [],
      note: allowed ? 'find me' : '',
      allowed: allowed,
      outcome: Outcome.done,
    );
    await rig.log.add(moved(allowed: true));
    await rig.log.add(moved(allowed: false));
    await pumpAssistant(tester, rig, child: const AssistantAuditView());
    await tester.tap(find.text('Deleted gd / Work/a.txt'));
    await tester.pumpAndSettle();
    expect(find.text('Details'), findsOneWidget);
    expect(find.text('find me'), findsOneWidget);
    expect(find.text('You allowed this'), findsOneWidget);
    expect(find.textContaining('Work/20.txt\nand 2 more'), findsOneWidget);
    expect(find.text('To'), findsNothing);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Moved gd / Work/b.txt'));
    await tester.pumpAndSettle();
    expect(find.text('Details'), findsOneWidget);
    expect(find.text('You allowed this'), findsNothing);
    expect(find.text('Nobody was asked'), findsOneWidget);
    expect(find.text('nas'), findsOneWidget);
    expect(find.text('Old/b.txt'), findsOneWidget);
    expect(find.text('Also'), findsNothing);
  });

  testWidgets('Show all: Clear list asks first, then empties both lists', (
    tester,
  ) async {
    final rig = AssistantPageRig();
    await rig.log.add(entry('copy', path: 'a.txt'));
    await rig.log.add(entry('list', looking: true, path: 'Work'));
    await pumpAssistant(tester, rig, child: const AssistantAuditView());

    await tester.tap(find.byKey(const ValueKey('assistant.showAll')));
    await tester.pumpAndSettle();
    final inDialog = find.byType(Dialog);
    expect(
      find.descendant(of: inDialog, matching: find.text('Copied gd / a.txt')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: inDialog, matching: find.text('Looked in gd / Work')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('assistant.clearList')));
    await tester.pumpAndSettle();
    expect(find.text('Clear the list?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await rig.log.changes(), hasLength(1));
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Copied gd / a.txt'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('assistant.clearList')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(await rig.log.changes(), isEmpty);
    expect(await rig.log.looks(), isEmpty);
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Copied gd / a.txt'),
      ),
      findsNothing,
    );
  });

  testWidgets('a new entry from outside appears live', (tester) async {
    final rig = AssistantPageRig();
    await pumpAssistant(tester, rig, child: const AssistantAuditView());
    expect(find.text('Nothing yet.'), findsOneWidget);
    await rig.log.add(entry('rename', path: 'live.txt'));
    await tester.pumpAndSettle();
    expect(find.text('Renamed gd / live.txt'), findsOneWidget);
  });
}
