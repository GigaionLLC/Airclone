/// The dialogs that say what will be deleted or replaced, on a small phone with
/// large text, upright and on its side: every sentence is there to the end, or
/// can be scrolled to, and every button is in reach.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/sync_preview.dart';
import 'package:airclone/src/state/tasks_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/ui/bisync_confirm.dart';
import 'package:airclone/src/ui/config_encryption_dialog.dart';
import 'package:airclone/src/ui/console_pane.dart';
import 'package:airclone/src/ui/copy_conflict_dialog.dart';
import 'package:airclone/src/ui/dedupe_dialog.dart';
import 'package:airclone/src/ui/file_op_dialogs.dart';
import 'package:airclone/src/ui/folder_tools.dart';
import 'package:airclone/src/ui/photo_backup_section.dart';
import 'package:airclone/src/ui/remove_all_remotes.dart';
import 'package:airclone/src/ui/shell/remote_actions.dart';
import 'package:airclone/src/ui/sync_preview_dialog.dart';
import 'package:airclone/src/ui/tasks_panel.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/transfer_options_dialog.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/explorer_shot.dart';

const _work = Remote(name: 'work', type: 'drive', fs: 'work:');
const _cloud = Remote(name: 'photos-cloud', type: 'drive', fs: 'photos-cloud:');

class _Twice implements RcloneClient {
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async => {
    'list': [
      for (final folder in ['Photos from the summer', 'Backup'])
        {
          'Path': '$folder/a day at the sea with everybody.jpg',
          'Name': 'a day at the sea with everybody.jpg',
          'Size': 10,
          'IsDir': false,
          'Hashes': {'MD5': 'h1'},
        },
    ],
  };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(loadExplorerFonts);

  final preview = previewOf(TransferMode.sync);
  final dialogs = <String, void Function(BuildContext, WidgetRef)>{
    'sync preview': (c, _) => showSyncPreviewDialog(
      c,
      preview: preview,
      fromLabel: 'work:Photos',
      toLabel: 'box:Photos',
    ),
    'two-way baseline': (c, _) => showBisyncBaselineConfirm(
      c,
      path1Label: 'work:Photos',
      path2Label: 'box:Photos',
    ),
    'baseline of a task': (c, _) => showBaselineDialog(
      c,
      const TransferTask(
        id: '1',
        name: 'Photos',
        srcFs: 'work:Photos',
        srcLabel: 'work:Photos',
        dstFs: 'box:Photos',
        dstLabel: 'box:Photos',
        options: TransferOptions(mode: TransferMode.bisync),
      ),
    ),
    'the name is taken': (c, _) => showCopyConflictDialog(
      c,
      collisions: const [
        'a day at the sea with everybody and the dog.jpg',
        'Letters',
      ],
      total: 3,
      folders: const {'Letters'},
      doing: 'Copying to work:Photos',
    ),
    'delete': (c, _) => showDeleteConfirm(
      c,
      const [
        RcloneFile(name: 'Letters', path: 'Letters', isDir: true, size: -1),
      ],
      place: 'work:Papers',
      sharedNames: const [],
      why: 'This remote has no bin that Airclone can use.',
    ),
    'empty trash': (c, ref) => confirmEmptyTrash(c, ref, 0, of: _work),
    'remove all remotes': (c, ref) => showRemoveAllRemotesDialog(c, ref),
    'duplicates': (c, _) => showDedupeDialog(
      c,
      client: _Twice(),
      remote: _work,
      fs: 'work:',
      label: 'work',
      basePath: '',
      onChanged: () async {},
    ),
    'delete a remote': (c, _) => askDeleteRemote(c, _cloud),
    'stop the photo backup': (c, _) =>
        confirmStopPhotoBackup(c, DeviceForm.phone),
    'remove encryption': (c, _) => showDecryptConfigDialog(c),
    'sync': (c, _) => showTransferOptionsDialog(
      c,
      isRunNow: true,
      fromLabel: 'work:Photos',
      toLabel: 'box:Photos',
    ),
    'transfer options': (c, _) => showTransferOptionsDialog(
      c,
      fromLabel: 'work:Photos',
      toLabel: 'box:Photos',
      isRunNow: true,
    ),
    'command': (c, _) => showDialog<void>(
      context: c,
      builder: (_) => const Dialog(child: ConsolePane(consoleId: 'c')),
    ),
  };
  dialogs['delete duplicates'] = dialogs['duplicates']!;

  /// What is pressed in the first dialog, in a large window, to get to the
  /// question this is about.
  Future<void> press(WidgetTester t, Finder what) async {
    await Scrollable.ensureVisible(t.element(what), alignment: .5);
    await t.pumpAndSettle();
    await t.tap(what);
    await t.pumpAndSettle();
  }

  final steps = <String, Future<void> Function(WidgetTester)>{
    'duplicates': (t) => press(t, find.text('Scan')),
    'delete duplicates': (t) async {
      await press(t, find.text('Scan'));
      await press(t, find.textContaining(RegExp(r'^Delete \d')));
    },
    'sync': (t) async {
      await press(t, find.text('Sync'));
      await press(t, find.widgetWithText(FilledButton, 'Run'));
    },
    'command': (t) async {
      await t.enterText(
        find.byType(TextField),
        'delete work:Photos/a-day-at-the-sea-with-everybody-and-the-dog',
      );
      await t.pump();
      await press(t, find.text('Run'));
    },
  };

  for (final MapEntry(key: name, value: open) in dialogs.entries) {
    for (final window in const [Size(320, 568), Size(568, 320)]) {
      testWidgets('$name: whole sentences on a small phone, '
          '${window.width > window.height ? 'on its side' : 'upright'}', (
        t,
      ) async {
        t.view
          ..physicalSize = steps[name] == null ? window : const Size(1200, 900)
          ..devicePixelRatio = 1;
        addTearDown(t.view.reset);
        late BuildContext context;
        late WidgetRef ref;
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              remotesProvider.overrideWith((_) async => const [_work]),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.light(),
              builder: (c, child) => MediaQuery(
                data: MediaQuery.of(
                  c,
                ).copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: Scaffold(
                body: Consumer(
                  builder: (c, r, _) {
                    context = c;
                    ref = r..watch(remotesProvider);
                    return const SizedBox.expand();
                  },
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        open(context, ref);
        await t.pumpAndSettle();
        await steps[name]?.call(t);
        t.view.physicalSize = window;
        await t.pumpAndSettle();
        await explorerShot(
          t,
          'dialog_${name.replaceAll(RegExp('[ -]'), '_')}_${window.width.toInt()}',
          whole: true,
        );
        expect(t.takeException(), isNull);

        final dialog = find.byWidgetPredicate(
          (w) => w is AlertDialog || w is Dialog,
        );
        expect(dialog, findsWidgets);
        for (final text
            in find
                .descendant(of: dialog.last, matching: find.byType(RichText))
                .evaluate()) {
          final drawn = text.renderObject! as RenderParagraph;
          expect(
            drawn.didExceedMaxLines,
            isFalse,
            reason: drawn.text.toPlainText(),
          );
          // Less height than the lines need cuts them without any sign.
          expect(
            drawn.size.height,
            greaterThanOrEqualTo(
              drawn.getMaxIntrinsicHeight(drawn.size.width) - .5,
            ),
            reason: drawn.text.toPlainText(),
          );
        }
        for (final e
            in find
                .descendant(
                  of: dialog.last,
                  matching: find.bySubtype<ButtonStyleButton>(),
                )
                .evaluate()) {
          final box = e.renderObject! as RenderBox;
          final at = box.localToGlobal(Offset.zero) & box.size;
          expect(
            (Offset.zero & window).contains(at.topLeft) &&
                (Offset.zero & window).contains(
                  at.bottomRight - const Offset(1, 1),
                ),
            isTrue,
            reason: '$at',
          );
        }
      });
    }
  }
}

SyncPreview previewOf(TransferMode mode) => SyncPreview(
  mode: mode,
  wouldCreate: const ['new.txt', 'newer.txt'],
  wouldOverwrite: const ['changed.txt'],
  wouldDelete: const ['gone.txt'],
  unchanged: 4,
  errors: const ['locked.txt'],
  overwritesRecoverable: true,
  someMayBeSkipped: false,
  maxDeleteFiles: null,
);
