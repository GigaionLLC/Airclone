/// Asks the user before something is done that has to be allowed each time.
///
/// All of it stays in this app: nothing that a program outside sends can answer.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'errors.dart';
import 'gate.dart';
import 'look_actions.dart';

/// What is asked. [stamps] is what the user does not read but relies on, such as
/// size and date of each thing.
@immutable
class Question {
  const Question({
    required this.caller,
    required this.title,
    required this.place,
    required this.paths,
    this.from = '',
    this.about = const [],
    this.total = '',
    this.warning = '',
    this.stamps = const [],
  });

  final Caller caller;

  /// What will be done, as a question: "Move 3 items to the trash?"
  final String title;
  final String place;

  /// All of them. The window shows the first ones and how many more there are.
  final List<String> paths;

  /// What each of them is, as far as there is something to say, such as a
  /// folder and how much is in it; and all of them together. Counting is not the
  /// same each time, so what counts of these is in [stamps] too.
  final List<String> about;
  final String total;

  /// Where it comes from, when that is somewhere else.
  final String from;
  final String warning;
  final List<Object?> stamps;

  /// Another one is not what the user has allowed.
  bool sameAs(Question other) => _all == other._all;
  String get _all => jsonEncode([title, place, paths, from, warning, stamps]);
}

/// The window a question comes up in.
abstract interface class QuestionWindow {
  /// Brings it up, small when it was hidden. False when that cannot be done.
  Future<bool> showQuestion();

  /// Hides it again if it is small. Answers whether it was.
  Future<bool> endQuestion();
}

class OpenQuestion {
  OpenQuestion._(this.question);
  final Question question;
  final _answer = Completer<AssistantCode?>();

  /// Whether the window is up. Until then it is not to be answered.
  var onScreen = false;
}

/// One question at a time; the others wait for their turn.
class Approvals extends ChangeNotifier {
  Approvals(this._window, {DateTime Function()? now})
    : _now = now ?? DateTime.now;
  final QuestionWindow _window;
  final DateTime Function() _now;

  static const time = Duration(seconds: 120);

  /// How many can wait. Nobody should have to decline more than that.
  static const most = 8;

  /// How many are in the line, with the one that is open.
  @visibleForTesting
  int get waiting => _line.length;

  /// After so many questions of assistants in a row that were not allowed, they
  /// cannot ask for a while. Else one could ask until somebody gives in.
  static const mostNo = 2;
  static const pause = Duration(minutes: 5);
  var _no = 0;
  DateTime? _pausedAt;

  final _line = <OpenQuestion>[];
  Timer? _timer;

  /// The one to show now.
  OpenQuestion? get open => _line.firstOrNull;

  /// Returns if the user allows it. Everything else is an [AssistantError].
  Future<void> ask(Question question, CallStop stop) async {
    if (stop.stopped) throw AssistantError(stop.why!);
    if (!question.caller.cli && _paused) {
      throw const AssistantError(AssistantCode.askedEnough);
    }
    if (_line.length >= most) throw const AssistantError(AssistantCode.busy);
    final mine = OpenQuestion._(question);
    _line.add(mine);
    stop.asking.value = true;
    if (open == mine) unawaited(_show(mine));
    try {
      final why = await Future.any([
        mine._answer.future,
        stop.whenStopped.then((_) => stop.why),
      ]);
      _count(mine, why);
      if (why != null) throw AssistantError(why);
    } finally {
      stop.asking.value = false;
      _remove(mine);
    }
  }

  bool get _paused {
    final at = _pausedAt;
    if (at == null) return false;
    // Also when the clock was set back.
    if (_now().difference(at).abs() < pause) return true;
    mayAskAgain();
    return false;
  }

  /// The user was in the settings, so somebody is there who decides.
  void mayAskAgain() {
    _no = 0;
    _pausedAt = null;
  }

  /// One that was taken back while it was up counts too: nobody allowed it. For
  /// all assistants together, because a name is only what a program says.
  void _count(OpenQuestion mine, AssistantCode? why) {
    if (mine.question.caller.cli || mine != open) return;
    if (why == null) return mayAskAgain();
    if (why == AssistantCode.noWindow || ++_no < mostNo) return;
    _pausedAt = _now();
    for (final other in [..._line]) {
      if (other == mine || other.question.caller.cli) continue;
      _line.remove(other);
      other._answer.complete(AssistantCode.askedEnough);
    }
  }

  void answer(OpenQuestion question, {required bool allow}) {
    if (question._answer.isCompleted) return;
    if (allow && !question.onScreen) return;
    question._answer.complete(allow ? null : AssistantCode.approvalDeclined);
  }

  /// The window was closed. Answers whether that is all there is to it, because
  /// it was up only for a question.
  Future<bool> windowClosed() async {
    final now = open;
    if (now == null) return false;
    // First, so that the next question brings it up again.
    final small = await _window.endQuestion();
    answer(now, allow: false);
    return small;
  }

  Future<void> _show(OpenQuestion next) async {
    // First, so that the window comes up with the question in it.
    notifyListeners();
    var up = false;
    try {
      up = await _window.showQuestion().timeout(const Duration(seconds: 10));
    } catch (_) {
      // Then it is not up.
    }
    if (open != next || next._answer.isCompleted) return;
    if (!up) return next._answer.complete(AssistantCode.noWindow);
    next.onScreen = true;
    _timer = Timer(time, () {
      if (next._answer.isCompleted) return;
      next._answer.complete(AssistantCode.approvalTimeout);
    });
    notifyListeners();
  }

  void _remove(OpenQuestion gone) {
    final shown = gone == open;
    _line.remove(gone);
    if (!shown) return;
    _timer?.cancel();
    final next = open;
    if (next != null) {
      unawaited(_show(next));
    } else {
      notifyListeners();
      unawaited(_window.endQuestion());
    }
  }
}
