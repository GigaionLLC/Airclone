import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What Linux software centres show about Airclone comes from the MetaInfo
/// file. It stood at 0.8.1 until 1.4.0, because nothing noticed.
void main() {
  const file = 'linux/packaging/com.gigaionllc.airclone.metainfo.xml';

  // Run from app/. A context without the Linux tree has nothing to check.
  final checkedOut = File(file).existsSync();

  test('the newest release in the MetaInfo is the version of the app', () {
    if (!checkedOut) return;
    final version = RegExp(
      r'^version:\s*([0-9.]+)',
      multiLine: true,
    ).firstMatch(File('pubspec.yaml').readAsStringSync())!.group(1);
    final newest = RegExp(
      r'<release version="([^"]+)"',
    ).firstMatch(File(file).readAsStringSync())?.group(1);
    expect(
      newest,
      version,
      reason: 'add a <release> with the date of the release and a short text',
    );
  });

  test('the summary fits where software centres show it', () {
    if (!checkedOut) return;
    final summary = RegExp(
      r'<summary>([^<]+)</summary>',
    ).firstMatch(File(file).readAsStringSync())!.group(1)!;
    expect(summary.length, lessThanOrEqualTo(35));
    expect(summary, isNot(endsWith('.')));
  });

  test('the pictures are there and their addresses never change', () {
    if (!checkedOut) return;
    final pictures = RegExp(
      r'<image [^>]*>([^<]+)</image>',
    ).allMatches(File(file).readAsStringSync()).map((m) => m.group(1)!);
    expect(pictures, isNotEmpty, reason: 'Flathub refuses an app without them');
    for (final address in pictures) {
      final path = RegExp(
        r'^https://raw\.githubusercontent\.com/GigaionLLC/Airclone/'
        r'[0-9a-f]{40}/(docs/screenshots/flathub/[\w-]+\.png)$',
      ).firstMatch(address)?.group(1);
      expect(path, isNotNull, reason: '$address must name a commit');
      expect(File('../$path').existsSync(), isTrue, reason: '$path is missing');
    }
  });

  test('the window is called Airclone, not by the name of the program', () {
    if (!checkedOut) return;
    final runner = File('linux/runner/my_application.cc').readAsStringSync();
    expect(
      runner,
      contains('gtk_header_bar_set_title(header_bar, "Airclone")'),
    );
    expect(runner, contains('gtk_window_set_title(window, "Airclone")'));
  });
}
