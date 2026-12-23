/// A bin in memory, for tests of what the app does with one.
library;

import 'package:airclone/src/state/recycle_bin.dart';

class FakeBin implements RecycleBin {
  FakeBin({
    this.name = 'Trash',
    this.answers = const {},
    this.fails = const {},
  });

  String? name;

  /// What [check] says about a path other than yes.
  Map<String, BinCheck> answers;

  /// What [put] throws for a path.
  Map<String, Exception> fails;

  /// What it holds, as `fs|path`, with a `/` behind a folder.
  final held = <String>[];
  Future<void>? wait;

  @override
  Future<String?> nameFor(String fs, String folder) async => name;

  @override
  Future<List<BinCheck>> check(String fs, List<BinEntry> entries) async => [
    for (final e in entries)
      answers[e.path] ??
          (name == null
              ? const BinCheck.no('No Trash here.')
              : const BinCheck.yes()),
  ];

  @override
  Future<void> put(String fs, BinEntry entry) async {
    await wait;
    if (fails[entry.path] case final e?) throw e;
    held.add('$fs|${entry.path}${entry.isDir ? '/' : ''}');
  }
}
