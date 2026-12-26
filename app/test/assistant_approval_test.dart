/// What has to be allowed each time: that it is asked, and that only what was
/// allowed is done. A `delete` of its own stands in for every command here.
library;

import 'dart:async';

import 'package:airclone/src/assistant/activity_log.dart';
import 'package:airclone/src/assistant/approval.dart';
import 'package:airclone/src/assistant/change_actions.dart';
import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/assistant/gate.dart';
import 'package:airclone/src/assistant/look_actions.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_rig.dart';

void main() {
  late AssistantRig rig;
  late String id;

  /// What is there now.
  late Map<String, int> files;
  late List<List<String>> done;

  var clock = DateTime.utc(2026);

  void start({Duration callTime = const Duration(seconds: 120)}) {
    files = {'a': 1, 'b': 2};
    done = [];
    rig = AssistantRig(
      FakeEngine(
        (_, _) => {},
        config: const {
          'gd': {'type': 'drive'},
        },
      ),
      callTime: callTime,
      now: () => clock,
    );
    rig.core.actions['delete'] = rig.core.changing((call, _) async {
      final paths = (call.args['paths'] as List).cast<String>();
      return Found(
        question: Question(
          caller: call.caller,
          title: 'Delete ${paths.length} items?',
          place: call.places.single.$1.label,
          paths: paths,
          stamps: [for (final p in paths) files[p]],
        ),
        () async {
          done.add((call.args['paths'] as List).cast());
          return const Answer({'ok': true});
        },
      );
    });
  }

  setUp(() async {
    start();
    id = await rig.allow('gd', {Permission.look, Permission.delete});
  });

  Future<Object?> delete(
    List<String> paths, {
    CallStop? stop,
    Caller by = assistant,
  }) async {
    try {
      final answer = await rig.core.call(by, 'delete', {
        'place': id,
        'paths': paths,
      }, stop: stop);
      return answer.data;
    } on AssistantError catch (e) {
      return e.code;
    }
  }

  Future<OpenQuestion> asked([bool Function(OpenQuestion)? which]) async {
    for (var i = 0; i < 500; i++) {
      final now = rig.approvals.open;
      if (now != null && now.onScreen && (which?.call(now) ?? true)) return now;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    throw StateError('nothing was asked');
  }

  test('is done once it was allowed, and hides the window', () async {
    final answer = delete(['a']);
    final question = await asked();
    expect(question.question.caller, assistant);
    expect(question.question.paths, ['a']);
    expect(done, isEmpty);
    rig.approvals.answer(question, allow: true);
    expect(await answer, {'ok': true});
    expect(done, [
      ['a'],
    ]);
    expect(rig.questionWindow.calls, ['show', 'end']);
    expect((await rig.log.changes()).single.outcome, Outcome.done);
    expect(await rig.log.looks(), isEmpty);
    // The next one is asked again.
    final next = delete(['a']);
    rig.approvals.answer(await asked((q) => q != question), allow: false);
    expect(await next, AssistantCode.approvalDeclined);
    expect(done, hasLength(1));
  });

  test('declined, closed, given up: nothing is done', () async {
    var answer = delete(['a']);
    rig.approvals.answer(await asked(), allow: false);
    expect(await answer, AssistantCode.approvalDeclined);

    answer = delete(['a']);
    await asked();
    expect(await rig.approvals.windowClosed(), true);
    expect(await answer, AssistantCode.approvalDeclined);

    rig.approvals.mayAskAgain();
    final stop = CallStop();
    answer = delete(['a'], stop: stop);
    final question = await asked();
    stop.stop(AssistantCode.cancelled);
    expect(await answer, AssistantCode.cancelled);
    expect(rig.approvals.open, null);
    // An answer that comes too late.
    rig.approvals.answer(question, allow: true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(done, isEmpty);
    expect(await rig.approvals.windowClosed(), false);

    final rows = await rig.log.changes();
    expect(rows.map((r) => (r.action, r.outcome, r.error, r.repeats)), [
      ('delete', Outcome.cancelled, 'cancelled', 1),
      ('delete', Outcome.refused, 'approval_declined', 2),
    ]);
  });

  test('something that changed meanwhile is not what was allowed', () async {
    final answer = delete(['a', 'b']);
    final question = await asked();
    files['b'] = 3;
    rig.approvals.answer(question, allow: true);
    expect(await answer, AssistantCode.approvalStale);
    expect(done, isEmpty);
  });

  test('a permission taken away meanwhile counts', () async {
    final answer = delete(['a']);
    final question = await asked();
    await rig.settings.change((now) async => now.copyWith(enabled: false));
    rig.approvals.answer(question, allow: true);
    expect(await answer, AssistantCode.off);
    expect(done, isEmpty);
  });

  /// Waits until [count] questions are in the line, however slow it is here.
  Future<void> inLine(int count) async {
    for (var i = 0; i < 2000 && rig.approvals.waiting < count; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(rig.approvals.waiting, count);
  }

  test('an answer counts for its own question only', () async {
    final a = delete(['a']);
    final first = await asked();
    final b = delete(['b']);
    await inLine(2);
    expect(rig.approvals.open, first);
    rig.approvals.answer(first, allow: true);
    rig.approvals.answer(first, allow: true);
    final second = await asked((q) => q != first);
    rig.approvals.answer(first, allow: true);
    expect(await a, {'ok': true});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(done, [
      ['a'],
    ]);
    rig.approvals.answer(second, allow: false);
    expect(await b, AssistantCode.approvalDeclined);
    // It stayed up in between.
    expect(rig.questionWindow.calls, ['show', 'show', 'end']);
  });

  test('without a window it ends at once', () async {
    rig.questionWindow.comesUp = () async => false;
    expect(await delete(['a']), AssistantCode.noWindow);
    rig.questionWindow.comesUp = () => throw StateError('no display');
    expect(await delete(['a']), AssistantCode.noWindow);
    expect(done, isEmpty);
  });

  test('is not to be answered before the window is up', () async {
    final up = Completer<bool>();
    rig.questionWindow.comesUp = () => up.future;
    final answer = delete(['a']);
    while (rig.approvals.open == null) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    rig.approvals.answer(rig.approvals.open!, allow: true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(done, isEmpty);
    up.complete(true);
    rig.approvals.answer(await asked(), allow: false);
    expect(await answer, AssistantCode.approvalDeclined);
  });

  test('only so many can wait', () async {
    final all = [
      for (var i = 0; i < Approvals.most; i++) delete(['a']),
    ];
    await asked();
    await inLine(Approvals.most);
    expect(await delete(['a']), AssistantCode.busy);
    OpenQuestion? last;
    // They need not have lined up in the order they were sent.
    for (var i = 0; i < all.length; i++) {
      final now = await asked((q) => q != last);
      rig.approvals.answer(last = now, allow: true);
    }
    expect(await Future.wait(all), everyElement({'ok': true}));
  });

  group('asked again and again:', () {
    Future<Object?> answered(bool allow, {Caller by = assistant}) async {
      final answer = delete(['a'], by: by);
      rig.approvals.answer(await asked(), allow: allow);
      return answer;
    }

    /// How often the window came up.
    int shown() => rig.questionWindow.calls.where((c) => c == 'show').length;

    test('after two that were not allowed there is a pause', () async {
      await answered(false);
      await answered(true);
      await answered(false);
      expect(shown(), 3);
      // Another name is no other assistant. This one gives up by itself.
      final stop = CallStop();
      final other = delete(
        ['a'],
        stop: stop,
        by: const Caller(name: 'other 2', cli: false),
      );
      await asked();
      stop.stop(AssistantCode.cancelled);
      expect(await other, AssistantCode.cancelled);

      expect(await delete(['a']), AssistantCode.askedEnough);
      clock = clock.add(const Duration(minutes: 4, seconds: 59));
      expect(await delete(['b']), AssistantCode.askedEnough);
      expect((shown(), rig.approvals.open), (4, null));
      final row = (await rig.log.changes()).first;
      expect((row.outcome, row.error), (Outcome.refused, 'asked_enough'));

      clock = clock.add(const Duration(seconds: 1));
      expect(await answered(false), AssistantCode.approvalDeclined);
      expect(await answered(true), {'ok': true});
    });

    test('those that wait are not asked either', () async {
      final all = [
        for (var i = 0; i < 4; i++) delete(['a']),
      ];
      final first = await asked();
      rig.approvals.answer(first, allow: false);
      rig.approvals.answer(await asked((q) => q != first), allow: false);
      expect(
        (await Future.wait(all)).where((c) => c == AssistantCode.askedEnough),
        hasLength(2),
      );
      expect((shown(), rig.approvals.open), (2, null));
      expect(done, isEmpty);
    });

    test('a terminal is counted apart', () async {
      await rig.cliOn();
      await answered(false, by: terminal);
      await answered(false, by: terminal);
      await answered(false);
      await answered(true, by: terminal);
      // Waits behind the one that begins the pause.
      final last = delete(['a']);
      final question = await asked();
      final typed = delete(['b'], by: terminal);
      await inLine(2);
      rig.approvals.answer(question, allow: false);
      expect(await last, AssistantCode.approvalDeclined);
      expect(await delete(['a']), AssistantCode.askedEnough);
      rig.approvals.answer(await asked((q) => q != question), allow: true);
      expect(await typed, {'ok': true});
      expect(await delete(['a']), AssistantCode.askedEnough);
    });
  });

  test('the time of the call does not run while it asks', () async {
    start(callTime: const Duration(milliseconds: 400));
    id = await rig.allow('gd', {Permission.delete});
    final answer = delete(['a']);
    final question = await asked();
    await Future<void>.delayed(const Duration(milliseconds: 900));
    rig.approvals.answer(question, allow: true);
    expect(await answer, {'ok': true});
  });
}
