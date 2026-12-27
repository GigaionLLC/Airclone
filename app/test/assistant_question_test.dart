/// The question as the user sees it.
library;

import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:airclone/src/assistant/approval.dart';
import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/assistant/gate.dart';
import 'package:airclone/src/assistant/host.dart';
import 'package:airclone/src/assistant/look_actions.dart';
import 'package:airclone/src/ui/assistant_question.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_rig.dart';
import 'support/explorer_shot.dart';
import 'support/shell_harness.dart';

/// Writes the pictures to `build/explorer_shots/`.
const _shots = bool.fromEnvironment('QUESTION_SHOTS');

Question question({
  Caller by = assistant,
  String title = 'Move 2 items to the trash?',
  List<String> paths = const ['Reports/2025.xlsx', 'Reports/Old drafts'],
  String from = '',
}) => Question(
  caller: by,
  title: title,
  place: 'work',
  paths: paths,
  from: from,
  about: const ['', 'Folder with 214 files, 3.1 MB'],
  total: 'Together 215 files, 3.2 MB',
  warning: 'Everything in a folder goes with it.',
);

void main() {
  late FakeQuestionWindow window;
  late Approvals approvals;

  setUp(() {
    window = FakeQuestionWindow();
    approvals = Approvals(window);
  });

  /// How it ended: null when it was allowed.
  List<AssistantCode?> ask([Question? what, CallStop? stop]) {
    final ended = <AssistantCode?>[];
    unawaited(
      approvals
          .ask(what ?? question(), stop ?? CallStop())
          .then(
            (_) => ended.add(null),
            onError: (Object e) => ended.add((e as AssistantError).code),
          ),
    );
    return ended;
  }

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    Skin skin = Skin.airclone,
    Brightness brightness = Brightness.light,
    double letters = 1,
    Widget child = const SizedBox.expand(),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [approvalsProvider.overrideWithValue(approvals)],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(skin, brightness),
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(letters)),
            child: QuestionLayer(child: app!),
          ),
          home: Scaffold(body: child),
        ),
      ),
    );
  }

  final allow = find.widgetWithText(TextButton, 'Allow once');
  final decline = find.widgetWithText(FilledButton, 'Decline');
  bool usable(WidgetTester t) => t.widget<TextButton>(allow).enabled;
  const second = Duration(seconds: 1);

  testWidgets('says who asks, what, where and which ones', (tester) async {
    await pump(tester);
    ask(question(paths: [for (var i = 1; i <= 13; i++) 'Docs/file $i.txt']));
    await tester.pumpAndSettle();
    for (final text in [
      'An assistant asks. It calls itself “robot 1”.',
      'Move 2 items to the trash?',
      'Everything in a folder goes with it.',
      'Together 215 files, 3.2 MB',
      'Folder with 214 files, 3.1 MB',
      'In work, 13 items:',
      'Docs/file 1.txt',
      'Docs/file 10.txt',
      'and 3 more',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('Docs/file 11.txt'), findsNothing);
    approvals.answer(approvals.open!, allow: false);
    await tester.pumpAndSettle();
    expect(decline, findsNothing);
  });

  testWidgets('a name cannot hide what it is', (tester) async {
    await pump(tester);
    ask(
      question(
        by: const Caller(name: '', cli: true),
        paths: ['a\u202Etxt.exe', 'b\nand 0 more', '\u3164\u2800'],
        from: 'c\u202Etxt.exe',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('a\u27E6U+202E\u27E7txt.exe'), findsOneWidget);
    expect(find.text('b\u27E6U+000A\u27E7and 0 more'), findsOneWidget);
    expect(find.text('\u27E6U+3164\u27E7\u27E6U+2800\u27E7'), findsOneWidget);
    expect(find.text('From c\u27E6U+202E\u27E7txt.exe'), findsOneWidget);
    expect(
      find.text('A command in a terminal asks. It gives no name.'),
      findsOneWidget,
    );
    approvals.answer(approvals.open!, allow: false);
    await tester.pump();
  });

  testWidgets('Allow does nothing in the first second', (tester) async {
    final up = Completer<bool>();
    window.comesUp = () => up.future;
    await pump(tester);
    final ended = ask();
    // A window that is slow to come up does not use it up.
    await tester.pump();
    await tester.pump(second * 3);
    await tester.pump();
    expect(usable(tester), false);
    up.complete(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(allow, warnIfMissed: false);
    await tester.pump();
    expect(ended, isEmpty);
    expect(usable(tester), false);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(allow);
    await tester.pump();
    expect(ended, [null]);
  });

  testWidgets('the next question has a first second of its own', (
    tester,
  ) async {
    await pump(tester);
    final first = ask();
    final second_ = ask(question(title: 'The other one?'));
    await tester.pump();
    await tester.pump(second * 2);
    expect(find.text('The other one?'), findsNothing);
    // A double click.
    final at = tester.getCenter(allow);
    await tester.tapAt(at);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('The other one?'), findsOneWidget);
    await tester.tapAt(at);
    await tester.pump();
    expect(first, [null]);
    expect(second_, isEmpty);
    await tester.tap(decline);
    await tester.pump();
    expect(second_, [AssistantCode.approvalDeclined]);
  });

  for (final key in [
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.escape,
  ]) {
    testWidgets('${key.keyLabel} meant for something else never allows', (
      tester,
    ) async {
      final typed = FocusNode();
      addTearDown(typed.dispose);
      await pump(tester, child: TextField(focusNode: typed, autofocus: true));
      await tester.pump();
      expect(typed.hasFocus, true);
      final ended = ask();
      await tester.pump();
      await tester.pump(second * 2);
      expect(usable(tester), true);
      // What is behind asks for the keyboard, as a list that came in does.
      typed.requestFocus();
      await tester.pump();
      expect(typed.hasFocus, false);
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expect(ended, [AssistantCode.approvalDeclined]);
      // The keyboard goes back to where it was.
      expect(typed.hasFocus, true);
    });
  }

  testWidgets('nothing behind it can be clicked, nor a click there answer', (
    tester,
  ) async {
    var clicks = 0;
    await pump(
      tester,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => clicks++,
      ),
    );
    final ended = ask();
    await tester.pump();
    await tester.pump(second * 2);
    await tester.tapAt(const Offset(20, 20));
    await tester.pump();
    expect(clicks, 0);
    expect(ended, isEmpty);
    approvals.answer(approvals.open!, allow: false);
    await tester.pump();
    await tester.tapAt(const Offset(20, 20));
    expect(clicks, 1);
  });

  testWidgets('is over a dialog, which stays as it was', (tester) async {
    await pump(tester);
    final context = tester.element(find.byType(Scaffold));
    final result = <Object?>[];
    unawaited(
      showDialog<bool>(
        context: context,
        builder: (_) => const AlertDialog(title: Text('Something else')),
      ).then(result.add),
    );
    await tester.pumpAndSettle();
    final ended = ask();
    await tester.pumpAndSettle();
    // The app closes its topmost dialog meanwhile, with an answer to that one.
    Navigator.of(context).pop(true);
    await tester.pumpAndSettle();
    expect(result, [true]);
    expect(ended, isEmpty);
    expect(decline, findsOneWidget);
    approvals.answer(approvals.open!, allow: false);
    await tester.pump();
  });

  testWidgets('its time starts when it is shown, and ends with a no', (
    tester,
  ) async {
    await pump(tester);
    final first = ask();
    await tester.pump(second);
    final next = ask();
    await tester.pump(const Duration(seconds: 118));
    expect(first, isEmpty);
    await tester.pump(second);
    await tester.pump(second);
    expect(first, [AssistantCode.approvalTimeout]);
    await tester.pump(const Duration(seconds: 118));
    expect(next, isEmpty);
    await tester.pump(second * 2);
    expect(next, [AssistantCode.approvalTimeout]);
    await tester.pump();
    expect((approvals.open, window.calls.last), (null, 'end'));
  });

  testWidgets('one that is given up goes away', (tester) async {
    await pump(tester);
    final stop = CallStop();
    final ended = ask(null, stop);
    await tester.pumpAndSettle();
    stop.stop(AssistantCode.cancelled);
    await tester.pumpAndSettle();
    expect(ended, [AssistantCode.cancelled]);
    expect(decline, findsNothing);
  });

  testWidgets('closing the window of the app is a no', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('airclone/window'),
      (_) async => null,
    );
    await pumpApp(
      tester,
      overrides: [approvalsProvider.overrideWithValue(approvals)],
    );
    await tester.pump(second);
    final ended = ask();
    await tester.pump();
    await tester.pump(second * 2);
    expect(decline, findsOneWidget);
    // Small: that was all, the app goes on for the others.
    final exits = <AppExitResponse>[];
    unawaited(tester.binding.handleRequestAppExit().then(exits.add));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(exits, [AppExitResponse.cancel]);
    expect(ended, [AssistantCode.approvalDeclined]);
    await tester.pumpWidget(const SizedBox());
  }, variant: shellPlatform);

  for (final skin in Skin.values) {
    for (final brightness in Brightness.values) {
      for (final (name, size, letters) in const [
        ('card', Size(1100, 760), 1.0),
        ('small', Size(480, 440), 1.0),
        ('small200', Size(480, 440), 2.0),
      ]) {
        testWidgets('${skin.name} ${brightness.name} $name', (tester) async {
          if (_shots) await loadExplorerFonts();
          await pump(
            tester,
            size: size,
            skin: skin,
            brightness: brightness,
            letters: letters,
          );
          ask(
            question(
              paths: [
                'Reports/${'a very long name ' * 8}.xlsx',
                for (var i = 0; i < 11; i++) 'Reports/$i.txt',
              ],
            ),
          );
          await tester.pumpAndSettle();
          await tester.pump(second * 2);
          await tester.pumpAndSettle();
          // Both can be reached without scrolling. An overflow fails by itself.
          final all = Offset.zero & size;
          for (final button in [allow, decline]) {
            final at = tester.getRect(button);
            expect(all.contains(at.topLeft), true);
            expect(all.contains(at.bottomRight), true);
          }
          if (_shots) {
            await explorerShot(
              tester,
              'question_${skin.name}_${brightness.name}_$name',
              whole: true,
            );
          }
          approvals.answer(approvals.open!, allow: false);
          await tester.pump();
        });
      }
    }
  }
}
