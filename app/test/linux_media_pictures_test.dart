/// Pictures of Linux Style's photos-by-date view, with the fake clouds.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/media_gallery.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

const _shots = bool.fromEnvironment('shots');

void main() {
  for (final b in Brightness.values) {
    testWidgets('photos by date, ${b.name}', (t) async {
      if (_shots) await loadLinuxFonts();
      final shell = await pumpLinux(
        t,
        client: linuxSample(),
        brightness: b,
        textScale: _shots ? 1 : 0.5,
      );
      await shell.pane(0).navigateTo('Projects');
      shell.pane(0).setViewMode(ViewMode.media);
      await t.pumpAndSettle();
      expect(find.byType(MediaGallery), findsOneWidget);
      if (_shots) await linuxShot(t, 'media_${b.name}');
      expect(t.takeException(), isNull);
    }, variant: shellPlatform);
  }
}
