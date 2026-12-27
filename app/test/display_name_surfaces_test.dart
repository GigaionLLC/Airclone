import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/ui/copy_conflict_dialog.dart';
import 'package:airclone/src/ui/file_op_dialogs.dart';
import 'package:airclone/src/ui/layouts/layout_spec.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

const _rawRemote = 'work\u200Bbox';
const _rawFolder = 'files\u202Dhere';
const _rawFile = 'bad\u202Efdp.exe';
const _shownFile = 'bad\u27E6U+202E\u27E7fdp.exe';
const _remote = Remote(name: _rawRemote, type: 'drive', fs: 'work:');
const _sizes = {
  DeviceForm.desktop: Size(1280, 800),
  DeviceForm.web: Size(1280, 800),
  DeviceForm.tablet: Size(1024, 900),
  DeviceForm.phone: Size(390, 800),
  DeviceForm.tv: Size(1280, 720),
};

class _Device extends DeviceFormController {
  _Device(this.form);
  final DeviceForm form;

  @override
  DeviceForm build() => form;
}

List<String> _visibleAndSpoken(WidgetTester t) => [
  for (final w in t.allWidgets)
    ...switch (w) {
      Text() => [?w.data, ?w.textSpan?.toPlainText(), ?w.semanticsLabel],
      RichText() => [w.text.toPlainText()],
      SelectableText() => [
        ?w.data,
        ?w.textSpan?.toPlainText(),
        ?w.semanticsLabel,
      ],
      Tooltip() => [?w.message, ?w.richMessage?.toPlainText()],
      Semantics() => [
        ?w.properties.label,
        ?w.properties.value,
        ?w.properties.hint,
      ],
      _ => const <String>[],
    },
];

void _expectSafe(WidgetTester t) {
  final text = _visibleAndSpoken(t);
  expect(
    text.where((s) => s.contains(RegExp(r'[\u200B\u202D\u202E]'))),
    isEmpty,
    reason: 'The visible or spoken name still contains a hidden control',
  );
}

void main() {
  for (final MapEntry(key: layout, value: spec) in layoutSpecs.entries) {
    final forms = spec.shell == null ? DeviceForm.values : spec.forms;
    for (final form in forms) {
      testWidgets(
        '${layout.name}/${form.name} marks hidden controls in names',
        (t) async {
          final prefs = <String, Object>{
            'layout_${form.name}': layout.name,
            'show_experimental_layouts': true,
            'mac_enter_hint_seen': true,
          };
          SharedPreferences.setMockInitialValues(prefs);
          final loaded = await loadLayoutPreferences();
          final client = ShellClient()
            ..folders = {
              '': [
                {
                  'Name': _rawFolder,
                  'Path': _rawFolder,
                  'IsDir': true,
                  'Size': -1,
                },
              ],
              _rawFolder: [
                {
                  'Name': _rawFile,
                  'Path': _rawFile,
                  'IsDir': false,
                  'Size': 43,
                },
              ],
            };
          final shell = await pumpShell(
            t,
            skin: layout.defaultSkin,
            size: _sizes[form]!,
            open: null,
            prefs: prefs,
            client: client,
            overrides: [
              layoutPreferencesProvider.overrideWithValue(loaded),
              deviceFormProvider.overrideWith(() => _Device(form)),
              remotesProvider.overrideWith((_) => const [_remote]),
            ],
          );
          _expectSafe(t);
          expect(_visibleAndSpoken(t).any((s) => s.contains('U+200B')), isTrue);

          await shell.pane(0).goTo(_remote, _rawFolder);
          await t.pumpAndSettle();
          _expectSafe(t);
          expect(_visibleAndSpoken(t).any((s) => s.contains('U+202E')), isTrue);
          expect(
            client
                .sent('operations/list')
                .any((p) => p['remote'] == _rawFolder),
            isTrue,
          );
        },
        variant: shellPlatform,
      );
    }
  }

  testWidgets('delete and replace questions show the full marked name', (
    t,
  ) async {
    late BuildContext context;
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(Skin.airclone, Brightness.light),
        home: Builder(
          builder: (ctx) {
            context = ctx;
            return const Scaffold();
          },
        ),
      ),
    );
    final file = RcloneFile.fromJson({
      'Name': _rawFile,
      'Path': _rawFile,
      'IsDir': false,
      'Size': 43,
    });
    final deletion = showDeleteConfirm(
      context,
      [file],
      place: 'work:$_rawFolder',
      sharedNames: const [],
    );
    await t.pumpAndSettle();
    expect(find.text('Delete "$_shownFile"?'), findsOneWidget);
    _expectSafe(t);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(await deletion, isFalse);

    final conflict = showCopyConflictDialog(
      context,
      collisions: const [_rawFile],
      total: 1,
      doing: 'Copying to work:$_rawFolder',
    );
    await t.pumpAndSettle();
    expect(find.text(_shownFile), findsOneWidget);
    _expectSafe(t);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    await conflict;
  });
}
