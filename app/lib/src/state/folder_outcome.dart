import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What something the user did left behind in a folder, so that a view of that
/// folder can select it: what was pasted, dropped or made there.
@immutable
class FolderOutcome {
  const FolderOutcome(this.fs, this.path, this.added) : deleted = const {};

  /// These names were deleted there: what comes after them is next.
  const FolderOutcome.deleted(this.fs, this.path, this.deleted)
    : added = const {};

  final String fs;
  final String path;

  /// Names, which may not be there yet: a transfer takes time.
  final Set<String> added;

  /// Names. Something else that is gone was lost by the remote itself.
  final Set<String> deleted;
}

/// The last one. Every new one counts, also when it says the same.
final folderOutcomeProvider = StateProvider<FolderOutcome?>((_) => null);
