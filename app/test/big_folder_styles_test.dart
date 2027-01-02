/// The S3 large-folder notice in the Windows, macOS and Linux styles, on a
/// desktop and with fingers on a phone and a tablet.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/big_folder_paging.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/disk_identity.dart';
import 'package:airclone/src/ui/big_folder_notice.dart';
import 'package:airclone/src/ui/column_header.dart' show SortKey;
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

const _s3 = Remote(name: 'cloud', type: 's3', fs: 'cloud:');

final _entries = [
  for (var i = 0; i < 5000; i++)
    RcloneFile(
      name: 'f${i.toString().padLeft(4, '0')}.txt',
      path: 'bucket/b/f${i.toString().padLeft(4, '0')}.txt',
      isDir: false,
      size: i,
    ),
];

final _hugeState = BrowserState(
  remote: _s3,
  path: 'bucket/b',
  entries: _entries,
  selected: {for (final f in _entries) f.name},
  filter: 'f',
  sortKey: SortKey.size,
  bigFolder: const BigFolderState(more: true),
);

final _hugeMobileState = _hugeState.copyWith(filter: '');

final _completeState = BrowserState(
  remote: _s3,
  path: 'bucket/b',
  entries: _entries.take(1001).toList(),
);

const _completeText =
    'All 1,001 items are loaded. Showing upload dates: exact file dates are '
    'not loaded in folders with more than 1,000 items.';

class _HugeBrowser extends BrowserController {
  _HugeBrowser(this.initial);
  final BrowserState initial;
  final calls = <String>[];

  @override
  BrowserState build() => initial;

  /// Puts the huge folder back after a layout change re-emits its tabs.
  void seed() => state = initial;

  @override
  void stopBigFolder() => calls.add('stop');

  @override
  Future<void> loadMoreBigFolder() async => calls.add('more');

  @override
  Future<void> setBigFolderStartsWith(String raw) async =>
      calls.add('starts:$raw');

  @override
  Future<void> refresh({Object? tab}) async => calls.add('refresh');
}

class _Form extends DeviceFormController {
  _Form(this.form);
  final DeviceForm form;

  @override
  DeviceForm build() => form;
}

Future<Shell> _pump(
  WidgetTester t,
  AppLayout style,
  DeviceForm form,
  Size size, {
  BrowserState? state,
  double textScale = 0.5,
  Remote? open,
}) async {
  final skin = switch (style) {
    AppLayout.explorer => Skin.windows,
    AppLayout.mac => Skin.macos,
    AppLayout.linux => Skin.gnome,
  };
  final shell = await pumpShell(
    t,
    skin: skin,
    size: size,
    open: open,
    textScale: textScale,
    prefs: {
      'show_experimental_layouts': true,
      'layout_${form.name}': style.name,
      if (style == AppLayout.mac) 'mac_enter_hint_seen': true,
    },
    overrides: [
      browserAProvider.overrideWith(
        () => _HugeBrowser(
          state ?? (form == DeviceForm.desktop ? _hugeState : _hugeMobileState),
        ),
      ),
      if (form != DeviceForm.desktop)
        deviceFormProvider.overrideWith(() => _Form(form)),
      if (style == AppLayout.linux)
        linkCheckProvider.overrideWithValue((_) async => false),
    ],
  );
  await shell.container.read(savedLayoutsProvider.notifier).set(form, style);
  await t.pumpAndSettle();
  (shell.container.read(browserAProvider.notifier) as _HugeBrowser).seed();
  await t.pumpAndSettle();
  return shell;
}

String _label(AppLayout style) => switch (style) {
  AppLayout.explorer => 'Windows Style',
  AppLayout.mac => 'macOS Style',
  AppLayout.linux => 'Linux Style',
};

void _expectNotice(WidgetTester t, Size size, {bool withSearch = true}) {
  expect(find.byType(BigFolderNotice), findsOneWidget);
  expect(
    find.textContaining('Very large folder. Showing the first 5,000 files'),
    findsOneWidget,
  );
  expect(
    find.textContaining('only the loaded files are sorted'),
    findsOneWidget,
  );
  if (withSearch) {
    expect(
      find.textContaining('Search only checks the loaded files'),
      findsOneWidget,
    );
  }
  expect(
    find.textContaining('5,000 loaded files selected, not the whole folder'),
    findsOneWidget,
  );
  expect(find.text('Stop'), findsOneWidget);
  expect(find.text('Load more'), findsOneWidget);
  expect(find.byKey(const ValueKey('big-folder-starts-with')), findsOneWidget);
  final notice = t.getRect(find.byType(BigFolderNotice));
  expect(notice.height, greaterThan(0));
  expect(notice.top, greaterThanOrEqualTo(0));
  expect(notice.bottom, lessThanOrEqualTo(size.height + .01));
}

Future<void> _cleanup(WidgetTester t) async {
  expect(t.takeException(), isNull);
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 5));
}

void _expectFingers(WidgetTester t) {
  for (final label in ['Stop', 'Load more']) {
    final size = t.getSize(find.widgetWithText(TextButton, label));
    expect(size.width, greaterThanOrEqualTo(48), reason: label);
    expect(size.height, greaterThanOrEqualTo(48), reason: label);
  }
  final field = t.getSize(find.byKey(const ValueKey('big-folder-starts-with')));
  expect(field.width, greaterThanOrEqualTo(48));
  expect(field.height, greaterThanOrEqualTo(48));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final style in const [
    AppLayout.explorer,
    AppLayout.mac,
    AppLayout.linux,
  ]) {
    testWidgets('${_label(style)} desktop: large-folder notice and controls', (
      t,
    ) async {
      await _pump(t, style, DeviceForm.desktop, const Size(1280, 800));
      _expectNotice(t, const Size(1280, 800));
      await _cleanup(t);
    }, variant: shellPlatform);

    for (final (form, size) in const [
      (DeviceForm.phone, Size(360, 800)),
      (DeviceForm.tablet, Size(768, 1024)),
    ]) {
      testWidgets('${_label(style)} ${form.name}: notice for fingers and a '
          'screen reader', (t) async {
        final semantics = t.ensureSemantics();
        await _pump(t, style, form, size);
        _expectNotice(t, size, withSearch: false);
        expect(find.bySemanticsLabel('Stop'), findsOneWidget);
        expect(find.bySemanticsLabel('Load more'), findsOneWidget);
        expect(find.bySemanticsLabel('Name starts with'), findsOneWidget);
        expect(
          find.bySemanticsLabel(RegExp('Very large folder')),
          findsWidgets,
        );
        _expectFingers(t);
        semantics.dispose();
        await _cleanup(t);
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));
    }

    testWidgets('${_label(style)} phone: complete notice fits at 200% text', (
      t,
    ) async {
      const size = Size(360, 800);
      await _pump(
        t,
        style,
        DeviceForm.phone,
        size,
        state: _completeState,
        textScale: 2,
        open: _s3,
      );
      expect(find.text(_completeText), findsOneWidget);
      expect(find.byType(BigFolderNotice), findsOneWidget);
      for (final box in [
        t.getRect(find.byType(BigFolderNotice)),
        t.getRect(find.text(_completeText)),
      ]) {
        expect(box.left, greaterThanOrEqualTo(0));
        expect(box.top, greaterThanOrEqualTo(0));
        expect(box.right, lessThanOrEqualTo(size.width + .01));
        expect(box.bottom, lessThanOrEqualTo(size.height + .01));
      }
      await _cleanup(t);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }
}
