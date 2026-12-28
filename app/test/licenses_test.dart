import 'package:airclone/src/state/app_info.dart';
import 'package:airclone/src/ui/licenses.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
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
    // The list is lazy: the scanner's libraries come last in it.
    final entries = await t.runAsync(() => LicenseRegistry.licenses.toList());
    final names = entries!.expand((e) => e.packages);
    expect(names, containsAll(['zxing-cpp', 'zint and zueci', 'stb_image']));
    await t.tap(find.text('rclone'));
    await t.pumpAndSettle();
    expect(find.textContaining('Nick Craig-Wood'), findsOneWidget);
  });
}
