/// Folders for the clouds of the side bar, kept in the rclone config.
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/cloud_folders.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/side_bar_order.dart';
import 'package:airclone/src/ui/layout_kit/cloud_folder_actions.dart';
import 'package:airclone/src/ui/layout_kit/cloud_tree.dart';
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/layout_kit/places.dart';
import 'package:airclone/src/ui/layout_kit/side_list.dart';
import 'package:airclone/src/ui/layout_kit/side_order.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/cloud_folders_rig.dart';
import 'support/shell_harness.dart';
import 'support/side_rig.dart';

const _styles = [
  ('Windows Style', Skin.windows, AppLayout.explorer),
  ('macOS Style', Skin.macos, AppLayout.mac),
  ('Linux Style', Skin.gnome, AppLayout.linux),
];

const _start = {
  'archive': '',
  'client-a': 'Work/Clients',
  'client-b': 'Work/Clients',
  'nas': 'Home',
  'zebra': '',
};
const _lines = [
  ...['[Home]', 'nas'],
  ...['[Work]', '[Work/Clients]', 'client-a', 'client-b'],
  ...['archive', 'zebra'],
];

KitPlace _place(String name, String folder) => KitPlace(
  kind: KitPlaceKind.remote,
  remote: Remote(name: name, type: 'sftp', fs: '$name:', folder: folder),
  label: name,
);

List<String> _names(List<CloudRow> rows) => [
  for (final r in rows) '${'  ' * r.depth}${r.name}',
];

class _Form extends DeviceFormController {
  _Form(this.form);
  final DeviceForm form;

  @override
  DeviceForm build() => form;
}

Future<(Shell, SideRig, FoldersClient)> _pump(
  WidgetTester t,
  Skin skin,
  AppLayout? layout, {
  Size size = const Size(1280, 900),
  DeviceForm form = DeviceForm.desktop,
  Remote? open,
}) async {
  final client = FoldersClient(_start);
  final shell = await pumpShell(
    t,
    skin: skin,
    size: size,
    open: open,
    client: client,
    prefs: {'show_experimental_layouts': true, 'mac_enter_hint_seen': true},
    overrides: [
      ...client.overrides,
      deviceFormProvider.overrideWith(() => _Form(form)),
    ],
  );
  if (layout != null) {
    await shell.container.read(savedLayoutsProvider.notifier).set(form, layout);
    await t.pumpAndSettle();
  }
  return (shell, SideRig(t, shell), client);
}

/// The row [label] in the menu that is open.
Future<void> _choose(WidgetTester t, String label) async {
  await t.tap(find.text(label).last);
  await t.pumpAndSettle();
}

Future<void> _menuOf(WidgetTester t, Finder row) async {
  await t.tapAt(
    t.getRect(row).centerLeft + const Offset(60, 0),
    buttons: kSecondaryButton,
  );
  await t.pumpAndSettle();
}

void main() {
  group('the line in the config', () {
    test('is read in one spelling', () {
      expect(cloudFolderFrom('Work/Clients'), 'Work/Clients');
      expect(cloudFolderFrom(' /Work // Clients/ '), 'Work/Clients');
      expect(cloudFolderFrom('a\nb\t/c'), 'a b/c');
      expect(cloudFolderFrom(null), '');
      expect(cloudFolderFrom(3), '');
      expect(cloudFolderFrom('/'), '');
      expect(cloudFolderFrom('a/' * 500).split('/').length, 12);
    });

    test('moves with a folder around it', () {
      expect(cloudFolderMoved('A/B/C', 'A/B', 'X'), 'X/C');
      expect(cloudFolderMoved('A/B', 'A/B', 'X/Y'), 'X/Y');
      expect(cloudFolderMoved('A/Bus', 'A/B', 'X'), 'A/Bus');
      expect(cloudFolderMoved('A/B', 'A', ''), 'B');
      expect(cloudFolderPath('A/B/C'), ['A', 'A/B', 'A/B/C']);
    });

    test('what cannot be read is no folder', () {
      expect(CloudFolders.fromJson('{'), const CloudFolders());
      expect(CloudFolders.fromJson('[]'), const CloudFolders());
      expect(
        CloudFolders.fromJson('{"made":["A/B",1,""],"folded":"no"}'),
        const CloudFolders(made: {'A/B'}),
      );
    });
  });

  group('the rows', () {
    final clouds = [
      _place('archive', ''),
      _place('client-a', 'Work/Clients'),
      _place('nas', 'Home'),
    ];

    test('begin with the folders, by name', () {
      expect(
        _names(
          cloudRowsOf(
            clouds,
            const CloudFolders(made: {'home office'}),
            const SideBarOrder(),
          ),
        ),
        [
          ...['Home', '  nas', 'home office'],
          ...['Work', '  Clients', '    client-a', 'archive'],
        ],
      );
    });

    test('leave out what is folded, and count it', () {
      final rows = cloudRowsOf(
        clouds,
        const CloudFolders(folded: {'Work'}),
        const SideBarOrder(),
      );
      expect(_names(rows), ['Home', '  nas', 'Work', 'archive']);
      expect(
        [for (final r in rows) r.says],
        [
          ...['1 cloud', 'Empty', '1 cloud', 'Empty'],
        ],
      );
      expect(rows[2].hides('@client-a:/deep'), isTrue);
      expect(rows[2].hides('@nas:'), isFalse);
      expect(rows[0].hides('@nas:'), isFalse);
    });

    test('without a folder are as they were', () {
      final flat = [_place('b', ''), _place('a', '')];
      final rows = cloudRowsOf(
        flat,
        const CloudFolders(),
        const SideBarOrder(),
      );
      final plain = placeRowsOf(SideBarList.clouds, flat);
      expect(_names(rows), ['b', 'a']);
      expect(
        [for (final r in rows) (r.above, r.below)],
        [for (final r in plain) (r.above, r.below)],
      );
    });
  });

  test('a folder cannot have every name', () {
    String? why(String name, {String inside = '', String? was}) =>
        whyNotCloudFolder(
          name,
          inside: inside,
          was: was,
          all: ['Work', 'Work/Clients'],
        );
    expect(why('Home'), isNull);
    expect(why('  '), isNotNull);
    expect(why('a/b'), contains('/'));
    expect(why('work'), contains('already'));
    expect(why('Clients'), isNull);
    expect(why('clients', inside: 'Work'), contains('already'));
    expect(why('work', was: 'Work'), isNull);
  });

  for (final (name, skin, layout) in _styles) {
    group(name, () {
      testWidgets('shows, folds and unfolds them', (t) async {
        final (shell, _, _) = await _pump(t, skin, layout);
        expect(cloudLines(t), _lines);
        // Further in, the deeper they are.
        double left(String text) => t.getTopLeft(find.text(text).first).dx;
        expect(left('Clients'), greaterThan(left('Work')));
        expect(left('client-a'), greaterThan(left('Clients')));
        await t.tap(folderRow('Work'));
        await t.pumpAndSettle();
        expect(cloudLines(t), [
          ...['[Home]', 'nas', '[Work]', 'archive', 'zebra'],
        ]);
        expect(shell.container.read(cloudFoldersProvider).folded, {'Work'});
        await t.tap(folderRow('Work'));
        await t.pumpAndSettle();
        expect(cloudLines(t), _lines);
      }, variant: shellPlatform);

      testWidgets('a cloud is dragged in, and out', (t) async {
        final (_, rig, client) = await _pump(t, skin, layout);
        final hand = await rig.grab(cloudRow('zebra'));
        await hand.moveTo(rig.at(folderRow('Home'), At.middle));
        await t.pump();
        expect(rig.state.says, 'Move to “Home”');
        await hand.up();
        await t.pumpAndSettle();
        expect(client.sent('config/update'), [
          {
            'name': 'zebra',
            'parameters': {'airclone_folder': 'Home'},
            'opt': {'nonInteractive': true, 'all': true, 'noObscure': true},
          },
        ]);
        expect(cloudLines(t).take(3), ['[Home]', 'nas', 'zebra']);
        // Between two others it goes to just that spot, and into their folder.
        await rig.drag(cloudRow('zebra'), cloudRow('client-b'), At.top);
        expect(client.written['zebra'], 'Work/Clients');
        expect(
          cloudLines(t),
          containsAllInOrder(['client-a', 'zebra', 'client-b', 'archive']),
        );
        await rig.drag(cloudRow('zebra'), cloudRow('archive'), At.bottom);
        expect(client.written.containsKey('zebra'), isFalse);
        expect(cloudLines(t), _lines);
      }, variant: shellPlatform);

      testWidgets('a folder is dragged with all it has', (t) async {
        final (shell, rig, client) = await _pump(t, skin, layout);
        await rig.drag(folderRow('Home'), folderRow('Work/Clients'), At.middle);
        expect(client.written['nas'], 'Work/Clients/Home');
        expect(cloudLines(t).first, '[Work]');
        // Not into itself.
        final before = {...client.written};
        await rig.drag(
          folderRow('Work'),
          folderRow('Work/Clients/Home'),
          At.middle,
        );
        expect(client.written, before);
        // Out again, with what is in it.
        await rig.drag(
          folderRow('Work/Clients'),
          cloudRow('archive'),
          At.bottom,
        );
        expect(client.written, {
          'client-a': 'Clients',
          'client-b': 'Clients',
          'nas': 'Clients/Home',
        });
        // The one it was in stays, until somebody removes it.
        expect(cloudLines(t), contains('[Work]'));
        expect(
          shell.container.read(cloudFoldersProvider).made,
          isNot(contains('Work/Clients')),
        );
      }, variant: shellPlatform);

      testWidgets('the menus do the same', (t) async {
        final (_, _, client) = await _pump(t, skin, layout);
        await _menuOf(t, folderRow('Work/Clients'));
        await _choose(t, 'Rename…');
        await t.enterText(find.byType(TextField).last, 'Customers');
        await t.testTextInput.receiveAction(TextInputAction.done);
        await t.pumpAndSettle();
        expect(client.written['client-a'], 'Work/Customers');
        expect(cloudLines(t), contains('[Work/Customers]'));

        await _menuOf(t, folderRow('Work'));
        await _choose(t, 'Remove the folder');
        expect(client.written['client-a'], 'Customers');
        expect(cloudLines(t), isNot(contains('[Work]')));

        await _menuOf(t, folderRow('Home'));
        await _choose(t, 'New folder inside…');
        await t.enterText(find.byType(TextField).last, 'Garage');
        await t.tap(find.text('Create'));
        await t.pumpAndSettle();
        expect(cloudLines(t), contains('[Home/Garage]'));
      }, variant: shellPlatform);

      testWidgets('what cannot be written goes back, and is said', (t) async {
        final (_, rig, client) = await _pump(t, skin, layout);
        client.readOnly = true;
        await rig.drag(cloudRow('zebra'), folderRow('Home'), At.middle);
        expect(cloudLines(t), _lines);
        expect(find.textContaining('could not be saved'), findsOneWidget);
      }, variant: shellPlatform);
    });
  }

  testWidgets('a folded folder is lit when what is open is in it', (t) async {
    for (final (_, skin, layout) in _styles) {
      final (_, _, _) = await _pump(
        t,
        skin,
        layout,
        open: const Remote(name: 'nas', type: 'sftp', fs: 'nas:'),
      );
      final handle = t.ensureSemantics();
      await t.tap(folderRow('Home'));
      await t.pumpAndSettle();
      expect(cloudLines(t), isNot(contains('nas')), reason: '$layout');
      handle.dispose();
      await t.pumpWidget(const SizedBox());
    }
  }, variant: shellPlatform);

  testWidgets('a cloud is moved from its menu, also into a new folder', (
    t,
  ) async {
    final (_, rig, client) = await _pump(t, Skin.windows, AppLayout.explorer);
    KitMenuItem into() => kitPlaceMoveRows(
      rig.state.ref,
      rig.state.widget.side,
      rig.clouds.firstWhere((p) => p.label == 'zebra'),
    ).whereType<KitMenuItem>().firstWhere((e) => e.label == 'Move to folder');
    List<KitMenuItem> rows() => [
      ...into().children!().whereType<KitMenuItem>(),
    ];
    expect(
      [for (final r in rows()) r.label],
      [
        ...['New folder…', 'No folder', 'Home', 'Work', 'Work › Clients'],
      ],
    );
    // It is in none now.
    expect(rows()[1].blocked, isNotNull);
    rows()[4].onSelected!();
    await t.pumpAndSettle();
    expect(client.written['zebra'], 'Work/Clients');
    rows()[0].onSelected!();
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'home');
    await t.tap(find.text('Create'));
    await t.pumpAndSettle();
    expect(find.textContaining('already a folder'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, 'Zoo');
    await t.tap(find.text('Create'));
    await t.pumpAndSettle();
    expect(client.written['zebra'], 'Zoo');
  }, variant: shellPlatform);

  testWidgets('the arrow keys fold them in Windows Style', (t) async {
    final (_, _, _) = await _pump(t, Skin.windows, AppLayout.explorer);
    await t.tap(folderRow('Home'));
    await t.pumpAndSettle();
    expect(cloudLines(t), isNot(contains('nas')));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(cloudLines(t), contains('nas'));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pumpAndSettle();
    expect(cloudLines(t), isNot(contains('nas')));
  }, variant: shellPlatform);

  for (final (name, skin, layout) in _styles) {
    if (layout == AppLayout.linux) continue;
    testWidgets('$name on a phone', (t) async {
      final (_, _, _) = await _pump(
        t,
        skin,
        layout,
        size: const Size(400, 1400),
        form: DeviceForm.phone,
      );
      expect(find.text('Clients'), findsOneWidget);
      expect(find.text('client-a'), findsOneWidget);
      expect(find.text('2 clouds'), findsWidgets);
      await t.tap(find.text('Work'));
      await t.pumpAndSettle();
      expect(find.text('client-a'), findsNothing);
      expect(find.text('nas'), findsOneWidget);
      await t.longPress(find.text('Home'));
      await t.pumpAndSettle();
      if (find.text('Remove the folder').evaluate().isEmpty) {
        // Some compact menus keep it behind the folder actions button.
        await t.tap(find.byTooltip('Folder actions').first);
        await t.pumpAndSettle();
      }
      await _choose(t, 'Remove the folder');
      expect(find.text('Home'), findsNothing);
      expect(find.text('nas'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  test('KitSideDrag knows a folder', () {
    expect((KitSideDrag()..folder = 'A').folder, 'A');
  });
}
