/// Where "Enclosing folder" goes from a place that is in the user's own folder.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_rig.dart';
import 'support/mac_touch_rig.dart';
import 'support/shell_harness.dart';

Remote _disk(String name, String fs) =>
    Remote(name: name, type: 'local', fs: fs, isLocal: true);

final _home = _disk('Home', 'C:/Users/me/');
final _documents = _disk('Documents', 'C:/Users/me/Documents/');
final _deep = _disk('Site', 'c:/users/ME/work/site/');
final _beside = _disk('Beside', 'C:/Users/meg/');
final _other = _disk('Other', 'E:/stuff/');

class _Places extends UserLocations {
  _Places(this.home);
  final bool home;

  @override
  List<LocalLocation> build() => [
    if (home) LocalLocation(remote: _home, kind: LocalKind.home),
    LocalLocation(remote: _documents, kind: LocalKind.documents),
    for (final r in [_deep, _beside, _other])
      LocalLocation(remote: r, kind: LocalKind.folder),
  ];
}

void main() {
  Future<Shell> pump(WidgetTester t, Remote open, {bool home = true}) =>
      pumpMac(
        t,
        open: open,
        overrides: [userLocationsProvider.overrideWith(() => _Places(home))],
      );

  Future<(Remote?, String)> up(WidgetTester t, Shell shell) async {
    AppCommands.up.call(shell.scope());
    await t.pumpAndSettle();
    return (shell.state(0).remote, shell.state(0).openFolder);
  }

  for (final view in [ViewMode.tree, ViewMode.grid, ViewMode.columns]) {
    testWidgets('${view.name}: from Documents to the home folder, and back', (
      t,
    ) async {
      final shell = await pump(t, _documents);
      shell.pane(0).setViewMode(view);
      await t.pumpAndSettle();
      expect(await up(t, shell), (_home, ''));
      // Delete is about nothing there.
      expect(shell.state(0).hasSelection, isFalse);
      shell.pane(0).back();
      await t.pumpAndSettle();
      expect(
        (shell.state(0).remote, shell.state(0).openFolder),
        (_documents, ''),
      );
      // Above the home folder there is the start page.
      await up(t, shell);
      expect(await up(t, shell), (null, ''));
    }, variant: shellPlatform);
  }

  testWidgets('inside Documents it goes up in Documents first', (t) async {
    final shell = await pump(t, _documents);
    await shell.pane(0).navigateTo('Photos');
    await t.pumpAndSettle();
    expect(await up(t, shell), (_documents, ''));
    expect(await up(t, shell), (_home, ''));
  }, variant: shellPlatform);

  testWidgets('a place further down goes to the folder it is in', (t) async {
    final shell = await pump(t, _deep);
    expect(await up(t, shell), (_home, 'work'));
  }, variant: shellPlatform);

  testWidgets('anything else goes to the start page', (t) async {
    for (final from in [_beside, _other, kDrive]) {
      final shell = await pump(t, from);
      expect(await up(t, shell), (null, ''), reason: from.name);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 10));
    }
    // The user took Home out of the places.
    final shell = await pump(t, _documents, home: false);
    expect(await up(t, shell), (null, ''));
  }, variant: shellPlatform);

  testWidgets('Windows Style goes to This PC, as ever', (t) async {
    final shell = await pump(t, _documents);
    await shell.use(AppLayout.explorer);
    expect(await up(t, shell), (null, ''));
  }, variant: shellPlatform);

  testWidgets('in a narrow window the way back has the name of where it goes', (
    t,
  ) async {
    final shell = await pumpMacTouch(
      t,
      open: _documents,
      overrides: [userLocationsProvider.overrideWith(() => _Places(true))],
    );
    await t.tap(find.bySemanticsLabel('Back to Home').hitTestable());
    await t.pumpAndSettle();
    expect(shell.state(0).remote, _home);
    expect(
      find.bySemanticsLabel('Back to Browse').hitTestable(),
      findsOneWidget,
    );
  }, variant: shellPlatform);
}
