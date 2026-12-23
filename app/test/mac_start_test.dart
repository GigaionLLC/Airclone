import 'dart:async';

import 'package:airclone/src/state/mac_start.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const channel = MethodChannel('airclone/native');
  final asked = <String>[];
  Future<Object?> Function() answer = () async => null;

  void listen(WidgetTester t) {
    asked.clear();
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) {
      asked.add(call.method);
      return answer();
    });
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
  }

  testWidgets('a Mac is waited for', (t) async {
    final ready = Completer<Object?>();
    answer = () => ready.future;
    listen(t);
    var done = false;
    unawaited(macPluginsReady(mac: true).then((_) => done = true));
    await t.pump(const Duration(seconds: 1));
    expect(asked, ['pluginsReady']);
    expect(done, isFalse);
    ready.complete(null);
    await t.pump();
    expect(done, isTrue);
  });

  testWidgets('a Mac that never answers does not keep the window away', (
    t,
  ) async {
    answer = () => Completer<Object?>().future;
    listen(t);
    var done = false;
    unawaited(macPluginsReady(mac: true).then((_) => done = true));
    await t.pump(const Duration(seconds: 11));
    expect(done, isTrue);
  });

  testWidgets('nobody else is asked', (t) async {
    answer = () async => null;
    listen(t);
    await macPluginsReady(mac: false);
    expect(asked, isEmpty);
  });
}
