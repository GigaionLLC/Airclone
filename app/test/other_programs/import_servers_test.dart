import 'dart:convert';

import 'package:airclone/src/state/config_io.dart';
import 'package:airclone/src/state/config_transfer_controller.dart';
import 'package:airclone/src/state/other_programs/found_programs.dart';
import 'package:airclone/src/state/other_programs/server_list.dart';
import 'package:airclone/src/ui/config_import_dialog.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/quick_rig.dart';

/// Keeps what would be written, instead of the backup and the config.
class _Transfer extends ConfigTransferController {
  _Transfer(super.ref);
  ConfigModel? written;
  List<String> names = const [];

  @override
  Future<MergeReport> applyMerge(
    ConfigModel incoming,
    List<ImportDecision> plan,
  ) async {
    written = incoming;
    names = [for (final d in plan) d.renamedTo ?? d.name];
    return MergeReport(created: names, replaced: const [], failed: const []);
  }
}

const _file = '''
<FileZilla3><Servers><Folder>Work
<Server><Host>ftp.example.com</Host><Protocol>0</Protocol><User>bo</User>
<Pass encoding="base64">TWFya2VyIVBhNTU=</Pass><Logontype>1</Logontype>
<Name>Old site</Name></Server></Folder>
<Server><Host>h.example.com</Host><Protocol>1</Protocol><User>anna</User>
<Logontype>2</Logontype><Name>photos</Name></Server>
<Server><Host>x.example.com</Host><Protocol>1</Protocol><User>anna</User>
<Logontype>2</Logontype><Name>Unwanted</Name></Server>
<Server><Host>d</Host><Protocol>14</Protocol><Name>My drive</Name></Server>
</Servers></FileZilla3>''';

void main() {
  late QuickEngine engine;
  late FakeChecks checks;
  late _Transfer transfer;

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(900, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    engine = QuickEngine();
    checks = FakeChecks();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...quickOverrides(engine, checks),
          foundProgramsProvider.overrideWith(
            (_) async => [
              readServerLists([utf8.encode(_file)])!,
            ],
          ),
          configTransferControllerProvider.overrideWith(
            (ref) => transfer = _Transfer(ref),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showConfigImportDialog(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('FileZilla on this computer'));
    await tester.pumpAndSettle();
  }

  testWidgets('shows what is missing, and imports what is ticked', (
    tester,
  ) async {
    await open(tester);
    expect(
      find.textContaining('The password is not in there'),
      findsNWidgets(2),
    );
    expect(find.textContaining('My drive: It needs'), findsOneWidget);
    expect(find.textContaining('Work'), findsOneWidget);
    // Servers of another program are no config to replace everything with.
    expect(find.text('Replace instead…'), findsNothing);

    await tester.tap(find.byType(Checkbox).at(2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    expect(transfer.names, ['Old site', 'photos-imported']);
    expect(transfer.written!['Old site'], {
      'type': 'ftp',
      'host': 'ftp.example.com',
      'port': '21',
      'user': 'bo',
      'pass': kObscured,
      'airclone_folder': 'Work',
      'explicit_tls': 'true',
    });
    expect('${transfer.written}', isNot(contains(kMarker)));
  });

  testWidgets('an FTP server that cannot encrypt is taken as it is', (
    tester,
  ) async {
    await open(tester);
    checks.encrypts = false;
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    expect(transfer.written!['Old site'], isNot(contains('explicit_tls')));
  });

  testWidgets('one that does not answer never gets an open password', (
    tester,
  ) async {
    await open(tester);
    checks.fails = StateError('gone');
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    expect(transfer.written!['Old site'], containsPair('explicit_tls', 'true'));
  });

  testWidgets('fits a phone', (tester) async {
    await open(tester, size: const Size(360, 640));
    expect(tester.takeException(), isNull);
  });

  testWidgets('nothing ticked, nothing to do', (tester) async {
    await open(tester);
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byType(Checkbox).at(i));
    }
    await tester.pumpAndSettle();
    final button = tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text('Import'),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );
    expect(button.onPressed, isNull);
  });
}
