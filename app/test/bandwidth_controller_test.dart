/// The bandwidth limit reaches every engine, also one that is not up yet when
/// it is asked for.
library;

import 'dart:convert';

import 'package:airclone/src/state/bandwidth_controller.dart';
import 'package:airclone/src/state/bw_schedule_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

class _Client implements RcloneClient {
  String rate = 'off';
  bool fails = false;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (fails) throw StateError('no');
    if (params?['rate'] case final String to) rate = to;
    return {'rate': rate};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine extends EngineController {
  @override
  EngineUi build() => const EngineUi(phase: EnginePhase.starting);
  void now(RcloneClient? client) => state = EngineUi(
    phase: client == null ? EnginePhase.starting : EnginePhase.ready,
    client: client,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer c;
  _Engine engine() => c.read(engineControllerProvider.notifier) as _Engine;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'bw_schedule': jsonEncode({
        'enabled': true,
        'windows': [
          {'hour': 8, 'minute': 0, 'rate': '10M'},
        ],
      }),
    });
    c = ProviderContainer(
      overrides: [engineControllerProvider.overrideWith(_Engine.new)],
    );
    addTearDown(c.dispose);
  });

  test('the timetable read before the engine is up still applies', () async {
    c.read(bwScheduleControllerProvider);
    await pumpEventQueue();
    final client = _Client();
    engine().now(client);
    await pumpEventQueue();
    expect(client.rate, '10M');
    expect(c.read(bandwidthControllerProvider).rate, '10M');
  });

  test('a new engine gets the limit the last one had', () async {
    final limit = c.read(bandwidthControllerProvider.notifier);
    engine().now(_Client());
    expect(await limit.setLimit('5M'), isTrue);
    engine().now(null);
    final next = _Client();
    engine().now(next);
    await pumpEventQueue();
    expect(next.rate, '5M');
  });

  test('it says when the engine did not take it', () async {
    final limit = c.read(bandwidthControllerProvider.notifier);
    expect(await limit.setLimit('5M'), isFalse);
    engine().now(_Client()..fails = true);
    expect(await limit.setLimit('5M'), isFalse);
    expect(c.read(bandwidthControllerProvider).isLimited, isFalse);
  });

  test('without a limit the one of the engine is shown', () async {
    c.read(bandwidthControllerProvider);
    engine().now(_Client()..rate = '2M');
    await pumpEventQueue();
    expect(c.read(bandwidthControllerProvider).rate, '2M');
  });
}
