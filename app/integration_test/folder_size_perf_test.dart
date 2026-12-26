import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/folder_sizes.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/shell_harness.dart';

class _Desktop extends DeviceFormController {
  @override
  DeviceForm build() => DeviceForm.desktop;
}

class _LiveListings extends ShellClient {
  _LiveListings(this.engine);
  final HttpRcloneClient engine;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? args,
  ]) {
    if (method == 'operations/list' || method == 'operations/stat') {
      return engine.rpc(method, args);
    }
    return super.rpc(method, args);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const root = String.fromEnvironment('BENCH_ROOT');
  const exe = String.fromEnvironment('BENCH_RCLONE');
  // One case to a run, so that the memory of one does not count for the next.
  // `both` lists the two datasets as folders, so that both are measured.
  const dataset = String.fromEnvironment('BENCH_CASE');
  const enabled = bool.fromEnvironment('BENCH_AUTO');
  testWidgets('measure $dataset with auto=$enabled', (t) async {
    final base = Directory(root);
    final disk = Remote(
      name: 'Test disk',
      type: 'local',
      fs: dataset == 'both' ? '${base.path}/' : '${base.path}/$dataset/',
      isLocal: true,
    );
    final conf = File('${Directory.systemTemp.path}/benchmark.conf')
      ..writeAsStringSync('');
    final engine = HttpRcloneClient(
      instanceTag: 'folder-size-perf',
      rclonePath: exe,
      configPath: conf.path,
      requestTimeout: const Duration(minutes: 4),
    );
    await engine.start();
    addTearDown(engine.quit);
    final shell = await pumpShell(
      t,
      open: null,
      client: _LiveListings(engine),
      size: const Size(1280, 800),
      overrides: [deviceFormProvider.overrideWith(_Desktop.new)],
      prefs: {'auto_local_folder_sizes': enabled},
    );
    var peakRss = ProcessInfo.currentRss;
    final start = Stopwatch()..start();
    await shell.pane(0).open(disk);
    await t.pump();
    final listedMs = start.elapsedMilliseconds;
    final entries = shell.state(0).entries.length;
    final expected = switch (dataset) {
      'million' => 1000000,
      'folders' => 1000,
      _ => 2,
    };
    expect(entries, expected, reason: '${shell.state(0).error}');
    peakRss = max(peakRss, ProcessInfo.currentRss);
    final frames = <FrameTiming>[];
    void track(List<FrameTiming> report) => frames.addAll(report);
    SchedulerBinding.instance.addTimingsCallback(track);
    if (dataset == 'both') {
      // Both counts get their second.
      for (var i = 0; i < 40; i++) {
        await t.pump(const Duration(milliseconds: 100));
        peakRss = max(peakRss, ProcessInfo.currentRss);
      }
    } else {
      final anchor = dataset == 'million' ? 'file-0000000' : 'folder-0000';
      final scrollable = find
          .ancestor(
            of: find.text(anchor).first,
            matching: find.byType(Scrollable),
          )
          .first;
      final point = t.getCenter(scrollable);
      for (var i = 0; i < 12; i++) {
        await t.timedDragFrom(
          point,
          const Offset(0, -480),
          const Duration(milliseconds: 250),
        );
        await t.pump(const Duration(milliseconds: 80));
        peakRss = max(peakRss, ProcessInfo.currentRss);
      }
    }
    await t.pump(const Duration(milliseconds: 1100));
    SchedulerBinding.instance.removeTimingsCallback(track);
    final durations =
        frames.map((f) => f.totalSpan.inMicroseconds / 1000).toList()..sort();
    expect(durations, isNotEmpty);
    final measured = shell.container.read(folderSizesProvider).length;
    // ignore: avoid_print
    print(
      'BENCH dataset=$dataset auto=$enabled entries=$entries listed_ms=$listedMs '
      'frames=${durations.length} median_ms=${durations[durations.length ~/ 2]} '
      'p95_ms=${durations[(durations.length * .95).ceil() - 1]} '
      'max_ms=${durations.last} rss_mib=${(peakRss / 1048576).toStringAsFixed(1)} '
      'folder_sizes=$measured',
    );
  }, timeout: const Timeout(Duration(minutes: 7)));
}
