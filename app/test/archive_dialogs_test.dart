import 'package:airclone/src/ui/archive_dialogs.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> open(
    WidgetTester t,
    Future<Object?> Function(BuildContext) show,
    ValueChanged<Object?> onDone,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(Skin.airclone, Brightness.light),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => onDone(await show(context)),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
  }

  // A folder of this computer has a colon in its path on Windows only.
  for (final (into, ok) in [
    ('/home/me/Papers', true),
    ('C:/Users/me/Papers', true),
    ('work:Papers', true),
    ('Papers', false),
    ('', false),
  ]) {
    testWidgets('where an archive goes: "$into"', (t) async {
      Object? made;
      await open(
        t,
        (c) => showCompressDialog(
          c,
          initialDest: into.isEmpty ? '' : '$into.zip',
          what: 'Two items',
          singleSource: false,
        ),
        (v) => made = v,
      );
      await t.tap(find.widgetWithText(FilledButton, 'Compress'));
      await t.pumpAndSettle();
      expect((made as CompressChoice?)?.dest, ok ? '$into.zip' : null);

      await t.pumpWidget(const SizedBox());
      Object? out;
      await open(
        t,
        (c) => showExtractToDialog(c, initialDest: into, what: 'One archive'),
        (v) => out = v,
      );
      await t.tap(find.widgetWithText(FilledButton, 'Extract'));
      await t.pumpAndSettle();
      expect(out, ok ? into : null);
    });
  }
}
