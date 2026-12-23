/// Waiting for what a widget test cannot pretend: files, the crypto isolate and
/// the image codec take as long as the computer needs, and the first use of each
/// takes longest (about half a second on a quiet PC, several on a busy one).
///
/// So app time stands still until that work is done. A test then only says how
/// much APP time passes, and the result does not depend on the computer.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:airclone/src/state/cache_crypto.dart';
import 'package:airclone/src/state/thumbnail_disk.dart';
import 'package:airclone/src/state/thumbnail_queue.dart';
import 'package:airclone/src/state/thumbnail_rule.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

/// A remote that takes app time to answer.
abstract interface class PretendRemote {
  /// Listings and downloads of thumbnails it has not answered yet.
  int get now;
}

/// Real work that takes longer than this has hung.
const _limit = Duration(minutes: 2);

final _watched = <ProviderContainer, PretendRemote>{};

/// From now on [pass] waits for the thumbnails that [container] makes of the
/// files of [remote]. Call [unwatch] before the container is disposed.
void watchThumbnails(ProviderContainer container, PretendRemote remote) =>
    _watched[container] = remote;

void unwatch(ProviderContainer container) => _watched.remove(container);

/// Starts the one crypto isolate of this process, for a file whose tests do not
/// wait for what they store. It would otherwise start inside the first test that
/// needs it, and if that one ends too early nobody hears that it is running:
/// every later test in the file then waits for it in vain.
Future<void> startCacheCrypto() async {
  final c = ProviderContainer();
  await c.read(cacheCryptoProvider).seal(Uint8List(1), 'cloud');
  c.dispose();
}

/// The probe of [DecodableKinds] runs outside the queue.
final _probed = Expando<bool>();

bool _probing(ProviderContainer c) {
  if (!c.exists(decodableKindsProvider)) return false;
  final kinds = c.read(decodableKindsProvider.notifier);
  if (_probed[kinds] == null) {
    _probed[kinds] = false;
    unawaited(kinds.known.whenComplete(() => _probed[kinds] = true));
  }
  return !_probed[kinds]!;
}

/// What is going on that only real time can finish, or null.
String? _realWork({required bool writes}) {
  var running = 0;
  for (final c in _watched.keys) {
    final disk = c.read(thumbDiskProvider);
    if (disk.isReading) return 'reading stored thumbnails';
    if (writes && disk.isWriting) return 'storing thumbnails';
    if (_probing(c)) return 'trying which pictures can be decoded';
    running += c.read(thumbQueueProvider).running;
  }
  // Work that is not waiting for its remote is decoding what came from it.
  final asked = _watched.values.toSet().fold(0, (sum, r) => sum + r.now);
  if (running > asked) return 'making thumbnails';
  if (PaintingBinding.instance.imageCache.pendingImageCount > 0) {
    return 'decoding a picture on screen';
  }
  return null;
}

/// Finishes the real work under way without any app time passing. With [writes]
/// also what nobody waits for: thumbnails on their way to the disk.
Future<void> finishRealWork(WidgetTester tester, {bool writes = false}) =>
    _hold(tester, () => _realWork(writes: writes));

/// Waits, in real time only, until [done]. For work the thumbnail queue does not
/// know about; [what] says in a failure what did not come.
Future<void> untilReally(
  WidgetTester tester,
  String what,
  bool Function() done,
) => _hold(tester, () => done() ? null : what);

Future<void> _hold(WidgetTester tester, String? Function() waitingFor) async {
  final clock = Stopwatch()..start();
  for (var what = waitingFor(); what != null; what = waitingFor()) {
    if (clock.elapsed > _limit) {
      fail('Still $what after ${_limit.inMinutes} minutes');
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1)),
    );
    await tester.pump(Duration.zero);
  }
}

/// Lets [times] steps of [step] pass in the app, with all real work finished
/// after each. Work that nothing here knows about gets [real] in every step.
Future<void> pass(
  WidgetTester tester,
  int times,
  Duration step, {
  Duration real = const Duration(milliseconds: 4),
}) async {
  for (var i = 0; i < times; i++) {
    await tester.runAsync(() => Future<void>.delayed(real));
    await tester.pump(step);
    await finishRealWork(tester);
  }
}
