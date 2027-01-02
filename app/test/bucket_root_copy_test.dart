/// "Copy to…" / "Move to…" at the top of a storage that keeps only buckets:
/// there is nowhere for a file to go until a bucket is chosen.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/bookmarks_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/destination_picker.dart';
import 'package:airclone/src/ui/commands/command_menus.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_sheet.dart';
import 'package:airclone/src/ui/explorer/explorer_menu_commands.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/layout_kit/menu.dart';
import 'package:airclone/src/ui/linux/linux_menus.dart';
import 'package:airclone/src/ui/linux/linux_sheets.dart';
import 'package:airclone/src/ui/mac/mac_compact_sheet.dart';
import 'package:airclone/src/ui/mac/mac_menus.dart';
import 'package:airclone/src/ui/mac/mac_touch_select.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_rig.dart';
import 'support/mac_files.dart';
import 'support/mac_rig.dart';
import 'support/mac_touch_rig.dart';
import 'support/shell_harness.dart';

const _s3 = Remote(name: 'cloud', type: 's3', fs: 'cloud:');
const _blob = Remote(name: 'blob', type: 'azureblob', fs: 'blob:');
const _alias = Remote(name: 'aliased', type: 'alias', fs: 'aliased:');
const _remotes = <Remote>[kBox, kDrive, _s3, _blob, _alias];
const _reason = 'Choose a bucket first.';

/// An engine that tells bucket storage from a storage whose top can take files.
class _RootsClient extends FilesClient {
  _RootsClient() {
    folders = {
      '': [
        file('alpha.txt'),
        file('Photos', dir: true),
        file('bucket', dir: true),
      ],
      'Photos': [file('Photos/one.txt')],
      'bucket': [file('bucket/inside.txt')],
    };
  }

  static const _features = <String, Map<String, bool>>{
    'cloud:': {'BucketBased': true, 'CanHaveEmptyDirectories': false},
    'blob:': {'BucketBased': true, 'CanHaveEmptyDirectories': false},
    'aliased:': {'BucketBased': true, 'CanHaveEmptyDirectories': false},
    'work:': {'BucketBased': false, 'CanHaveEmptyDirectories': true},
    'box:': {'BucketBased': false, 'CanHaveEmptyDirectories': true},
  };

  static const _configs = <String, Map<String, dynamic>>{
    'cloud': {'type': 's3'},
    'blob': {'type': 'azureblob'},
    'aliased': {'type': 'alias', 'remote': 'cloud:bucket/top'},
    'work': {'type': 'drive'},
    'box': {'type': 'dropbox'},
  };

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    if (method == 'operations/fsinfo') {
      if (_features[p['fs']] case final f?) {
        calls.add((method, p));
        return {'Features': f};
      }
    }
    if (method == 'config/get') {
      if (_configs[p['name']] case final c?) {
        calls.add((method, p));
        return c;
      }
    }
    return super.rpc(method, params);
  }
}

class _Form extends DeviceFormController {
  _Form(this.form);
  final DeviceForm form;

  @override
  DeviceForm build() => form;
}

class _Ready extends EngineController {
  _Ready(this.client);
  final _RootsClient client;

  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: client);
}

CommandScope _scopeOf(Shell shell, {int? pane}) {
  final element = shell.tester.element(find.byType(HomeScreen));
  return CommandScope(element, element as WidgetRef, pane: pane);
}

Future<Shell> _pumpExplorer(
  WidgetTester t,
  _RootsClient client, {
  required DeviceForm form,
}) async {
  final shell = await pumpShell(
    t,
    open: kBox,
    size: form == DeviceForm.phone
        ? const Size(360, 800)
        : const Size(1280, 800),
    client: client,
    prefs: {
      'show_experimental_layouts': true,
      'layout_${form.name}': AppLayout.explorer.name,
    },
    overrides: [
      remotesProvider.overrideWith((_) => _remotes),
      if (form != DeviceForm.desktop)
        deviceFormProvider.overrideWith(() => _Form(form)),
    ],
  );
  await shell.container
      .read(savedLayoutsProvider.notifier)
      .set(form, AppLayout.explorer);
  await t.pumpAndSettle();
  return shell;
}

Future<Shell> _pumpMacPhone(WidgetTester t, _RootsClient client) async {
  final shell = await pumpMacTouch(
    t,
    open: kBox,
    client: client,
    overrides: [remotesProvider.overrideWith((_) => _remotes)],
  );
  await t.pumpAndSettle();
  return shell;
}

Future<Shell> _pumpLinuxPhone(WidgetTester t, _RootsClient client) async {
  final shell = await pumpLinux(
    t,
    size: const Size(360, 720),
    device: DeviceForm.phone,
    open: kBox,
    client: client,
    overrides: [remotesProvider.overrideWith((_) => _remotes)],
  );
  await t.pumpAndSettle();
  return shell;
}

List<AppCommand> _destinations(CommandScope s, {required bool move}) => [
  for (final group
      in (move ? AppCommands.moveTo : AppCommands.copyTo).children!(s))
    ...group,
];

AppCommand _dest(CommandScope s, String id, {bool move = false}) =>
    _destinations(s, move: move).firstWhere((c) => c.id == id);

KitMenuItem _row(List<KitMenuEntry> rows, String label) =>
    rows.whereType<KitMenuItem>().firstWhere((r) => r.label == label);

class _EmptyLocations extends UserLocations {
  @override
  List<LocalLocation> build() => const [];
}

Future<void> _back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
}

void main() {
  setUpAll(loadMacFonts);

  testWidgets('bucket roots are blocked in Copy to and Move to, other roots '
      'and bucket contents are not', (t) async {
    final shell = await pumpShell(
      t,
      open: kBox,
      client: _RootsClient(),
      overrides: [remotesProvider.overrideWith((_) => _remotes)],
    );
    shell.pane(0).toggleSelect('alpha.txt');
    await t.pumpAndSettle();
    expect(shell.state(0).remote, kBox);
    shell.container
        .read(bookmarksProvider.notifier)
        .add(
          const Bookmark(
            name: 'cloud',
            type: 's3',
            fs: 'cloud:',
            path: 'bucket',
          ),
        );
    await t.pumpAndSettle();
    final s = _scopeOf(shell);

    for (final move in [false, true]) {
      for (final blocked in ['copyTo:cloud:', 'copyTo:blob:']) {
        final id = move ? blocked.replaceFirst('copyTo', 'moveTo') : blocked;
        final c = _dest(s, id, move: move);
        expect(c.blocked(s), _reason, reason: id);
        expect(c.applies(s), isTrue);
      }
      for (final allowed in [
        'copyTo:work:',
        'copyTo:aliased:',
        'copyTo:cloud:bucket',
      ]) {
        final id = move ? allowed.replaceFirst('copyTo', 'moveTo') : allowed;
        expect(
          _dest(s, id, move: move).blocked(s),
          isNull,
          reason: '$id can take files',
        );
      }
    }
  });

  testWidgets('destination picker: Select this folder is off at a bucket root '
      'and on in a bucket', (t) async {
    final client = _RootsClient();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          engineControllerProvider.overrideWith(() => _Ready(client)),
          remotesProvider.overrideWith((_) async => const [_s3]),
          drivesProvider.overrideWithValue(const []),
          userLocationsProvider.overrideWith(_EmptyLocations.new),
          foldersNeedGrantProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    showDestinationPicker(context, startInRemote: _s3),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('bucket'), findsOneWidget);
    final select = find.widgetWithText(FilledButton, 'Select this folder');
    expect(t.widget<FilledButton>(select).onPressed, isNull);
    expect(find.text(_reason), findsOneWidget);
    await t.tap(find.text('bucket'));
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(select).onPressed, isNotNull);
    expect(find.text(_reason), findsNothing);
  });

  testWidgets('split view: copy and move to the other side are blocked when '
      'the other side is a bucket root', (t) async {
    final shell = await pumpShell(
      t,
      client: _RootsClient(),
      dual: true,
      overrides: [remotesProvider.overrideWith((_) => _remotes)],
    );
    await shell.pane(0).open(kDrive, path: 'Photos');
    await t.pumpAndSettle();
    shell.pane(0).toggleSelect('one.txt');
    await t.pumpAndSettle();
    expect(shell.state(0).selectedEntries.single.name, 'one.txt');

    Future<void> other(Remote r, String path) async {
      await shell.pane(1).open(r, path: path);
      await t.pumpAndSettle();
    }

    await other(_s3, '');
    for (final c in [AppCommands.copyToOther, AppCommands.moveToOther]) {
      expect(c.blocked(_scopeOf(shell, pane: 0)), _reason, reason: c.id);
    }

    await other(_s3, 'bucket');
    for (final c in [AppCommands.copyToOther, AppCommands.moveToOther]) {
      expect(c.blocked(_scopeOf(shell, pane: 0)), isNull, reason: c.id);
    }

    await other(_alias, '');
    for (final c in [AppCommands.copyToOther, AppCommands.moveToOther]) {
      expect(
        c.blocked(_scopeOf(shell, pane: 0)),
        isNull,
        reason: '${c.id}: alias',
      );
    }

    await other(kBox, '');
    for (final c in [AppCommands.copyToOther, AppCommands.moveToOther]) {
      expect(
        c.blocked(_scopeOf(shell, pane: 0)),
        isNull,
        reason: '${c.id}: box',
      );
    }
  });

  testWidgets('Windows Style desktop menu: the bucket root says why', (
    t,
  ) async {
    final shell = await _pumpExplorer(
      t,
      _RootsClient(),
      form: DeviceForm.desktop,
    );
    shell.pane(0).toggleSelect('alpha.txt');
    await t.pumpAndSettle();
    final rows = explorerMenuRows(_scopeOf(shell), CommandMenus.item);
    final transfer = _row(rows, 'Transfer').children!();
    for (final label in ['Copy to…', 'Move to…']) {
      final menu = _row(transfer, label).children!();
      expect(_row(menu, 'cloud').blocked, _reason, reason: label);
      expect(_row(menu, 'cloud').enabled, isFalse);
      expect(_row(menu, 'blob').blocked, _reason, reason: label);
      for (final allowed in ['work', 'aliased']) {
        expect(
          _row(menu, allowed).blocked,
          isNull,
          reason: '$label > $allowed',
        );
      }
    }
  });

  testWidgets('macOS Style desktop menu: the bucket root says why', (t) async {
    final shell = await pumpMac(
      t,
      open: kBox,
      client: _RootsClient(),
      overrides: [remotesProvider.overrideWith((_) => _remotes)],
    );
    shell.pane(0).toggleSelect('alpha.txt');
    await t.pumpAndSettle();
    final item = macMenuRows(_scopeOf(shell), macMenuGroups(MacMenu.item));
    final more = _row(item, 'More').children!();
    final transfer = _row(more, 'Transfer').children!();
    for (final label in ['Copy to…', 'Move to…']) {
      final menu = _row(transfer, label).children!();
      expect(_row(menu, 'cloud').blocked, _reason, reason: label);
      expect(_row(menu, 'cloud').enabled, isFalse);
      expect(_row(menu, 'aliased').blocked, isNull);
    }
  });

  testWidgets('Linux Style desktop menu: the bucket root says why', (t) async {
    final shell = await pumpLinux(
      t,
      open: kBox,
      client: _RootsClient(),
      overrides: [remotesProvider.overrideWith((_) => _remotes)],
    );
    shell.pane(0).toggleSelect('alpha.txt');
    await t.pumpAndSettle();
    final rows = linuxMenuRows(
      _scopeOf(shell),
      linuxMenuGroups(LinuxMenu.item),
    );
    for (final label in ['Copy to…', 'Move to…']) {
      final menu = _row(rows, label).children!();
      expect(_row(menu, 'cloud').blocked, _reason, reason: label);
      expect(_row(menu, 'cloud').enabled, isFalse);
      expect(_row(menu, 'work').blocked, isNull);
    }
  });

  testWidgets('Windows Style phone: Copy and Move list the bucket root off', (
    t,
  ) async {
    final shell = await _pumpExplorer(
      t,
      _RootsClient(),
      form: DeviceForm.phone,
    );
    await t.longPress(find.text('alpha.txt'));
    await t.pumpAndSettle();
    final sheet = find.byType(ExplorerCompactMenu);
    final scroll = find.descendant(
      of: sheet,
      matching: find.byType(Scrollable),
    );
    for (final id in ['compact copyTo', 'compact moveTo']) {
      await t.tap(find.byKey(ValueKey(id)));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('cloud'),
        120,
        scrollable: scroll.first,
      );
      final row = find.ancestor(
        of: find.text('cloud'),
        matching: find.byType(ExplorerCompactMenuRow),
      );
      expect(row, findsOneWidget, reason: id);
      expect(
        find.descendant(of: row, matching: find.text(_reason)),
        findsOneWidget,
        reason: id,
      );
      final allowed = find.ancestor(
        of: find.text('work'),
        matching: find.byType(ExplorerCompactMenuRow),
      );
      expect(
        find.descendant(of: allowed, matching: find.text(_reason)),
        findsNothing,
        reason: id,
      );
      await _back(t);
      expect(sheet, findsNothing, reason: id);
      expect(shell.state(0).selected, {'alpha.txt'}, reason: id);
    }
  });

  testWidgets(
    'macOS Style phone: Copy and Move sheets show why the bucket root '
    'is off',
    (t) async {
      final shell = await _pumpMacPhone(t, _RootsClient());
      shell.container.read(macSelectingProvider(0).notifier).start();
      await t.pumpAndSettle();
      await shell.tapFile('alpha.txt');
      await t.pumpAndSettle();
      for (final word in ['Copy', 'Move']) {
        await t.tap(find.text(word));
        await t.pumpAndSettle();
        expect(find.byType(MacSheetMenu), findsOneWidget, reason: word);
        expect(
          find.descendant(
            of: find.byType(MacSheetMenu),
            matching: find.text(_reason),
          ),
          findsWidgets,
          reason: word,
        );
        await _back(t);
        expect(find.byType(MacSheetMenu), findsNothing, reason: word);
      }
    },
  );

  testWidgets(
    'Linux Style phone: Copy and Move sheets show why the bucket root '
    'is off',
    (t) async {
      await _pumpLinuxPhone(t, _RootsClient());
      await t.longPress(find.text('alpha.txt'), warnIfMissed: false);
      await t.pumpAndSettle();
      for (final id in ['picked copyTo', 'picked moveTo']) {
        await t.tap(find.byKey(ValueKey(id)), warnIfMissed: false);
        await t.pumpAndSettle();
        expect(find.byType(LinuxMenuSheet), findsOneWidget, reason: id);
        expect(
          find.descendant(
            of: find.byType(LinuxMenuSheet),
            matching: find.text(_reason),
          ),
          findsWidgets,
          reason: id,
        );
        await _back(t);
        expect(find.byType(LinuxMenuSheet), findsNothing, reason: id);
      }
    },
  );
}
