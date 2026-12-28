import 'package:airclone/src/state/app_info.dart';
import 'package:airclone/src/ui/licenses.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the page names Airclone, the engine and the player', (t) async {
    LicenseRegistry.reset();
    registerAppLicenses();
    await t.pumpWidget(
      ProviderScope(
        overrides: [appVersionProvider.overrideWith((_) async => '9.8.7')],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => openLicenses(context, ref),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('Airclone'), findsWidgets);
    expect(find.text('9.8.7'), findsOneWidget);
    expect(find.text(kAppLegalese), findsOneWidget);
    expect(find.text('mpv and FFmpeg'), findsOneWidget);
    expect(find.text('Logos of cloud services'), findsOneWidget);
    await t.tap(find.text('rclone'));
    await t.pumpAndSettle();
    expect(find.textContaining('Nick Craig-Wood'), findsOneWidget);
  });

  // Apart from the page: they are read from the app's assets, in real time.
  test('the scanner\'s C and C++ libraries are listed, with texts', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // A text the page above loaded would be a future of its fake clock.
    rootBundle.clear();
    LicenseRegistry.reset();
    registerAppLicenses();
    final entries = await LicenseRegistry.licenses.toList();
    String textOf(String name) => entries
        .singleWhere((e) => e.packages.contains(name))
        .paragraphs
        .map((p) => p.text)
        .join('\n');
    expect(textOf('zxing-cpp'), contains('Apache License'));
    expect(textOf('zint and zueci'), contains('Robin Stuart'));
    expect(textOf('zint and zueci'), contains('Redistribution and use'));
    expect(textOf('stb_image'), contains('Sean Barrett'));
  });
}
