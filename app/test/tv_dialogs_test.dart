/// The dialogs of several steps with a remote control: Back is one step, the
/// focus begins where one goes on, and the keyboard never covers what is typed.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/add_remote_controller.dart';
import 'package:airclone/src/state/android_native.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/local_locations.dart';
import 'package:airclone/src/state/providers_provider.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/ui/add_remote/guided_steps.dart';
import 'package:airclone/src/ui/add_remote/provider_picker.dart';
import 'package:airclone/src/ui/add_remote_dialog.dart';
import 'package:airclone/src/ui/destination_picker.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/touch.dart' show textEditingHasFocus;
import 'package:airclone/src/ui/tv.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/config_flow_fixtures.dart';

class _Client implements RcloneClient {
  static const _tree = {
    '': ['Documents', 'Films'],
    'Documents': ['Invoices'],
    'Documents/Invoices': <String>[],
  };

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async => switch (method) {
    'operations/list' => {
      'list': [
        for (final n in _tree[params!['remote']] ?? const <String>[])
          {'Name': n, 'Path': n, 'IsDir': true, 'Size': -1},
      ],
    },
    _ => const <String, dynamic>{},
  };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoLocations extends UserLocations {
  @override
  List<LocalLocation> build() => const [];
}

const _option = RcloneProvider(
  name: 'alias',
  description: 'Alias for an existing remote',
  options: [
    ProviderOption(name: 'remote', help: 'Remote or path.', required: true),
    ProviderOption(name: 'second', help: 'Another.'),
  ],
);

final _android = TargetPlatformVariant.only(TargetPlatform.android);
final _windows = TargetPlatformVariant.only(TargetPlatform.windows);

late ProviderContainer _container;

Future<void> _open(
  WidgetTester t,
  Future<Object?> Function(BuildContext) dialog, {
  bool tv = true,
}) async {
  androidIsTelevision = tv;
  addTearDown(() => androidIsTelevision = false);
  t.view
    ..devicePixelRatio = 1
    ..physicalSize = const Size(960, 540);
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        engineControllerProvider.overrideWith(() => FakeEngine(_Client())),
        providersProvider.overrideWith((ref) async => const [_option]),
        drivesProvider.overrideWithValue(const []),
        userLocationsProvider.overrideWith(_NoLocations.new),
        remotesProvider.overrideWith(
          (ref) async => const [Remote(name: 'box', type: 'drive', fs: 'box:')],
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        builder: (_, child) => tv ? TvShell(child: child!) : child!,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => dialog(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
  _container = ProviderScope.containerOf(t.element(find.byType(Dialog)));
}

Future<void> _press(WidgetTester t, LogicalKeyboardKey key) async {
  await t.sendKeyEvent(key);
  await t.pumpAndSettle();
}

Future<void> _back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
}

/// The words on what has the focus.
String _at() {
  final words = <String>[];
  void read(Element e) {
    if (e.widget case Text(:final data?)) words.add(data);
    e.visitChildren(read);
  }

  FocusManager.instance.primaryFocus!.context!.visitChildElements(read);
  return words.join(' ');
}

void main() {
  testWidgets('the folder picker goes on from the list, and Back goes up', (
    t,
  ) async {
    await _open(t, showDestinationPicker);
    expect(_at(), contains('box'));
    await _press(t, LogicalKeyboardKey.enter);
    expect(_at(), 'Documents');
    await _press(t, LogicalKeyboardKey.enter);
    expect(_at(), 'Invoices');
    await _press(t, LogicalKeyboardKey.enter);
    expect(find.text('No subfolders here.'), findsOneWidget);
    expect(_at(), 'Select this folder');

    await _back(t);
    expect(_at(), 'Invoices');
    await _back(t);
    expect(_at(), 'Documents');
    await _back(t);
    expect(_at(), contains('box'));
    await _back(t);
    expect(find.byType(Dialog), findsNothing);
  }, variant: _android);

  testWidgets('on a computer Escape still closes the folder picker', (t) async {
    await _open(t, showDestinationPicker, tv: false);
    await t.tap(find.text('box'));
    await t.pumpAndSettle();
    await _press(t, LogicalKeyboardKey.escape);
    expect(find.byType(Dialog), findsNothing);
  }, variant: _windows);

  testWidgets('adding a remote starts on the list, and Back is one step', (
    t,
  ) async {
    await _open(t, showAddRemoteDialog);
    expect(textEditingHasFocus(), isFalse);
    expect(_at(), contains('Google Drive'));
    _container
        .read(addRemoteControllerProvider.notifier)
        .pickProviderGuided(_option);
    await t.pumpAndSettle();
    expect(find.byType(GuidedSetup), findsOneWidget);
    expect(textEditingHasFocus(), isFalse);
    await _back(t);
    expect(find.byType(ProviderPicker), findsOneWidget);
    expect(_at(), contains('Google Drive'));
    await _back(t);
    expect(find.byType(Dialog), findsNothing);
  }, variant: _android);

  testWidgets('the field being typed in stays above the keyboard', (t) async {
    await _open(t, showAddRemoteDialog);
    _container
        .read(addRemoteControllerProvider.notifier)
        .pickProviderGuided(_option);
    await t.pumpAndSettle();
    // The keyboard began at 300 of 540 on the emulator.
    const keyboard = 300.0;
    var typed = 0;
    for (var i = 0; i < 6; i++) {
      await _press(t, LogicalKeyboardKey.arrowDown);
      if (!textEditingHasFocus()) continue;
      typed++;
      final box =
          FocusManager.instance.primaryFocus!.context!.findRenderObject()!
              as RenderBox;
      final field = box.localToGlobal(Offset.zero) & box.size;
      expect(field.bottom, lessThan(keyboard - 8));
      expect(field.top, greaterThan(0));
    }
    expect(typed, 3);
    // And everything is back in its place after it.
    expect(textEditingHasFocus(), isFalse);

    expect(t.getCenter(find.byType(Dialog)).dy, closeTo(270, 1));
  }, variant: _android);
}
