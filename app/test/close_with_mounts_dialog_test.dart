import 'package:airclone/src/state/quit_guard.dart';
import 'package:airclone/src/ui/close_to_tray_dialog.dart';
import 'package:airclone/src/ui/close_with_mounts_dialog.dart';
import 'package:airclone/src/ui/quit_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Captures what the dialog resolved to. Stays null until it closes.
class _Answer {
  bool? value;
}

/// Pumps a host, opens the dialog, and settles — leaving it on screen.
Future<_Answer> _open(WidgetTester tester, List<String> mounts) async {
  final answer = _Answer();
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                answer.value = await confirmCloseWithMounts(context, mounts);
              },
              child: const Text('go'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('go'));
  await tester.pumpAndSettle();
  return answer;
}

void main() {
  group('Escape cancels a question about closing:', () {
    final asked = <String, (Future<Object?> Function(BuildContext), Object)>{
      'transfers': (
        (c) => confirmQuitWithTransfers(
          c,
          const QuitCost(running: 1, waiting: 0, mounts: []),
        ),
        false,
      ),
      'mounts': ((c) => confirmCloseWithMounts(c, ['X:']), false),
      'tray': (
        (c) => askCloseToTray(c, activity: 'Busy.'),
        CloseToTrayAnswer.cancel,
      ),
    };
    for (final MapEntry(key: what, value: (ask, no)) in asked.entries) {
      for (final key in [LogicalKeyboardKey.escape, LogicalKeyboardKey.enter]) {
        testWidgets('$what, ${key.keyLabel}', (tester) async {
          Object? answer;
          await tester.pumpWidget(
            MaterialApp(
              home: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () async => answer = await ask(context),
                  child: const Text('go'),
                ),
              ),
            ),
          );
          await tester.tap(find.text('go'));
          await tester.pumpAndSettle();
          await tester.sendKeyEvent(key);
          await tester.pumpAndSettle();
          expect(find.byType(AlertDialog), findsNothing);
          expect(answer, no);
        });
      }
    }
  });

  testWidgets('a held Escape closes the question and nothing behind it', (
    tester,
  ) async {
    await _open(tester, ['X:']);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('go'), findsOneWidget);
  });

  group('confirmCloseWithMounts', () {
    testWidgets('names a single drive and warns about unsaved work', (
      tester,
    ) async {
      await _open(tester, ['X:']);

      expect(find.text('Disconnect X:?'), findsOneWidget);
      expect(
        find.textContaining('X: is mounted through Airclone'),
        findsOneWidget,
      );
      expect(find.textContaining('may lose unsaved work'), findsOneWidget);
    });

    testWidgets('pluralises for several drives', (tester) async {
      await _open(tester, ['X:', 'Y:']);

      expect(find.text('Disconnect mounted drives?'), findsOneWidget);
      expect(
        find.textContaining('X:, Y: are mounted through Airclone'),
        findsOneWidget,
      );
      expect(find.textContaining('those drives'), findsOneWidget);
    });

    testWidgets('"Disconnect and close" proceeds with the close', (
      tester,
    ) async {
      final answer = await _open(tester, ['X:']);

      await tester.tap(find.text('Disconnect and close'));
      await tester.pumpAndSettle();

      expect(answer.value, isTrue);
    });

    testWidgets('"Keep Airclone open" cancels the close', (tester) async {
      final answer = await _open(tester, ['X:']);

      await tester.tap(find.text('Keep Airclone open'));
      await tester.pumpAndSettle();

      expect(answer.value, isFalse);
    });

    testWidgets('a tap outside does NOT dismiss it', (tester) async {
      final answer = await _open(tester, ['X:']);

      // barrierDismissible:false — a stray click must not decide something
      // this consequential in either direction.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(find.text('Disconnect X:?'), findsOneWidget);
      expect(answer.value, isNull);
    });
  });
}
