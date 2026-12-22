import 'dart:async';

import 'package:airclone/src/state/thumbnail_queue.dart';
import 'package:flutter_test/flutter_test.dart';

/// The line that thumbnails and folder covers wait in: newest screen first,
/// abandoned work never starts, one job per picture, limits always kept.
void main() {
  late ThumbQueue queue;
  late ThumbGate general;
  late ThumbGate folder;
  late List<String> started;
  late Map<String, Completer<String?>> open;

  setUp(() {
    queue = ThumbQueue();
    [folder, general, _] = queue.gates('cloud:', folder: true);
    started = [];
    open = {};
  });

  Future<String?> ask(String key, {ThumbWant? want, List<ThumbGate>? gates}) =>
      queue.run<String>(
        key,
        gates: gates ?? [general],
        want: want,
        work: (_) {
          started.add(key);
          return (open[key] = Completer<String?>()).future;
        },
      );

  Future<void> tick() => Future<void>.delayed(Duration.zero);

  /// Fills every slot of the place so that whatever is asked next has to wait.
  Future<void> fill() async {
    for (var i = 0; i < 4; i++) {
      unawaited(ask('busy$i', want: queue.want()));
    }
    await tick();
    expect(started, hasLength(4));
    started.clear();
  }

  /// Finishes the busy jobs one at a time, so the order of the rest shows.
  Future<void> drain() async {
    while (open.isNotEmpty) {
      final key = open.keys.first;
      open.remove(key)!.complete(key);
      await tick();
    }
  }

  test('the newest screen goes first, each screen from the top', () async {
    await fill();
    final old = [for (var i = 0; i < 3; i++) queue.want()];
    for (var i = 0; i < 3; i++) {
      unawaited(ask('old$i', want: old[i]));
    }
    await tick(); // the next frame
    final fresh = [for (var i = 0; i < 3; i++) queue.want()];
    // Asked out of order, as disk lookups finish in any order.
    for (final i in [2, 0, 1]) {
      unawaited(ask('new$i', want: fresh[i]));
    }
    await drain();
    expect(started, ['new0', 'new1', 'new2', 'old0', 'old1', 'old2']);
  });

  test('a request nobody wants any more never starts', () async {
    await fill();
    final want = queue.want();
    final gone = ask('gone', want: want);
    want.release();
    expect(await gone, isNull);
    await drain();
    expect(started, isEmpty);
  });

  test('a shared request lives until the last tile lets go', () async {
    await fill();
    final a = queue.want();
    final b = queue.want();
    final first = ask('x', want: a);
    final second = ask('x', want: b);
    a.release();
    await drain();
    expect(started, ['x'], reason: 'still wanted by b, and only made once');
    expect(await second, 'x');
    expect(await first, 'x');
  });

  test('asking again after a drop starts afresh', () async {
    await fill();
    final a = queue.want();
    final dropped = ask('x', want: a);
    a.release();
    final again = ask('x', want: queue.want()); // same moment, new tile
    await drain();
    expect(await dropped, isNull);
    expect(await again, 'x');
    expect(started, ['x']);
  });

  test('a new tile moves a waiting request to the front', () async {
    await fill();
    unawaited(ask('x', want: queue.want()));
    await tick();
    unawaited(ask('y', want: queue.want()));
    await tick();
    unawaited(ask('x', want: queue.want()));
    await drain();
    expect(started, ['x', 'y']);
  });

  test('a retry goes back to its own place in the line', () async {
    final early = queue.want();
    final first = ask('early', want: early);
    await tick();
    open.remove('early')!.complete(null); // failed
    expect(await first, isNull);
    started.clear();

    await fill();
    unawaited(ask('late', want: queue.want()));
    unawaited(ask('early', want: early));
    await drain();
    expect(started, ['late', 'early']);
  });

  test(
    'background work waits behind the screen and is never dropped',
    () async {
      await fill();
      final want = queue.want();
      unawaited(ask('all1'));
      unawaited(ask('all2'));
      unawaited(ask('all1', want: want));
      await tick();
      unawaited(ask('tile', want: queue.want()));
      want.release(); // all1 is still background work
      await drain();
      expect(started, ['tile', 'all1', 'all2']);
    },
  );

  test('a limit holds even for requests arriving as a slot frees', () async {
    var now = 0;
    var peak = 0;
    Future<String?> job(String key) => queue.run<String>(
      key,
      gates: [folder],
      want: queue.want(),
      work: (_) async {
        if (++now > peak) peak = now;
        await tick();
        now--;
        return key;
      },
    );
    await Future.wait([
      for (var i = 0; i < 30; i++)
        job('a$i').then((_) => job('b$i')).then((_) => job('c$i')),
    ]);
    expect(peak, folder.slots);
  });

  test('a dropped job gives back the gate it already held', () async {
    await fill(); // general is full
    final wants = [for (var i = 0; i < 3; i++) queue.want()];
    for (var i = 0; i < 3; i++) {
      unawaited(ask('cover$i', want: wants[i], gates: [folder, general]));
    }
    await tick(); // all three folder slots taken, waiting at general
    for (final w in wants) {
      w.release();
    }
    unawaited(ask('next', want: queue.want(), gates: [folder, general]));
    await drain();
    expect(started, ['next']);
  });

  test('work that throws answers null and frees its slot', () async {
    for (var i = 0; i < 6; i++) {
      expect(
        await queue.run<String>(
          'bad$i',
          gates: [general],
          want: queue.want(),
          work: (_) => throw StateError('no'),
        ),
        isNull,
      );
    }
    unawaited(ask('ok', want: queue.want()));
    await tick();
    expect(started, ['ok']);
  });

  test('running work learns that nobody waits for it', () async {
    final want = queue.want();
    final gate = Completer<void>();
    bool? wanted;
    final result = queue.run<String>(
      'x',
      gates: [general],
      want: want,
      work: (keepGoing) async {
        await gate.future;
        wanted = keepGoing();
        return wanted! ? 'x' : null;
      },
    );
    await tick();
    want.release();
    gate.complete();
    expect(await result, isNull);
    expect(wanted, isFalse);
  });
}
