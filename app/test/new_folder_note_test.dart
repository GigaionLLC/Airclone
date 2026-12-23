/// What the user is told where the storage has no folders: one line, and nothing
/// to click.
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/bucket_folders.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/layout_kit/rename_field.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/mac_files.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

/// A bucket service. `Photos` is a bucket.
class _Bucket extends FilesClient implements ObjectUploader {
  _Bucket() {
    features = {'BucketBased': true, 'CanHaveEmptyDirectories': false};
  }
  final uploads = <String>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'config/get') return {'type': 's3'};
    return super.rpc(method, params);
  }

  @override
  Future<void> putObject(
    String fs,
    String remote,
    Stream<List<int>> bytes, {
    int? length,
  }) async {
    uploads.add(remote);
    final folder = remote.substring(0, remote.lastIndexOf('/'));
    folders!['Photos']!.add(file(folder, dir: true));
    folders![folder] = [file(remote, size: length!)];
  }
}

void main() {
  for (final layout in [AppLayout.explorer, AppLayout.mac, AppLayout.linux]) {
    testWidgets('${layout.name}: a folder in a bucket', (t) async {
      final client = _Bucket();
      final shell = await pumpMac(t, client: client);
      await shell.use(layout);
      await shell.pane(0).navigateTo('Photos');
      await t.pumpAndSettle();
      AppCommands.newFolder.call(shell.scope());
      await t.pumpAndSettle();
      if (layout == AppLayout.mac) {
        // Named in place, so it is said afterwards.
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.byType(KitRenameField), findsOneWidget);
        expect(client.uploads, ['Photos/untitled folder/.airclone']);
        expect(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.text(kFolderKeeperNote),
          ),
          findsOneWidget,
        );
        await shell.press(LogicalKeyboardKey.escape);
        return;
      }
      expect(find.text(kFolderKeeperNote), findsOneWidget);
      await t.enterText(find.byType(TextField).last, 'Trips');
      await t.tap(find.text('Create'));
      await t.pumpAndSettle();
      expect(client.uploads, ['Photos/Trips/.airclone']);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    }, variant: shellPlatform);

    testWidgets('${layout.name}: at the top it is a bucket', (t) async {
      final shell = await pumpMac(t, client: _Bucket());
      await shell.use(layout);
      AppCommands.newFolder.call(shell.scope());
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text(BucketFolders.bucketNote('bucket')), findsOneWidget);
      expect(find.text(kFolderKeeperNote), findsNothing);
    }, variant: shellPlatform);

    testWidgets('${layout.name}: nothing is said elsewhere', (t) async {
      final shell = await pumpMac(t, client: FilesClient());
      await shell.use(layout);
      await shell.pane(0).navigateTo('Photos');
      await t.pumpAndSettle();
      AppCommands.newFolder.call(shell.scope());
      await t.pumpAndSettle();
      expect(find.textContaining('.airclone'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      await shell.press(LogicalKeyboardKey.escape);
    }, variant: shellPlatform);
  }
}
