/// Settings on a phone whose text is set to its largest: nothing runs over the
/// edge. Measured with the letters of a real phone.
library;

import 'dart:io';

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/mac_touch_rig.dart' show FakeDevice;
import 'support/shell_harness.dart';

Future<void> _roboto() async {
  final fonts = File(
    Platform.resolvedExecutable,
  ).parent.parent.parent.uri.resolve('material_fonts/');
  final file = Directory.fromUri(fonts).listSync().whereType<File>().firstWhere(
    (f) => f.path.toLowerCase().endsWith('roboto-regular.ttf'),
  );
  final bytes = ByteData.sublistView(file.readAsBytesSync());
  // What each style asks for first; a phone has none of them and takes its own.
  for (final family in [
    'Roboto',
    'Segoe UI',
    'Segoe UI Variable Text',
    'SF Pro Text',
    'Adwaita Sans',
    'Inter',
  ]) {
    await (FontLoader(family)..addFont(Future.value(bytes))).load();
  }
}

void main() {
  setUpAll(_roboto);

  for (final style in AppLayout.values) {
    for (final (size, text) in [
      (const Size(360, 800), 2.0),
      (const Size(320, 640), 2.0),
    ]) {
      testWidgets(
        '${style.name}: Settings at ${size.width.round()} with text x $text',
        (t) async {
          final said = <String>{};
          final before = FlutterError.onError;
          FlutterError.onError = (d) {
            final words = d.toString();
            if (!words.contains('overflowed')) return before?.call(d);
            final where = RegExp(
              r'(\w+\.dart):(\d+)',
            ).allMatches(words).map((m) => m[0]).toSet();
            said.add('${d.exceptionAsString().split('\n').first} $where');
          };
          addTearDown(() => FlutterError.onError = before);
          await pumpShell(
            t,
            size: size,
            textScale: text,
            open: null,
            prefs: {
              'show_experimental_layouts': true,
              'layout_phone': style.name,
            },
            overrides: [
              deviceFormProvider.overrideWith(
                () => FakeDevice(DeviceForm.phone),
              ),
            ],
          );
          final nav = Navigator.of(t.element(find.byType(Scaffold).first));
          nav.push(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(
                body: SingleChildScrollView(
                  child: SettingsContent(embedded: true),
                ),
              ),
            ),
          );
          await t.pump();
          await t.pump(const Duration(seconds: 1));
          expect(find.byType(SettingsContent), findsOneWidget);
          final list = find
              .descendant(
                of: find.byType(SettingsContent),
                matching: find.byType(Scrollable),
              )
              .first;
          for (var i = 0; i < 80; i++) {
            final p = t.state<ScrollableState>(list).position;
            if (p.pixels >= p.maxScrollExtent) break;
            p.jumpTo((p.pixels + 400).clamp(0, p.maxScrollExtent));
            await t.pump(const Duration(milliseconds: 50));
          }
          FlutterError.onError = before;
          expect(said, isEmpty);
          // A word is not broken in two for want of room.
          for (final word in ['System', 'Unlimited', 'Concurrent transfers']) {
            final line = find.text(word, skipOffstage: false).first;
            expect(
              t.getSize(line).height,
              lessThan(16 * text * 1.6 * word.split(' ').length),
              reason: word,
            );
          }
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 1));
        },
        variant: const TargetPlatformVariant({TargetPlatform.android}),
      );
    }
  }
}
