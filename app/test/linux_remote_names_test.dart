/// Names of remotes in the Linux Style layout: whole and compact in the side bar,
/// and the last to give way in the path. The rule for every layout is
/// `whole_names_test.dart`.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/ui/linux/linux_item.dart' show linuxShortName;
import 'package:airclone/src/ui/linux/linux_path_field.dart';
import 'package:airclone/src/ui/linux/linux_places_page.dart';
import 'package:airclone/src/ui/linux/linux_sidebar.dart';
import 'package:airclone/src/ui/linux/linux_sidebar_row.dart';
import 'package:airclone/src/ui/overflow_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';
import 'support/whole_names.dart';

const _longest =
    'Accounting-and-invoices_offsite-archive_Frankfurt-region_2026';
final _remotes = [
  const Remote(name: 'cloud10', type: 's3', fs: 'cloud10:'),
  ...kLongRemotes,
  const Remote(name: _longest, type: 's3', fs: 'longest:'),
];

void main() {
  setUpAll(loadNameFonts);

  Future<Shell> pump(WidgetTester t, {Size size = const Size(1280, 800)}) =>
      pumpLinux(
        t,
        size: size,
        textScale: 1,
        client: linuxSample(),
        open: null,
        overrides: [remotesProvider.overrideWith((_) => _remotes)],
      );
  Finder row(String name) =>
      find.widgetWithText(LinuxSidebarRow, name, skipOffstage: false);
  RenderOverflowName shown(Finder inside, String name) =>
      t0.renderObject<RenderOverflowName>(
        find.descendant(
          of: inside,
          matching: find.byWidgetPredicate(
            (w) => w is OverflowName && w.text == name,
          ),
        ),
      );

  testWidgets('the side bar opens as wide as the names need, until it is '
      'dragged', (t) async {
    t0 = t;
    final shell = await pump(t);
    final side = find.byType(LinuxSidebar);
    // The longest would need more than that, and has two lines in a row.
    expect(t.getSize(side).width, 300);
    for (final name in ['cloud10', ...kLongNames]) {
      expect(shown(side, name).lines, [name], reason: 'one line');
      expect(t.getSize(row(name)).height, 38);
    }
    expect(shown(side, _longest).lines.join(), _longest);
    expect(shown(side, _longest).lines, hasLength(2));
    expect(t.getSize(row(_longest)).height, 38, reason: 'two tight lines');

    shell.set(sidebarWidthProvider, 180.0);
    await t.pumpAndSettle();
    expect(t.getSize(side).width, 180);
    for (final name in kLongNames) {
      expect(shown(side, name).lines.join(), name);
      expect(t.getSize(row(name)).height, 38, reason: 'still one row');
    }
    // A window with little room keeps it for the files.
    shell.set(sidebarWidthProvider, 0.0);
    await shell.resize(const Size(700, 800));
    expect(t.getSize(side).width, 260);
  }, variant: shellPlatform);

  testWidgets('with hardly any room the end is what is left', (t) async {
    late BuildContext at;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            at = context;
            return const SizedBox();
          },
        ),
      ),
    );
    for (final room in [60.0, 90.0, 120.0]) {
      final said = {
        for (final name in kLongNames)
          linuxShortName(
            at,
            name,
            style: const TextStyle(fontSize: 15),
            room: room,
            ofRemote: true,
          ),
      };
      expect(said, hasLength(kLongNames.length), reason: '$said');
    }
  });

  testWidgets('a page of them: a card is as high as its name', (t) async {
    t0 = t;
    final shell = await pump(t, size: const Size(700, 800));
    final page = find.byType(LinuxPlacesPage);
    expect(shown(page, _longest).lines.join(), _longest);
    expect(t.takeException(), isNull);
    // The arrow keys still find them all.
    for (var i = 0; i < _remotes.length + 2; i++) {
      await shell.press(LogicalKeyboardKey.arrowDown);
      expect(t.takeException(), isNull);
    }
  }, variant: shellPlatform);

  testWidgets('in the path the folders give way first, the remote last', (
    t,
  ) async {
    t0 = t;
    final shell = await pump(t);
    final remote = kLongRemotes.first;
    await shell.pane(0).goTo(remote, 'Projects/Budget');
    await t.pumpAndSettle();
    final field = find.byType(LinuxPathField);
    String said() => [
      for (final e
          in find
              .descendant(of: field, matching: find.byType(RichText))
              .evaluate())
        (e.renderObject! as RenderParagraph).text.toPlainText(),
    ].join(' ');
    for (final width in [1280.0, 1000.0]) {
      await shell.resize(Size(width, 800));
      expect(said(), contains(remote.name), reason: '$width');
      final at = t.getRect(
        find.descendant(of: field, matching: find.text(remote.name)),
      );
      final all = t.getRect(field);
      expect(at.left, greaterThanOrEqualTo(all.left), reason: '$width');
      expect(at.right, lessThanOrEqualTo(all.right), reason: '$width');
      expect(find.text('Budget').hitTestable(), findsWidgets);
    }
    // Then its middle: the end is what tells it from the others.
    await shell.resize(const Size(400, 800));
    expect(said(), isNot(contains(remote.name)));
    expect(said(), contains('-c1'));
    expect(
      find.descendant(of: field, matching: find.byTooltip(remote.name)),
      findsOneWidget,
    );
  }, variant: shellPlatform);
}

late WidgetTester t0;
