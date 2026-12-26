// material (not widgets) for the ScaffoldMessenger that tells the user why
// something was not copied.
import '../state/display_name.dart';
import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/job.dart';
import '../rclone/models/remote.dart';
import '../state/app_layout.dart';
import '../state/arranged_layout.dart';
import '../state/browser_controller.dart';
import '../state/clipboard_controller.dart';
import '../state/engine_controller.dart';
import '../state/file_ops.dart';
import '../state/file_undo.dart';
import '../state/folder_outcome.dart';
import '../state/name_conflict.dart';
import '../state/replacement_check.dart';
import '../state/transfer_service.dart';
import 'commands/window_scope.dart';
import 'copy_conflict_dialog.dart';
import 'layout_kit/address.dart' show addressOf;
import 'pane_drag.dart' show PaneDragData, joinPath;

/// Completes when the transfer that is being prepared (its question included)
/// has been sent; null when there is none. A second paste/drop meanwhile is
/// refused, so it can't dispatch the same move twice or stack a second conflict
/// dialog.
final _transferInFlightProvider = StateProvider<Completer<void>?>((_) => null);

/// Where the files that this browser is uploading will be. No job knows them.
final _uploadsProvider = Provider<List<List<String>>>((_) => []);

/// Things to transfer that share one folder.
typedef TransferSource = ({
  Remote remote,
  String parentPath,
  List<String> names,
});

/// The single conflict-aware "paste the clipboard into [dest]" routine shared by
/// the keyboard shortcut (home screen) and the per-pane context menu, so both
/// entry points behave identically. When pasted names already exist in [dest],
/// the user is asked to Skip / Replace / Keep both; otherwise it pastes
/// straight through. Refreshes pane [paneIndex] afterwards.
Future<void> pasteClipboardInto(
  BuildContext context,
  WidgetRef ref, {
  required BrowserState dest,
  required int paneIndex,
}) async {
  final remote = dest.remote;
  if (remote == null) return;
  await pasteClipboardIntoFolder(
    context,
    ref,
    destRemote: remote,
    destPath: dest.path,
    refreshPaneIndex: paneIndex,
    knownNames: dest.knownNames,
  );
}

/// Conflict-aware paste into an arbitrary [destRemote]+[destPath] (e.g. a
/// subfolder the user right-clicked "Paste" onto). See [transferNamesIntoFolder];
/// clears the clipboard after a successful cut.
Future<void> pasteClipboardIntoFolder(
  BuildContext context,
  WidgetRef ref, {
  required Remote destRemote,
  required String destPath,
  required int refreshPaneIndex,
  Iterable<String>? knownNames,
}) async {
  final w = windowOf(context, ref);
  final clip = w.ref.read(clipboardControllerProvider);
  if (clip.isEmpty || clip.remote == null) return;
  final ran = await transferSourcesInto(
    w.context,
    w.ref,
    sources: clipboardSources(clip),
    destRemote: destRemote,
    destPath: destPath,
    type: clip.isCut ? JobType.move : JobType.copy,
    refreshPaneIndex: refreshPaneIndex,
    knownNames: knownNames,
  );
  if (ran && clip.isCut && w.context.mounted) {
    w.ref.read(clipboardControllerProvider.notifier).clear();
  }
}

/// What a paste of [clip] sends, by folder.
List<TransferSource> clipboardSources(ClipboardItems clip) => [
  for (final g in clip.folders)
    (
      remote: clip.remote!,
      parentPath: g.parentPath,
      names: [for (final f in g.files) f.name],
    ),
];

/// What a drop of [files] sends, by folder.
List<TransferSource> dragSources(PaneDragData files) => [
  for (final g in files.folders)
    (
      remote: files.remote,
      parentPath: g.parentPath,
      names: [for (final f in g.files) f.name],
    ),
];

/// The shared conflict-aware transfer core behind both paste and drag-drop:
/// moves [names] (leaf names sharing [srcParentPath] on [srcRemote]) into
/// [destPath] on [destRemote] as [type]. See [transferSourcesInto].
Future<bool> transferNamesIntoFolder(
  BuildContext context,
  WidgetRef ref, {
  required Remote srcRemote,
  required String srcParentPath,
  required List<String> names,
  required Remote destRemote,
  required String destPath,
  required JobType type,
  int? refreshPaneIndex,
  Iterable<String>? knownNames,
}) => transferSourcesInto(
  context,
  ref,
  sources: [(remote: srcRemote, parentPath: srcParentPath, names: names)],
  destRemote: destRemote,
  destPath: destPath,
  type: type,
  refreshPaneIndex: refreshPaneIndex,
  knownNames: knownNames,
);

/// Copies or moves everything in [sources] into [destPath] on [destRemote].
///
/// The destination is asked for its names before planning, and the
/// user is prompted (Skip / Replace / Keep both) about every name that is taken,
/// once per source. [knownNames], what the caller has on screen, only adds to
/// that. Nothing is sent before the last answer, and nothing at all when one of
/// them is Cancel. A destination that cannot be read gets nothing.
///
/// Of things with one name from two folders the second gets a name of its own:
/// "Replace" is about what was there before.
///
/// Something that is in the folder already is not moved, and a copy of it gets a
/// name of its own without a question. No folder is put inside itself.
///
/// Refreshes pane [refreshPaneIndex] (if given) and returns true when anything
/// was actually sent. Goes on when the pane it was started from goes away.
Future<bool> transferSourcesInto(
  BuildContext context,
  WidgetRef ref, {
  required List<TransferSource> sources,
  required Remote destRemote,
  required String destPath,
  required JobType type,
  int? refreshPaneIndex,
  Iterable<String>? knownNames,
}) async {
  if (!ref.read(engineControllerProvider).isReady ||
      sources.every((s) => s.names.isEmpty)) {
    return false;
  }
  final w = windowOf(context, ref);
  if (w.ref.read(_transferInFlightProvider) != null) {
    _say(
      w.context,
      'Nothing was sent: the folder for the transfer before this one is still '
      'being checked. Try again in a moment.',
    );
    return false;
  }
  return _whileBusy(w, () async {
    final dest = await _Destination.read(w, destRemote, destPath);
    if (dest == null) return false;
    (knownNames ?? const []).forEach(dest.take);
    final svc = w.ref.read(transferServiceProvider);
    final move = type == JobType.move;
    // Two folders side by side can have one name.
    final doing = w.ref.read(arrangedLayoutProvider) == AppLayout.airclone
        ? null
        : '${move ? 'Moving' : 'Copying'} to ${displayName(addressOf(destRemote, destPath))}';
    var ran = false;
    final sent = <String>{};
    final todo =
        <
          ({
            TransferSource from,
            PastePlan step,
            bool replaces,
            ReplacementCheck? approval,
          })
        >[];
    var alreadyThere = false;
    var insideItself = false;
    final fromHere = <TransferSource>{};
    for (final s in sources) {
      final from = placeOf(s.remote.fs, s.parentPath);
      if (from.length != dest.place.length ||
          !await isWithin(from, dest.place, dest.ignoresCase)) {
        continue;
      }
      fromHere.add(s);
      // They were picked too, so nothing that comes along may replace them.
      for (final n in s.names) {
        if (await dest.has(n)) dest.takeForThis(n);
      }
    }
    for (final s in sources) {
      final sameFolder = fromHere.contains(s);
      if (sameFolder && move) {
        alreadyThere = true;
        continue;
      }
      final names = <String>[];
      for (final n in s.names) {
        final self = placeOf(s.remote.fs, joinPath(s.parentPath, n));
        if (await isWithin(dest.place, self, dest.ignoresCase)) {
          insideItself = true;
        } else {
          names.add(n);
        }
      }
      if (!w.context.mounted) return false;
      final plan = await dest.plan(
        w.context,
        names,
        keepBoth: sameFolder,
        doing: doing,
        kindsOf: (names) => _kindsOf(w, s, names),
      );
      if (plan == null || !w.context.mounted) return false;
      for (final step in plan) {
        // Gone from there since, or it would have another name.
        if (sameFolder && step.src == step.dst) continue;
        // Only a name explicitly approved by the person can be replaced.
        final replaces = dest.approved.containsKey(step.dst);
        todo.add((
          from: s,
          step: step,
          replaces: replaces,
          approval: dest.approved.remove(step.dst),
        ));
      }
      // The next source may have a file of the same name.
      plan.map((step) => step.dst).forEach(dest.takeForThis);
    }
    final history = move ? w.ref.read(undoHistoryProvider.notifier) : null;
    final generation = history?.generation;
    final arrivals = <UndoItem>[];
    var pending = move ? todo.where((entry) => !entry.replaces).length : 0;
    void finishMove(UndoItem? arrival) {
      if (arrival != null) arrivals.add(arrival);
      if (--pending == 0 && arrivals.isNotEmpty && generation != null) {
        history?.remember(
          UndoAction(rename: false, items: arrivals),
          generation,
        );
      }
    }

    for (final (i, (:from, :step, :replaces, :approval)) in todo.indexed) {
      await svc.transfer(
        srcRemote: from.remote,
        srcPath: joinPath(from.parentPath, step.src),
        dstRemote: destRemote,
        dstPath: joinPath(destPath, step.dst),
        type: type,
        replaces: replaces,
        onArrival: move && !replaces ? finishMove : null,
        approval: approval,
      );
      sent.add(step.dst);
      ran = true;
      // Lets the window draw and answer in between.
      if ((i + 1) % 250 == 0) await Future<void>.delayed(Duration.zero);
    }
    if (!w.context.mounted) return ran;
    if (ran) {
      w.ref.read(folderOutcomeProvider.notifier).state = FolderOutcome(
        destRemote.fs,
        destPath,
        sent,
      );
    }
    if (insideItself) {
      _say(w.context, 'A folder cannot be put inside itself.');
    } else if (alreadyThere && !ran) {
      _say(w.context, 'Already in this folder, so nothing was moved.');
    }
    if (ran && refreshPaneIndex != null) {
      await w.ref.read(paneProvider(refreshPaneIndex).notifier).refresh();
    }
    // Only "true" (→ caller clears a cut clipboard) when something moved; a
    // skip-everything choice dispatches nothing and must keep the selection.
    return ran;
  });
}

/// Uploads [names] from this browser into [folderPath] on [remote], asking about
/// the names that are taken as [transferSourcesInto] does. [send] writes one
/// file, named `src` here and `dst` there, and deals with its own failure.
///
/// Waits for a transfer that is being prepared: a dropped file can be read only
/// now, so refusing it would lose it.
Future<void> uploadNamesIntoFolder(
  BuildContext context,
  WidgetRef ref, {
  required List<String> names,
  required Remote remote,
  required String folderPath,
  required Future<void> Function(PastePlan step) send,
}) async {
  final w = windowOf(context, ref);
  while (w.context.mounted) {
    final other = w.ref.read(_transferInFlightProvider);
    if (other == null) break;
    await other.future;
  }
  if (names.isEmpty || !w.context.mounted) return;
  final uploads = w.ref.read(_uploadsProvider);
  final sending = <(PastePlan, List<String>, ReplacementCheck?)>[];
  await _whileBusy(w, () async {
    final dest = await _Destination.read(w, remote, folderPath);
    if (dest == null || !w.context.mounted) return;
    final plan = await dest.plan(
      w.context,
      names,
      kindsOf: (taken) async => {for (final n in taken) n: false},
    );
    for (final step in plan ?? const <PastePlan>[]) {
      sending.add((step, [...dest.place, step.dst], dest.approved[step.dst]));
    }
    uploads.addAll(sending.map((s) => s.$2));
  });
  try {
    for (final (step, place, approval) in sending) {
      if (approval != null &&
          !await approval.stillApproved(
            w.ref.read(engineControllerProvider).client,
          )) {
        if (w.context.mounted) _say(w.context, replacementChanged);
        continue;
      }
      await send(step);
      uploads.remove(place);
    }
  } finally {
    for (final (_, place, _) in sending) {
      uploads.remove(place);
    }
  }
}

/// Asks about [dest], a place written out whole such as `gd:a/b.zip`, as
/// [transferSourcesInto] does when something is there. It is a folder that gets
/// the contents of an archive ([folder]), or a file.
///
/// Returns where to write and whether that may replace what is there, or null
/// when nothing is to be written. An empty folder is no conflict. What cannot
/// be replaced, as a folder by a file or one of the [sources] by what is made
/// of it, is kept without a question. [nameInRoot] is for a second folder when
/// [dest] is a whole remote, which has no name.
Future<({String dest, bool replaces, ReplacementCheck? approval})?>
askWhereToWrite(
  BuildContext context,
  WidgetRef ref,
  String dest, {
  required bool folder,
  Iterable<String> sources = const [],
  String nameInRoot = 'Archive',
}) async {
  final w = windowOf(context, ref);
  if (placeOf(dest).any((p) => p == '.' || p == '..')) {
    _say(w.context, 'Write the destination without "." or ".." in it.');
    return null;
  }
  if (w.ref.read(_transferInFlightProvider) != null) {
    _say(
      w.context,
      'Nothing was written: the folder for the transfer before this one is '
      'still being checked. Try again in a moment.',
    );
    return null;
  }
  Remote at(String fs) => Remote(
    name: fs,
    type: '',
    fs: fs,
    isLocal: RegExp(r'^([A-Za-z]:)?/').hasMatch(fs),
  );
  return _whileBusy(w, () async {
    final (folder: parent, :name) = splitPlace(dest);
    final there = await _Destination.read(w, at(parent), '', mayBeNew: true);
    if (there == null) return null;
    if (name.isEmpty && !folder) {
      if (w.context.mounted) _say(w.context, 'The archive needs a name.');
      return null;
    }
    if (name.isEmpty ? there.taken.isEmpty : !await there.has(name)) {
      return (dest: dest, replaces: false, approval: null);
    }
    Future<String> free(String n) async {
      var name = n;
      for (var i = 2; await there.has(name); i++) {
        name = numberedName(n, i, isFolder: folder);
      }
      return '$parent$name';
    }

    final second = name.isEmpty ? nameInRoot : name;
    final isFolder =
        name.isEmpty ||
        there.folders.any((f) => f.toLowerCase() == name.toLowerCase());
    var keep =
        isFolder != folder ||
        there._differentSpelling(name, byCase: await there.ignoresCase());
    for (final s in sources) {
      final place = placeOf(s);
      keep |=
          place.length == there.place.length + 1 &&
          await isWithin(place, [...there.place, name], there.ignoresCase);
    }
    if (keep) {
      return (dest: await free(second), replaces: false, approval: null);
    }
    if (folder && name.isNotEmpty) {
      final inside = await _Destination.read(
        w,
        at('$parent$name/'),
        '',
        mayBeNew: true,
      );
      if (inside == null) return null;
      if (inside.taken.isEmpty) {
        return (dest: dest, replaces: false, approval: null);
      }
    }
    if (!w.context.mounted) return null;
    // Taken while the question is up, so it does not wait.
    final stamp = there
        .snapshot(name)
        .then<ReplacementCheck?>((check) => check, onError: (_) => null);
    final shown = name.isEmpty ? dest : name;
    final choice = await showCopyConflictDialog(
      w.context,
      collisions: [shown],
      total: 1,
      folders: {if (folder) shown},
    );
    if (!w.context.mounted) return null;
    return switch (choice) {
      ConflictChoice.overwrite => (
        dest: dest,
        replaces: true,
        approval: await stamp.timeout(
          replacementCheckWait,
          onTimeout: () => null,
        ),
      ),
      ConflictChoice.keepBoth => (
        dest: await free(second),
        replaces: false,
        approval: null,
      ),
      ConflictChoice.skip || ConflictChoice.cancel => null,
    };
  });
}

/// For each of [names] in [source] whether it is a folder. Without those it does
/// not say it of.
Future<Map<String, bool>> _kindsOf(
  WindowScope w,
  TransferSource source,
  List<String> names,
) async {
  final client = w.ref.read(engineControllerProvider).client;
  if (client == null) return const {};
  final ops = RcApi(client).operations;
  final wanted = names.toSet();
  try {
    if (wanted.length > 4) {
      final all = await ops.listOrNull(
        source.remote.listFs,
        source.parentPath,
        opt: Remote.namesOpt,
      );
      return {
        for (final f in all ?? const <RcloneFile>[])
          if (wanted.contains(f.name)) f.name: f.isDir,
      };
    }
    return {
      for (final n in wanted)
        // As it is listed: otherwise a linked folder on this computer is not there.
        if (await ops.stat(source.remote.listFs, joinPath(source.parentPath, n))
            case final f?)
          n: f.isDir,
    };
  } catch (_) {
    return const {};
  }
}

Future<T> _whileBusy<T>(WindowScope w, Future<T> Function() prepare) async {
  final latch = w.ref.read(_transferInFlightProvider.notifier);
  final done = Completer<void>();
  latch.state = done;
  try {
    return await prepare();
  } finally {
    if (latch.mounted) latch.state = null;
    done.complete();
  }
}

void _say(BuildContext context, String text) => ScaffoldMessenger.maybeOf(
  context,
)?.showSnackBar(SnackBar(content: Text(displayText(text))));

/// The folder that is about to be written to, and the names taken there.
class _Destination {
  _Destination._(
    this.place,
    this.taken,
    this.ignoresCase,
    this._client,
    this._fs,
    this._path,
  ) : _canonical = {for (final n in taken) canonicalName(n)},
      _folded = {for (final n in taken) canonicalName(n.toLowerCase())};

  final List<String> place;
  final RcloneClient _client;
  final String _fs;
  final String _path;

  /// The names the person chose to replace, each with what was there, if that
  /// could be seen.
  final approved = <String, ReplacementCheck?>{};

  Future<ReplacementCheck> snapshot(String name) => ReplacementCheck.capture(
    _client,
    (fs: _fs, path: name.isEmpty ? _path : joinPath(_path, name)),
  );

  /// Added to by [take] only.
  final Set<String> taken;
  final Set<String> _canonical;
  final Set<String> _folded;

  void take(String name) {
    taken.add(name);
    _canonical.add(canonicalName(name));
    _folded.add(canonicalName(name.toLowerCase()));
  }

  /// Names that what is being sent now will have there.
  final _ours = <String>{};

  void takeForThis(String name) {
    take(name);
    _ours.add(name);
  }

  /// Those of [taken] that are known to be folders, and known to be files. A
  /// remote that allows a name twice can have it in both.
  final folders = <String>{};
  final files = <String>{};

  /// Whether `A.txt` and `a.txt` are one file there. Asked at most once, and
  /// only when it matters.
  final Future<bool> Function() ignoresCase;

  /// Asks [remote] what is in [path]. Null, once the user has been told, when it
  /// does not say. With [mayBeNew] a folder that is not there is an empty one.
  static Future<_Destination?> read(
    WindowScope w,
    Remote remote,
    String path, {
    bool mayBeNew = false,
  }) async {
    final place = placeOf(remote.fs, path);
    final ops = w.ref.read(fileOpsProvider);
    Future<bool>? answer;
    Future<bool> ignoresCase() => answer ??= ops.ignoresCase(remote);
    final client = w.ref.read(engineControllerProvider).client;
    if (client != null) {
      try {
        // What is still on its way first: a transfer that ends in between is
        // then in one of the two, or in both.
        final taken = await w.ref
            .read(transferServiceProvider)
            .namesOnTheWay(place, ignoresCase);
        if (!w.context.mounted) return null;
        for (final u in [...w.ref.read(_uploadsProvider)]) {
          if (u.length > place.length &&
              await isWithin(u, place, ignoresCase)) {
            taken.add(u[place.length]);
          }
        }
        // listOrNull, not list: an answer with NO listing in it must reach the
        // fail-closed path below rather than arriving here as "empty folder".
        List<RcloneFile>? entries;
        try {
          entries = await RcApi(
            client,
          ).operations.listOrNull(remote.listFs, path, opt: Remote.namesOpt);
        } on RcloneException catch (e) {
          if (!mayBeNew || !e.message.contains('directory not found')) rethrow;
          entries = const [];
        }
        if (!w.context.mounted) return null;
        if (entries != null) {
          taken.addAll(entries.map((f) => f.name));
          return _Destination._(
              place,
              taken,
              ignoresCase,
              client,
              remote.fs,
              path,
            )
            ..folders.addAll([
              for (final f in entries)
                if (f.isDir) f.name,
            ])
            ..files.addAll([
              for (final f in entries)
                if (!f.isDir) f.name,
            ]);
        }
      } catch (_) {
        // Fall through.
      }
    }
    // FAIL CLOSED. An unreadable destination used to become an empty name
    // set, which reads as "no collisions" and dispatches a plain overwrite
    // — the one path in this function that could destroy a file without
    // ever asking. If we cannot see what is there, we do not write over it.
    if (w.context.mounted) {
      _say(
        w.context,
        "Couldn't check the destination folder, so nothing was "
        'copied — check the connection and try again.',
      );
    }
    return null;
  }

  /// Whether [name] is taken.
  Future<bool> has(String name) async =>
      _canonical.contains(canonicalName(name)) ||
      (_folded.contains(canonicalName(name.toLowerCase())) &&
          await ignoresCase());

  bool _differentSpelling(String name, {required bool byCase}) {
    final compare = byCase ? name.toLowerCase() : name;
    final key = canonicalName(compare);
    return taken.any((old) {
      final spelling = byCase ? old.toLowerCase() : old;
      return spelling != compare && canonicalName(spelling) == key;
    });
  }

  /// What to send of [names] and under which names, once the user has been asked
  /// about those that are taken. Null when they cancel. [keepBoth] is the answer
  /// when there is nothing to ask: a file cannot replace itself. [kindsOf] says
  /// which of some names are folders where they come from.
  Future<List<PastePlan>?> plan(
    BuildContext context,
    List<String> names, {
    bool keepBoth = false,
    String? doing,
    required Future<Map<String, bool>> Function(List<String> names) kindsOf,
  }) async {
    var collisions = collidingNames(names, taken);
    var byCase = false;
    final alike = collidingNames(names, taken, ignoreCase: true);
    // A name can be taken as it is, and be one of ours but for its case.
    final oursFolded = {for (final n in _ours) canonicalName(n.toLowerCase())};
    final likeOurs = names.any(
      (n) =>
          !_ours.contains(n) &&
          oursFolded.contains(canonicalName(n.toLowerCase())),
    );
    if ((alike.length > collisions.length || likeOurs) && await ignoresCase()) {
      byCase = true;
      collisions = alike;
    }
    // Those get a name of their own, so there is nothing to ask about them.
    final ours = byCase ? oursFolded : _ours.map(canonicalName).toSet();
    collisions = [
      for (final n in collisions)
        if (!ours.contains(canonicalName(byCase ? n.toLowerCase() : n))) n,
    ];
    if (!context.mounted) return null;
    var here = const <String, bool>{};
    var unlike = const <String>{};
    var choice = ConflictChoice.overwrite; // no collisions ⇒ plain copy/move
    if (keepBoth) {
      choice = ConflictChoice.keepBoth;
    } else if (collisions.isNotEmpty) {
      Set<String> among(Set<String> known) {
        String key(String n) => canonicalName(byCase ? n.toLowerCase() : n);
        final keys = known.map(key).toSet();
        return {
          for (final n in collisions)
            if (keys.contains(key(n))) n,
        };
      }

      final there = among(folders);
      final filesThere = among(files);
      here = await kindsOf(collisions);
      if (!context.mounted) return null;
      // The engine would fail at it, after the question was answered.
      unlike = {
        for (final n in collisions)
          if (here[n] case final isFolder?
              when (isFolder ? filesThere : there).contains(n) &&
                  !(isFolder ? there : filesThere).contains(n))
            n,
      };
      final equivalent = {
        for (final name in collisions)
          if (_differentSpelling(name, byCase: byCase)) name,
      };
      unlike = unlike.difference(equivalent);
      final replaceable = collisions
          .where((n) => !unlike.contains(n) && !equivalent.contains(n))
          .toList();
      // Looked at while the question is up, twelve at a time.
      final checks = <String, ReplacementCheck>{};
      final queue = [...replaceable];
      Future<void> look() async {
        while (queue.isNotEmpty) {
          final n = queue.removeLast();
          try {
            checks[n] = await snapshot(n);
          } catch (_) {
            // Replaced without this look.
          }
        }
      }

      final looking = Future.wait([for (var i = 0; i < 12; i++) look()]);
      if (!context.mounted) return null;
      choice = await showCopyConflictDialog(
        context,
        collisions: collisions,
        total: names.length,
        folders: there,
        unlike: unlike,
        equivalent: equivalent,
        doing: doing,
      );
      if (!context.mounted || choice == ConflictChoice.cancel) {
        queue.clear();
        return null;
      }
      if (choice == ConflictChoice.overwrite) {
        await looking.timeout(replacementCheckWait, onTimeout: () => const []);
        for (final n in replaceable) {
          approved[n] = checks[n];
        }
      }
      queue.clear();
    }
    // Where the number goes depends on it only for a name with a dot.
    final unknown = [
      for (final n in alike)
        if (n.contains('.') && !here.containsKey(n)) n,
    ];
    if (unknown.isNotEmpty) {
      here = {...here, ...await kindsOf(unknown)};
      if (!context.mounted) return null;
    }
    return planPaste(
      names,
      taken,
      choice,
      ignoreCase: byCase,
      unlike: unlike,
      ours: _ours,
      folders: {
        for (final MapEntry(key: name, value: isFolder) in here.entries)
          if (isFolder) name,
      },
    );
  }
}
