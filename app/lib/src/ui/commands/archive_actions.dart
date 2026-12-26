/// Compress and extract, through the `rclone archive` command.
library;

import '../../state/display_name.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/archive_command.dart';
import '../../state/archive_service.dart';
import '../../state/browser_controller.dart';
import '../archive_dialogs.dart';
import '../pane_drag.dart' show joinPath;
import '../paste_action.dart' show askWhereToWrite;
import 'entry_target.dart';

/// Compress the selection (or the clicked item) into a new archive. A single
/// item archives directly; multiple items archive their folder scoped by
/// `--include` filters for each selected name — which is why this takes ONE
/// [group]: the filters are relative to one source folder.
Future<void> compressGroup(
  BuildContext context,
  WidgetRef ref,
  BrowserState state,
  EntryGroup group,
) async {
  final archives = ref.read(archiveServiceProvider);
  final remote = state.remote!;
  final targets = group.files;
  final parent = group.parentPath;
  final single = targets.length == 1;
  final dirPrefix = parent.isEmpty ? '' : '$parent/';
  final leaf = single
      ? archiveLeaf(targets.first)
      : (parent.isEmpty ? remote.name : parent.split('/').last);
  final choice = await showCompressDialog(
    context,
    initialDest: '${remote.fs}$dirPrefix$leaf${ArchiveFormat.zip.ext}',
    what: single
        ? 'Compressing "${displayName(targets.first.name)}"'
        : 'Compressing ${targets.length} items',
    singleSource: single,
  );
  if (choice == null || !context.mounted) return;
  final to = await askWhereToWrite(
    context,
    ref,
    choice.dest,
    folder: false,
    sources: [
      for (final t in targets) '${remote.fs}${joinPath(parent, t.name)}',
    ],
  );
  if (to == null) return;
  final String source;
  final extraFlags = <String>[];
  if (single) {
    source = '${remote.fs}${joinPath(parent, targets.first.name)}';
  } else {
    source = '${remote.fs}$parent';
    for (final t in targets) {
      // The name is a literal, but --include is a GLOB — escape metacharacters
      // so e.g. `data[1].csv` archives itself, not `data1.csv`.
      final g = escapeRcloneGlob(t.name);
      extraFlags
        ..add('--include')
        ..add(t.isDir ? '/$g/**' : '/$g');
    }
  }
  final cmd = buildArchiveCommand(
    op: ArchiveOp.create,
    source: source,
    dest: to.dest,
    format: choice.format,
    fullPath: single && choice.fullPath,
    extraFlags: extraFlags,
  );
  await archives.runJob(cmd, replaces: to.replaces, approval: to.approval);
  if (context.mounted) archiveStarted(context, 'Compressing…');
}

Future<void> extractArchiveTo(
  BuildContext context,
  WidgetRef ref,
  BrowserState state,
  EntryLoc loc,
) async {
  final remote = state.remote!;
  final file = loc.file;
  final dirPrefix = loc.parentPath.isEmpty ? '' : '${loc.parentPath}/';
  final into = '${remote.fs}$dirPrefix${archiveLeaf(file)}';
  final dest = await showExtractToDialog(
    context,
    initialDest: into,
    what: 'Extracting "${displayName(file.name)}"',
  );
  if (dest == null || !context.mounted) return;
  await extractArchive(context, ref, state, loc, dest: dest);
}

/// Extracts [loc] into the folder [dest], once the user has been asked about
/// what is there already.
Future<void> extractArchive(
  BuildContext context,
  WidgetRef ref,
  BrowserState state,
  EntryLoc loc, {
  required String dest,
}) async {
  final archives = ref.read(archiveServiceProvider);
  final to = await askWhereToWrite(
    context,
    ref,
    dest,
    folder: true,
    nameInRoot: archiveLeaf(loc.file),
  );
  if (to == null) return;
  final source = '${state.remote!.fs}${loc.path}';
  final cmd = buildArchiveCommand(
    op: ArchiveOp.extract,
    source: source,
    dest: to.dest,
  );
  await archives.runJob(cmd, replaces: to.replaces, approval: to.approval);
  if (context.mounted) archiveStarted(context, 'Extracting…');
}

/// The archive base name for a browser entry — a file's name with its known
/// archive extension stripped (`Photos.tar.gz` → `Photos`), else the name as-is.
String archiveLeaf(RcloneFile f) {
  final fmt = archiveFormatForName(f.name);
  if (fmt != null && f.name.length > fmt.ext.length) {
    return f.name.substring(0, f.name.length - fmt.ext.length);
  }
  final dot = f.name.lastIndexOf('.');
  return (!f.isDir && dot > 0) ? f.name.substring(0, dot) : f.name;
}

void archiveStarted(BuildContext context, String label) {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(content: Text('$label see the Transfers panel for progress.')),
  );
}

/// Extract [loc] into a NEW subfolder named after the archive (not the current
/// folder), so that its members do not land among the files here.
Future<void> extractArchiveHere(
  BuildContext context,
  WidgetRef ref,
  BrowserState state,
  EntryLoc loc,
) async {
  final dirPrefix = loc.parentPath.isEmpty ? '' : '${loc.parentPath}/';
  await extractArchive(
    context,
    ref,
    state,
    loc,
    dest: '${state.remote!.fs}$dirPrefix${archiveLeaf(loc.file)}',
  );
}
