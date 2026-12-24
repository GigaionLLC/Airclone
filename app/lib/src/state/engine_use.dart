import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:airclone_rc/airclone_rc.dart';
import 'archive_service.dart';
import 'engine_controller.dart';
import 'jobs_controller.dart';
import 'mount_controller.dart';
import 'quit_guard.dart';
import 'serve_controller.dart';

/// What a restart of the engine cuts off: the same as quitting does, and what
/// is served on the network. An archive program goes on, and is left out.
@immutable
class EngineUse {
  const EngineUse(this.cost, {this.serves = 0});
  final QuitCost cost;
  final int serves;

  bool get isFree => cost.isFree && serves == 0;
}

/// Asked of the engine itself, because the lists on screen can be seconds old.
/// Those are used when it does not answer.
Future<EngineUse> engineUseNow(ProviderContainer ref) async {
  final client = ref.read(engineControllerProvider).client;
  final apart = ref.read(archiveServiceProvider).onTheirOwn;
  final jobs = ref
      .read(jobsControllerProvider)
      .where((j) => !apart.contains(j.id));
  final drives = ref.read(mountControllerProvider);
  final served = ref.read(serveControllerProvider).length;
  Future<T> ask<T>(
    String method,
    String key,
    T Function(List<Object?>) read,
    T known,
  ) async {
    if (client == null) return known;
    try {
      final reply = await client
          .rpc(method)
          .timeout(const Duration(seconds: 3));
      return switch (reply[key]) {
        final List<Object?> list => read(list),
        _ => known,
      };
    } catch (_) {
      return known;
    }
  }

  List<String> points(Iterable<MountInfo> mounts) => [
    for (final m in mounts)
      if (m.mountPoint.isNotEmpty) m.mountPoint,
  ];
  final (mounts, serves) = await (
    ask(
      'mount/listmounts',
      'mountPoints',
      (list) => points(list.map(MountInfo.fromList)),
      points(drives),
    ),
    ask('serve/list', 'list', (list) => list.length, served),
  ).wait;
  return EngineUse(
    QuitCost.of(jobs: jobs, mounts: mounts),
    serves: serves,
  );
}
