/// A pasted path in quotes and `~`, wherever a path can be typed. What is made
/// of the text itself is tested in linux_path_test.dart.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_row_address.dart';
import 'package:airclone/src/ui/mac/mac_path_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

const _home = Remote(
  name: 'Home',
  type: 'local',
  fs: 'C:/Users/me/',
  isLocal: true,
);
const _disk = Remote(
  name: 'Disk (C:)',
  type: 'local',
  fs: 'C:/',
  isLocal: true,
);

class _Locations extends UserLocations {
  @override
  List<LocalLocation> build() => const [
    LocalLocation(remote: _home, kind: LocalKind.home),
  ];
}

final _places = <Override>[
  userLocationsProvider.overrideWith(_Locations.new),
  drivesProvider.overrideWithValue(const [
    LocalLocation(remote: _disk, kind: LocalKind.drive),
  ]),
];

Map<String, dynamic> _folder(String path) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': true,
  'Size': -1,
};

/// Remotes with a folder that is called like the start page.
ShellClient _client() => ShellClient()
  ..folders = {
    '': [_folder('Photos'), _folder('This PC')],
    'Photos': [_folder('Photos/Old')],
  };

void main() {
  /// Types into the field inside [bar] after [ask] has opened it.
  Future<void> try_(
    WidgetTester t,
    Shell shell,
    Type bar, {
    required Future<void> Function() ask,
  }) async {
    final field = find.descendant(
      of: find.byType(bar),
      matching: find.byType(EditableText),
    );
    Future<void> type(String text) async {
      await ask();
      await t.pumpAndSettle();
      await t.enterText(field, text);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
    }

    (String?, String) at() => (shell.state(0).remote?.fs, shell.state(0).path);

    await type(r'"C:\Tools\My files"');
    expect(at(), ('C:/', 'Tools/My files'));
    await type('~/Documents');
    // On its own disk already, so it stays there.
    expect(at(), ('C:/', 'Users/me/Documents'));
    await shell.pane(0).goTo(kDrive, 'Photos');
    await t.pumpAndSettle();
    await type('~');
    expect(at(), ('C:/Users/me/', ''));
    await shell.pane(0).goTo(kDrive, 'Photos');
    await t.pumpAndSettle();
    // Refused as before, with the reason; so is a folder above in quotes.
    for (final above in ['../x', r'"C:\Tools\..\Users"', '~/../x']) {
      await type(above);
      expect(
        find.textContaining('without "." or ".."'),
        findsOneWidget,
        reason: above,
      );
      expect(at(), ('work:', 'Photos'), reason: above);
      await shell.press(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
    }
    // A name in a remote may have quotes.
    await type('"C" and D');
    expect(at(), ('work:', '"C" and D'));
    // A name of the start page leads there from anywhere, and from there the
    // rest is read as before.
    await type('This Mac');
    expect(at(), (null, ''));
    await type(r'"C:\Tools"');
    expect(at(), ('C:/', 'Tools'));
    await type('This PC');
    expect(at(), (null, ''));
    await type('~');
    expect(at(), ('C:/Users/me/', ''));
    // Unless a folder is known to be called that where it is typed.
    await shell.pane(0).goTo(kDrive, '');
    await t.pumpAndSettle();
    await type('This PC');
    expect(at(), ('work:', 'This PC'));
  }

  testWidgets('in the address bar of Windows Style', (t) async {
    final shell = await pumpShell(
      t,
      prefs: {'show_experimental_layouts': true},
      client: _client(),
      overrides: _places,
    );
    await shell.use(AppLayout.explorer);
    await try_(
      t,
      shell,
      ExplorerAddressBar,
      ask: () => shell.press(LogicalKeyboardKey.keyL, ctrl: true),
    );
  }, variant: shellPlatform);

  testWidgets('in the path bar of macOS Style', (t) async {
    final shell = await pumpMac(t, client: _client(), overrides: _places);
    await try_(
      t,
      shell,
      MacPathBar,
      ask: () => shell.press(LogicalKeyboardKey.keyL, ctrl: true),
    );
  }, variant: shellPlatform);

  testWidgets('in the window Go to folder', (t) async {
    final shell = await pumpShell(
      t,
      prefs: {'show_experimental_layouts': true},
      client: _client(),
      overrides: _places,
    );
    await shell.use(AppLayout.explorer);
    await try_(
      t,
      shell,
      AlertDialog,
      ask: () async {
        AppCommands.goToFolder.call(shell.scope());
      },
    );
  }, variant: shellPlatform);
}
