/// The notification that keeps transfers alive on Android: what it says, and
/// that it is never there without one.
library;

import 'dart:async';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/android_transfer_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Job _job(int id, {double speed = 0, JobStatus status = JobStatus.running}) =>
    Job(
      id: id,
      type: JobType.copy,
      source: 'a:x',
      dest: 'b:x',
      status: status,
      speedBps: speed,
    );

const _mb = 1024 * 1024.0;

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('airclone/native');
  final calls = <String>[];
  Future<Object?> Function(MethodCall call)? answer;

  setUp(() {
    calls.clear();
    answer = null;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) {
      final text = (c.arguments as Map?)?['text'];
      calls.add(text == null ? c.method : '${c.method} $text');
      return answer?.call(c) ?? Future.value();
    });
  });

  test('it shows the speed of the transfers, and follows it', () async {
    final keeper = TransferServiceKeeper();
    keeper.follow([_job(1, speed: 237 * _mb)]);
    await pumpEventQueue();
    keeper.follow([
      _job(1, speed: 10 * _mb),
      _job(2, status: JobStatus.queued),
      _job(3, speed: 99 * _mb, status: JobStatus.success),
    ]);
    await pumpEventQueue();
    expect(calls, [
      'requestNotificationPermission',
      'startTransferService 1 transfer · 237 MB/s',
      'startTransferService 2 transfers · 10 MB/s',
    ]);
  });

  test('one left over from an earlier session is taken away', () async {
    TransferServiceKeeper().follow(const []);
    await pumpEventQueue();
    expect(calls, ['stopTransferService']);
  });

  test(
    'a transfer that ends during the permission question leaves none',
    () async {
      final asked = Completer<Object?>();
      answer = (c) => c.method == 'requestNotificationPermission'
          ? asked.future
          : Future.value();
      final keeper = TransferServiceKeeper();
      keeper.follow([_job(1)]);
      await pumpEventQueue();
      keeper.follow([_job(1, status: JobStatus.success)]);
      asked.complete();
      await pumpEventQueue();
      expect(calls.last, 'stopTransferService');
    },
  );

  testWidgets('a stop that fails is tried again', (t) async {
    var fail = true;
    answer = (c) => fail && c.method == 'stopTransferService'
        ? Future.error(PlatformException(code: 'no'))
        : Future.value();
    final keeper = TransferServiceKeeper()..follow([_job(1)]);
    await t.pump();
    keeper.follow(const []);
    await t.pump();
    fail = false;
    calls.clear();
    await t.pump(const Duration(seconds: 6));
    expect(calls, ['stopTransferService']);
    keeper.dispose();
  });
}
