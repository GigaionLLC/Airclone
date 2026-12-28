import 'package:airclone/src/state/build_flavor.dart';
import 'package:airclone/src/ui/mobile_action_sheets.dart';
import 'package:airclone/src/ui/scan_from_desktop_sheet.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Which devices may offer a live QR scan, for importing a config by camera.
///
/// This used to be "is it a desktop?", on the reasoning that a computer has no
/// camera. A MacBook has one, and the camera plugin has a macOS implementation
/// to drive it (packages/camera_desktop_macos), so the rule is now about what can actually be reached rather
/// than about form factor.
///
/// The two exclusions are the interesting part, and both are easy to
/// re-introduce by accident: a television has no camera at all, and a Mac App
/// Store build would need a sandbox entitlement that has to be justified to App
/// Review and declared in the privacy label — a submission decision, not a code
/// one.
void main() {
  bool available({
    bool isAndroid = false,
    bool isIOS = false,
    bool isMacOS = false,
    bool isAndroidTv = false,
    bool macAppStore = false,
  }) => qrCameraScanAvailableFor(
    isAndroid: isAndroid,
    isIOS: isIOS,
    isMacOS: isMacOS,
    isAndroidTv: isAndroidTv,
    macAppStore: macAppStore,
  );

  test('phones can scan', () {
    expect(available(isAndroid: true), isTrue);
    expect(available(isIOS: true), isTrue);
  });

  test('a Mac can scan — it has a camera and an implementation', () {
    expect(available(isMacOS: true), isTrue);
  });

  test('a Mac App Store build does not, until the entitlement is decided', () {
    expect(available(isMacOS: true, macAppStore: true), isFalse);
  });

  test('Windows and Linux cannot — no scanner implementation exists', () {
    // Both fall through every branch: not a phone, not macOS.
    expect(available(), isFalse);
  });

  test('Android TV cannot, even though it is Android', () {
    expect(available(isAndroid: true, isAndroidTv: true), isFalse);
  });

  test('the TV exclusion wins over every other signal', () {
    expect(
      available(isAndroid: true, isIOS: true, isMacOS: true, isAndroidTv: true),
      isFalse,
      reason: 'a television has no camera whatever else is true of it',
    );
  });

  test('without a camera the hint names the file way, never a picture', () {
    final computer = qrCameraUnavailableText(web: false, tv: false);
    final tv = qrCameraUnavailableText(web: false, tv: true);
    final web = qrCameraUnavailableText(web: true, tv: false);
    for (final text in [computer, tv, web]) {
      expect(text, isNot(matches(RegExp('picture|image|photo|screenshot'))));
    }
    for (final text in [computer, tv]) {
      expect(text, contains('"Export File Config" on the other device'));
      expect(text, contains('use "Import File Config"'));
      expect(text, contains('"Export QR Config"'));
    }
    expect(computer, isNot(contains('TV')));
    expect(tv, contains('A TV needs a file manager app'));
    // A browser cannot import: the way there is the app on the computer.
    expect(web, contains('can\'t scan a QR or import a config file'));
    expect(
      web,
      contains('"Import File Config" in the Airclone app on the computer'),
    );
    expect(web, contains('"Export QR Config"'));
  });

  // A narrow desktop window and a phone's browser on the Web UI get the phone
  // layout, so its Cloud "+" must ask the same question as the other ways in.
  testWidgets('the phone layout\'s "+" opens no scanner on a computer', (
    t,
  ) async {
    t.view.physicalSize = const Size(600, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showMobileAddRemoteSheet(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.text('Import QR Config'));
    await t.pumpAndSettle();
    expect(find.text('QR import needs a camera'), findsOneWidget);
    expect(
      find.text(qrCameraUnavailableText(web: false, tv: false)),
      findsOneWidget,
    );
    expect(find.text('Scan the QR'), findsNothing);
  });
}
