/// What the file managers of Mac and Linux have on their left side.
library;

import 'package:airclone/src/native/explorer_places.dart';
import 'package:airclone/src/native/file_manager_places.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/explorer_places.dart';
import 'package:airclone/src/state/layout_options.dart';
import 'package:airclone/src/ui/layout_kit/places.dart';
import 'package:airclone/src/ui/layout_kit/side_list.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/shell_harness.dart';

void main() {
  test('the bookmarks that Files, Nemo and Thunar share', () {
    expect(
      gtkBookmarks(
        'file:///home/me/My%20Music Tunes and more\n'
        'file:///srv/data\n'
        'sftp://nas/share A server\n'
        'file:///bad%zz\n'
        '\n'
        'file:///home/me/caf%C3%A9\r\n',
      ),
      [
        (name: 'Tunes and more', path: '/home/me/My Music', program: null),
        (name: 'data', path: '/srv/data', program: null),
        (name: 'café', path: '/home/me/café', program: null),
      ],
    );
  });

  test('the places that were added to Dolphin', () {
    expect(
      dolphinPlaces('''
<?xml version="1.0"?><xbel>
 <bookmark href="file:///home/me"><title>Home</title><info><metadata owner="http://www.kde.org"><isSystemItem>true</isSystemItem></metadata></info></bookmark>
 <bookmark href="file:///home/me/R%26D"><title>R &amp; D</title><info><metadata><ID>1/2</ID></metadata></info></bookmark>
 <bookmark href="remote:/"><title>Network</title></bookmark>
 <bookmark href="file:///old"><title>Old</title><info><metadata><IsHidden>true</IsHidden></metadata></info></bookmark>
 <bookmark href="file:///srv/films"><title></title></bookmark>
</xbel>'''),
      [
        (name: 'R & D', path: '/home/me/R&D', program: null),
        (name: 'films', path: '/srv/films', program: null),
      ],
    );
    expect(dolphinPlaces('not xml <bookmark'), isEmpty);
  });

  test('the cloud folders of a Mac', () {
    const at = '/Users/me/Library/CloudStorage';
    expect(
      macCloudFolders(at, [
        'ProtonDrive-me@example.com-folder',
        '.hidden',
        'OneDrive-Personal',
        'GoogleDrive-me@example.com',
        'OneDrive-Example Company',
        'Dropbox',
      ]),
      [
        (name: 'Dropbox', path: '$at/Dropbox', program: 'Dropbox'),
        (
          name: 'Google Drive',
          path: '$at/GoogleDrive-me@example.com',
          program: 'Google Drive',
        ),
        (
          name: 'OneDrive - Example Company',
          path: '$at/OneDrive-Example Company',
          program: 'OneDrive',
        ),
        (
          name: 'OneDrive - Personal',
          path: '$at/OneDrive-Personal',
          program: 'OneDrive',
        ),
        (
          name: 'Proton Drive',
          path: '$at/ProtonDrive-me@example.com-folder',
          program: 'Proton Drive',
        ),
      ],
    );
  });

  test('become places with the logo of their service', () {
    final all = explorerLocations([
      (name: 'Google Drive', path: '/c/G', program: 'Google Drive'),
      (name: 'Documents', path: '/Users/me/Documents', program: null),
    ], homeFolders('/Users/me'));
    expect(
      [for (final l in all) (l.remote.fs, l.kind.name)],
      [('/c/G/', 'folder'), ('/Users/me/Documents/', 'documents')],
    );
    expect(all.first.remote.service, 'googledrive');
  });

  const List<ExplorerFolder> folders = [
    (name: 'Tunes', path: '/home/me/Tunes', program: null),
    (name: 'Google Drive', path: '/home/me/G', program: 'Google Drive'),
    // Pinned as well, as Explorer allows.
    (name: 'G again', path: '/home/me/G', program: null),
  ];
  Finder row(String label) =>
      find.byWidgetPredicate((w) => w is KitSideRow && w.place?.label == label);
  for (final (name, skin, layout) in const [
    ('macOS Style', Skin.macos, AppLayout.mac),
    ('Linux Style', Skin.gnome, AppLayout.linux),
    ('Airclone Style', Skin.airclone, null),
  ]) {
    testWidgets('$name shows them, and hides them', (t) async {
      final shell = await pumpShell(
        t,
        skin: skin,
        size: const Size(1280, 900),
        prefs: {'show_experimental_layouts': true, 'mac_enter_hint_seen': true},
        overrides: [
          explorerPlacesReaderProvider.overrideWithValue(
            () async => (folders, const <String, String>{}),
          ),
        ],
      );
      if (layout != null) {
        await shell.container
            .read(savedLayoutsProvider.notifier)
            .set(DeviceForm.desktop, layout);
        await t.pumpAndSettle();
      }
      expect(row('Tunes'), findsOneWidget);
      expect(row('Google Drive'), findsOneWidget);
      expect(row('G again'), findsNothing);
      await t.tap(find.text('Tunes'));
      await t.pumpAndSettle();
      expect(shell.state(0).remote?.fs, '/home/me/Tunes/');
      // The menu of one of them hides the group.
      await t.tapAt(
        t.getCenter(find.text('Tunes').first),
        buttons: kSecondaryButton,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Hide “$explorerPlacesName”'));
      await t.pumpAndSettle();
      expect(row('Google Drive'), findsNothing);
      expect(
        shell.container.read(layoutOptionsProvider).explorerPlaces,
        isFalse,
      );
      expect(shell.container.read(explorerSidePlacesProvider), isEmpty);
    }, variant: shellPlatform);
  }
}
