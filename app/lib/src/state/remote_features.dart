import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'bucket_folders.dart';
import 'engine_controller.dart';
import 'same_place.dart' show Place;

/// rclone backend capabilities for a remote (from `operations/fsinfo`'s
/// `Features` map) — e.g. `PublicLink`, `About`, `CanHaveEmptyDirectories`.
/// Cached per fs; used to capability-gate UI (a local backend has no public links).
final remoteFeaturesProvider = FutureProvider.family<Map<String, bool>, String>(
  (ref, fs) async {
    final client = ref.watch(engineControllerProvider).client;
    if (client == null) return const {};
    try {
      final res = await RcApi(client).operations.fsInfo(fs);
      final feats =
          (res['Features'] as Map?)?.cast<String, dynamic>() ?? const {};
      return {for (final e in feats.entries) e.key: e.value == true};
    } catch (_) {
      return const {};
    }
  },
);

/// Whether [at] is the top of a storage that keeps only buckets (or
/// containers): a new folder there is one, not a plain folder. Uses the same
/// check as the New Folder note, so wrappers and paths inside a bucket are
/// told apart from its top.
final bucketsOnlyAtProvider = FutureProvider.autoDispose.family<bool, Place>((
  ref,
  at,
) async {
  final client = ref.watch(engineControllerProvider).client;
  if (client == null) return false;
  try {
    return await BucketFolders(client).bucketIn(at) != null;
  } catch (_) {
    return false;
  }
});
