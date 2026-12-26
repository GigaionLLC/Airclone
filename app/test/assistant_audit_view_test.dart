/// "What the assistant did": two lists, newest first, repeats, details, and
/// clearing only after a question.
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
  DateTime? time,
}) => ActivityEntry(
  time: time ?? DateTime(2026, 12, 26, 10, 30),
  client: client,
  action: action,
  place: path.isEmpty ? '' : 'gd',
  path: path,
  note: note,
  outcome: outcome,
  looking: looking,
  repeats: repeats,
  ms: ms,
  error: error,
);

void main() {
  testWidgets('shows both lists with newest first and repeat counts', (
    tester,
  ) async {
    final rig = AssistantPageRig();
    await rig.log.add(entry('copy', path: 'old.txt'));
    await rig.log.add(entry('rename', path: 'new.txt'));
    await rig.log.add(entry('delete', outcome: Outcome.refused, error: 'off'));
    for (var i = 0; i < 3; i++) {
      await rig.log.add(entry('list', looking: true, path: 'Work'));
    }
    await pumpAssistant(tester, rig, child: const AssistantAuditView());

    expect(find.text('What the assistant did'), findsOneWidget);
    expect(find.text('Changes, refusals and questions'), findsOneWidget);
    expect(find.text('Look and read entries'), findsOneWidget);
    expect(find.text('delete'), findsOneWidget);
    expect(find.text('rename'), findsOneWidget);
    expect(find.text('copy'), findsOneWidget);
    expect(find.text('3 times'), findsOneWidget);
    expect(find.textContaining('gd / old.txt'), findsOneWidget);
    expect(find.text('refused'), findsOneWidget);
    expect(find.text('off'), findsOneWidget);
    // Newest first: the rename was added after the copy.
    expect(
      tester.getTopLeft(find.text('rename')).dy,
      lessThan(tester.getTopLeft(find.text('copy')).dy),
    );
    // Looking never enters the first list.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('assistant.audit.changes')),
        matching: find.text('list'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('assistant.audit.looks')),
        matching: find.text('list'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a row opens its redacted detail', (tester) async {
    final rig = AssistantPageRig();
    await rig.log.add(
      entry(
        'copy',
        path: 'Work/a.txt',
        client: 'robot 2',
        note: 'find me',
        error: 'not_allowed_place',
        outcome: Outcome.refused,
      ),
    );
    await pumpAssistant(tester, rig, child: const AssistantAuditView());
    await tester.tap(find.text('copy'));
    await tester.pumpAndSettle();
    expect(find.text('Details'), findsOneWidget);
    expect(find.text('find me'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('not_allowed_place'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Work/a.txt'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Details'), findsNothing);
  });

  testWidgets('Clear list asks first, then empties both lists', (tester) async {
    final rig = AssistantPageRig();
    await rig.log.add(entry('copy', path: 'a.txt'));
    await rig.log.add(entry('list', looking: true, path: 'Work'));
    await pumpAssistant(tester, rig, child: const AssistantAuditView());

    await tester.tap(find.byKey(const ValueKey('assistant.clearList')));
    await tester.pumpAndSettle();
    expect(find.text('Clear the list?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await rig.log.changes(), hasLength(1));
    expect(find.text('copy'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('assistant.clearList')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(await rig.log.changes(), isEmpty);
    expect(await rig.log.looks(), isEmpty);
    expect(find.text('copy'), findsNothing);
    expect(find.text('list'), findsNothing);
  });

  testWidgets('a new entry from outside appears live', (tester) async {
    final rig = AssistantPageRig();
    await pumpAssistant(tester, rig, child: const AssistantAuditView());
    expect(find.text('rename'), findsNothing);
    await rig.log.add(entry('rename', path: 'live.txt'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('rename'), findsOneWidget);
  });
}
