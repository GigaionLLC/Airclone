/// Drags the window of the Explorer layout from the smallest phone to a 4K
/// screen and back while something is going on in it: nothing may overflow, and
/// nothing may be lost.
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/side_panes.dart';
import 'package:airclone/src/ui/explorer/explorer_content.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_form.dart';
import 'package:airclone/src/ui/explorer/explorer_menu_commands.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/explorer_names.dart';
import 'support/explorer_sizes.dart' show loadExplorerTestFont;
import 'support/shell_harness.dart';

/// Every 40 px, and closer around the limits of [ExplorerFit].
final _widths = <double>{
  for (var w = 320.0; w <= 1600; w += 40) w,
  for (var w = 1600.0; w <= 3840; w += 160) w,
  for (final limit in const [600.0, 840.0, 960.0])
    for (final by in const [-1.0, 0.0, 1.0, 23.0, 24.0, 25.0]) limit + by,
}.toList()..sort();

/// Low and high windows take turns.
Size _size(int i, double width) =>
    Size(width, const [420.0, 700.0, 479.0, 1080.0, 504.0][i ~/ 3 % 5]);

/// Calls [each] at every size, out and back.
Future<void> _drag(
  WidgetTester t,
  String what,
  Future<void> Function() each,
) async {
  final sizes = [for (final (i, w) in _widths.indexed) _size(i, w)];
  for (final size in [...sizes, ...sizes.reversed]) {
    t.view.physicalSize = size;
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    expect(t.takeException(), isNull, reason: '$what at $size');
    await each();
    expect(t.takeException(), isNull, reason: '$what at $size, after');
  }
}

Future<Shell> _pump(
  WidgetTester t, {
  DeviceForm device = DeviceForm.desktop,
  double text = 1,
  double width = 1280,
}) async {
  await loadExplorerTestFont();
  final prefs = <String, Object>{
    'layout_${device.name}': 'explorer',
    'show_experimental_layouts': true,
  };
  SharedPreferences.setMockInitialValues(prefs);
  final loaded = await loadLayoutPreferences();
  final shell = await pumpShell(
    t,
    skin: Skin.windows,
    size: Size(width, 800),
    textScale: text,
    prefs: prefs,
    client: ShellClient()
      ..folders = {
        '': [
          for (var i = 0; i < 80; i++) _entry('file ${100 + i}.txt'),
          _entry('Photos', dir: true),
        ],
        'Photos': [_entry('Photos/one.txt')],
      },
    overrides: [
      layoutPreferencesProvider.overrideWithValue(loaded),
      deviceFormProvider.overrideWith(() => _Device(device)),
      jobsControllerProvider.overrideWith(_Busy.new),
    ],
  );
  for (var i = 0; i < 3; i++) {
    await t.pump(const Duration(milliseconds: 200));
  }
  return shell;
}

void _test(String name, Future<void> Function(WidgetTester) body) =>
    testWidgets(name, (t) async {
      await body(t);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    }, variant: shellPlatform);

int _listings(Shell shell) => shell.client.sent('operations/list').length;

void main() {
  for (final device in const [DeviceForm.desktop, DeviceForm.tablet]) {
    for (final text in const [1.0, 2.0]) {
      final on = '${device.name}, ${(text * 100).round()}% text';

      _test('a folder with a selection and a transfer, $on', (t) async {
        final shell = await _pump(t, device: device, text: text);
        shell.pane(0).selectOnly('file 105.txt');
        final tab = shell.container.read(windowTabsProvider).current;
        final listed = _listings(shell);
        await _drag(t, 'a selection', () async {
          expect(shell.state(0).selected, {'file 105.txt'});
          expect(shell.container.read(windowTabsProvider).current, tab);
          expect(find.byType(ExplorerFileArea), findsOneWidget);
        });
        expect(_listings(shell), listed);
      });

      _test('with every pane open, $on', (t) async {
        final shell = await _pump(t, device: device, text: text);
        shell.pane(0).selectOnly('file 105.txt');
        shell.set(singlePaneProvider, false);
        shell.set(jobsDockExpandedProvider, true);
        final panes = shell.container.read(sidePanesProvider.notifier);
        panes.show(SidePane.navigation, true);
        panes.show(SidePane.details, true);
        await _drag(t, 'every pane', () async {});
        // It ends compact, which shows one side; the split itself stays.
        expect(shell.container.read(singlePaneProvider), isFalse);
        expect(shell.state(0).selected, {'file 105.txt'});
      });
    }
  }

  _test('a name that is being typed stays as it is', (t) async {
    final shell = await _pump(t);
    shell.pane(0).selectOnly('file 103.txt');
    await t.pump();
    AppCommands.rename.call(
      explorerScope(
        t.element(find.byType(ExplorerContent)),
        t.state<ConsumerState>(find.byType(ExplorerFileArea)).ref,
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    final field = find.byType(ExplorerRenameField);
    expect(field, findsOneWidget);
    await t.enterText(field, 'half a na');
    await _drag(t, 'a rename', () async {
      expect(field, findsOneWidget);
      final edit = t.widget<EditableText>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      expect(
        edit.controller.text,
        'half a na',
        reason: 'at ${t.view.physicalSize}',
      );
      expect(edit.focusNode.hasFocus, isTrue);
    });
    expect(shell.client.writes, isEmpty);
  });

  for (final text in const [1.0, 2.0]) {
    _test('a menu is inside the window, or closed, at $text', (t) async {
      final shell = await _pump(t, text: text);
      shell.pane(0).selectOnly('file 103.txt');
      Future<void> open() async {
        final files = find.byType(ExplorerFileArea);
        showExplorerItemMenu(
          t.element(find.byType(ExplorerContent)),
          t.state<ConsumerState>(files).ref,
          pane: 0,
          at: t.getCenter(files),
          clicked: null,
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
      }

      await open();
      expect(find.byType(ExplorerMenuPanel), findsOneWidget);
      var before = t.view.physicalSize;
      await _drag(t, 'a menu', () async {
        final panel = find.byType(ExplorerMenuPanel);
        // Resizing closes it. On the way back one size comes twice.
        final same = t.view.physicalSize == before;
        before = t.view.physicalSize;
        expect(panel, same ? findsOneWidget : findsNothing);
        await open();
        final level = t.widget<ExplorerMenuPanel>(panel).level;
        final at = t.getRect(find.byKey(level.panelKey));
        final window = (Offset.zero & t.view.physicalSize).inflate(.01);
        expect(window.contains(at.topLeft), isTrue, reason: '$at in $window');
        expect(
          window.contains(at.bottomRight),
          isTrue,
          reason: '$at in $window',
        );
      });
      expect(shell.state(0).selected, {'file 103.txt'});
    });
  }

  _test('opening the transfers keeps the place in the list', (t) async {
    final shell = await _pump(t);
    final row = find.text('file 170.txt');
    final list = find
        .descendant(
          of: find.byType(ExplorerFileArea),
          matching: find.byType(Scrollable),
        )
        .last;
    await t.scrollUntilVisible(row, 300, scrollable: list);
    await t.pump(const Duration(milliseconds: 300));
    final at = t.getRect(row);
    shell.set(jobsDockExpandedProvider, true);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    shell.set(jobsDockExpandedProvider, false);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(t.getRect(row), at);
  });
}

Map<String, dynamic> _entry(String path, {bool dir = false}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : 25940992,
  'ModTime': '2026-11-15T10:20:00Z',
};

class _Device extends DeviceFormController {
  _Device(this.form);
  final DeviceForm form;
  @override
  DeviceForm build() => form;
}

class _Busy extends JobsController {
  @override
  List<Job> build() => const [
    Job(
      id: 1,
      type: JobType.copy,
      source: 'work:Photos',
      dest: 'box:Photos',
      status: JobStatus.running,
      bytes: 45,
      total: 100,
    ),
  ];
}
