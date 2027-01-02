/// Quick Connect as it is used: from the menu to the files, in every style. With
/// `--dart-define=shots=true` pictures go to `build/explorer_shots/quick_*.png`.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/quick/quick_connections.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/quick_connect_dialog.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/explorer_shot.dart';
import 'support/linux_rig.dart' show loadLinuxFonts;
import 'support/mac_rig.dart' show loadMacFonts;
import 'support/mac_touch_rig.dart' show FakeDevice;
import 'support/quick_rig.dart';
import 'support/shell_harness.dart';
import 'support/tv_remote.dart';

const _layouts = {
  AppLayout.explorer: Skin.windows,
  AppLayout.mac: Skin.macos,
  AppLayout.linux: Skin.gnome,
};

const _saved = [
  Remote(name: 'photos', type: 'drive', fs: 'photos:', service: 'drive'),
  Remote(name: 'website', type: 'sftp', fs: 'website:'),
];

Finder _field(String name) => find.byKey(ValueKey('quick-$name'));

/// Quick Connect also starts a small server for pictures, which takes real time.
Future<void> _settle(
  WidgetTester t,
  bool Function() done,
  String what, {
  Duration limit = const Duration(seconds: 60),
}) async {
  final stopwatch = Stopwatch()..start();
  while (!done()) {
    if (stopwatch.elapsed > limit) {
      fail('Timed out waiting for $what');
    }
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await t.pump(const Duration(milliseconds: 50));
  }
  await t.pumpAndSettle();
}

void main() {
  Future<Shell> pump(
    WidgetTester t,
    AppLayout layout, {
    DeviceForm form = DeviceForm.desktop,
    QuickEngine? engine,
    FakeChecks? checks,
    Brightness brightness = Brightness.light,
  }) async {
    if (tvShots) {
      await loadLinuxFonts();
      await loadMacFonts();
    }
    final prefs = <String, Object>{
      'show_experimental_layouts': true,
      'mac_enter_hint_seen': true,
      for (final f in DeviceForm.values) 'layout_${f.name}': layout.name,
    };
    SharedPreferences.setMockInitialValues(prefs);
    final loaded = await loadLayoutPreferences();
    final shell = await pumpShell(
      t,
      skin: _layouts[layout]!,
      brightness: brightness,
      size: form == DeviceForm.phone
          ? const Size(400, 860)
          : const Size(1100, 760),
      open: null,
      textScale: tvShots ? 1 : 0.5,
      prefs: prefs,
      overrides: [
        layoutPreferencesProvider.overrideWithValue(loaded),
        deviceFormProvider.overrideWith(() => FakeDevice(form)),
        ...quickOverrides(engine ?? QuickEngine(), checks ?? FakeChecks()),
        remotesProvider.overrideWith(
          (ref) => [
            for (final c in ref.watch(quickConnectionsProvider)) c.remote,
            ..._saved,
          ],
        ),
      ],
    );
    await t.pumpAndSettle();
    return shell;
  }

  Future<void> openWindow(WidgetTester t, {String address = ''}) async {
    final context = t.element(find.byType(HomeScreen));
    showQuickConnect(context, address: address).ignore();
    await t.pumpAndSettle();
  }

  Future<void> shot(WidgetTester t, String name) async {
    if (tvShots) await explorerShot(t, 'quick_$name', whole: true);
  }

  for (final layout in _layouts.keys) {
    for (final form in [DeviceForm.desktop, DeviceForm.phone]) {
      testWidgets('${layout.name}, ${form.name}: a server opens, says that it '
          'is temporary, and goes again', (t) async {
        final engine = QuickEngine();
        final shell = await pump(t, layout, form: form, engine: engine);
        final at = '${layout.name}_${form.name}';
        await shot(t, '${at}_home');
        await openWindow(t);
        await t.enterText(
          _field('server'),
          'sftp://anna@files.example.com:2222/Photos',
        );
        await t.pumpAndSettle();
        expect(
          t.widget<TextField>(_field('server')).controller!.text,
          'files.example.com',
        );
        expect(t.widget<TextField>(_field('port')).controller!.text, '2222');
        expect(find.text('Opens in: /Photos'), findsOneWidget);
        await t.enterText(_field('password'), kMarker);
        await shot(t, '${at}_window');
        await t.tap(find.widgetWithText(FilledButton, 'Connect'));
        await t.pumpAndSettle();
        expect(find.text('Is this the right server?'), findsOneWidget);
        expect(find.text(kHostKey.fingerprint), findsOneWidget);
        await shot(t, '${at}_question');
        await t.tap(find.text('Yes, connect'));
        await _settle(t, () {
          final state = shell.state(0);
          return state.remote != null && !state.loading;
        }, 'the server to open');
        expect(find.byType(QuickConnectDialog), findsNothing);
        expect(shell.state(0).remote!.name, startsWith('anna@files.example'));
        expect(shell.state(0).path, 'Photos');
        expect(find.textContaining('Temporary connection.'), findsOneWidget);
        await shot(t, '${at}_open');

        // Nothing written down has a word of it.
        final prefs = await SharedPreferences.getInstance();
        for (final k in prefs.getKeys()) {
          expect('$k ${prefs.get(k)}', isNot(contains('files.example.com')));
          expect('${prefs.get(k)}', isNot(contains(kMarker)));
        }
        final clearsBefore = engine.sent('fscache/clear').length;
        await t.tap(find.text('Disconnect').last);
        await _settle(t, () {
          final state = shell.state(0);
          return state.remote == null &&
              !state.loading &&
              shell.container.read(quickConnectionsProvider).isEmpty &&
              engine.sent('fscache/clear').length > clearsBefore;
        }, 'the server to disconnect');
        expect(shell.state(0).remote, isNull);
        expect(shell.container.read(quickConnectionsProvider), isEmpty);
      }, variant: shellPlatform);
    }
  }

  testWidgets('in the menus it can be saved and left, not changed or deleted', (
    t,
  ) async {
    final shell = await pump(t, AppLayout.explorer);
    await openWindow(t, address: 'sftp://anna@files.example.com');
    await t.enterText(_field('password'), kMarker);
    await t.tap(find.widgetWithText(FilledButton, 'Connect'));
    await t.pumpAndSettle();
    await t.tap(find.text('Yes, connect'));
    await _settle(t, () {
      final state = shell.state(0);
      return state.remote != null && !state.loading;
    }, 'the server to open');
    final remote = shell.state(0).remote!;
    final home = t.element(find.byType(HomeScreen));
    final scope = CommandScope(
      home,
      home as WidgetRef,
      place: CommandPlace(PlaceKind.cloud, remote),
    );
    final there = {
      for (final c in AppCommands.all)
        if (c.applies(scope)) c.id,
    };
    expect(there, containsAll(['saveQuick', 'disconnectQuick', 'testRemote']));
    expect(
      there.intersection({
        'editRemote',
        'deleteRemote',
        'duplicateRemote',
        'signInAgain',
        'mount',
        'serve',
      }),
      isEmpty,
    );
    await t.runAsync(
      () => shell.container
          .read(quickActionsProvider)
          .disconnect(shell.container.read(quickConnectionsProvider).single),
    );
    await _settle(
      t,
      () => shell.container.read(quickConnectionsProvider).isEmpty,
      'the server to disconnect',
    );
  }, variant: shellPlatform);

  testWidgets('a typed address is taken apart when the field is left', (
    t,
  ) async {
    await pump(t, AppLayout.explorer, form: DeviceForm.phone);
    await openWindow(t);
    String of(String field) =>
        t.widget<TextField>(_field(field)).controller!.text;
    bool chosen(String kind) =>
        t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, kind)).selected;
    // Letter by letter, as on a keyboard; nothing jumps meanwhile.
    Future<void> type(String text) async {
      await t.tap(_field('server'));
      await t.pump();
      for (var i = 0; i <= text.length; i++) {
        await t.enterText(_field('server'), text.substring(0, i));
      }
      expect(of('server'), text);
      await t.testTextInput.receiveAction(TextInputAction.next);
      await t.pumpAndSettle();
    }

    await type('ftp://anna@files.example.com:2121');
    expect(
      (of('server'), of('user'), of('port')),
      ('files.example.com', 'anna', '2121'),
    );
    expect(chosen('FTP'), isTrue);

    // Without "ftp://" the kind that was chosen stays, and so does the port.
    await type('ben@nas.example.com');
    expect(
      (of('server'), of('user'), of('port')),
      ('nas.example.com', 'ben', '2121'),
    );
    expect(chosen('FTP'), isTrue);

    // Only a name changes nothing else.
    await type('other.example.com');
    expect((of('user'), of('port')), ('ben', '2121'));
    expect(chosen('FTP'), isTrue);
  });

  testWidgets('says what is missing, and what went wrong', (t) async {
    final engine = QuickEngine();
    await pump(t, AppLayout.explorer, engine: engine);
    await openWindow(t);
    await t.tap(find.widgetWithText(FilledButton, 'Connect'));
    await t.pumpAndSettle();
    expect(find.textContaining('server'), findsWidgets);
    expect(engine.sent('core/obscure'), isEmpty);

    engine.refuse = (_, _) => 'ssh: unable to authenticate';
    await t.enterText(_field('server'), 'files.example.com');
    await t.enterText(_field('user'), 'anna');
    await t.enterText(_field('password'), kMarker);
    await t.tap(find.widgetWithText(FilledButton, 'Connect'));
    await t.pumpAndSettle();
    await t.tap(find.text('Yes, connect'));
    await _settle(
      t,
      () => find
          .text('The server did not accept the user name or password.')
          .evaluate()
          .isNotEmpty,
      'the rejected login message',
    );
    expect(
      find.text('The server did not accept the user name or password.'),
      findsOneWidget,
    );
    expect(t.widget<TextField>(_field('password')).controller!.text, isEmpty);
    expect(t.widget<TextField>(_field('user')).controller!.text, 'anna');
    await shot(t, 'failure');
    await t.tap(find.text('Show details'));
    await t.pumpAndSettle();
    expect(find.textContaining('unable to authenticate'), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('saved from the bar, the files stay open', (t) async {
    final engine = QuickEngine();
    final shell = await pump(t, AppLayout.explorer, engine: engine);
    await openWindow(t, address: 'sftp://anna@files.example.com');
    await t.enterText(_field('password'), kMarker);
    await t.tap(find.widgetWithText(FilledButton, 'Connect'));
    await t.pumpAndSettle();
    await t.tap(find.text('Yes, connect'));
    await _settle(t, () {
      final state = shell.state(0);
      return state.remote != null &&
          !state.loading &&
          find.text('Save this connection').evaluate().isNotEmpty;
    }, 'the server to open');
    await t.tap(find.text('Save this connection'));
    await t.pumpAndSettle();
    await shot(t, 'save');
    await t.enterText(find.byType(TextField).last, '../x');
    await t.tap(find.widgetWithText(FilledButton, 'Save'));
    await t.pumpAndSettle();
    expect(find.textContaining('Only letters'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, 'work');
    await t.tap(find.widgetWithText(FilledButton, 'Save'));
    await _settle(t, () {
      return engine.config.containsKey('work') &&
          shell.container.read(quickConnectionsProvider).isEmpty &&
          find.text('Saved as "work".').evaluate().isNotEmpty;
    }, 'the connection to be saved');
    expect(engine.config.keys, contains('work'));
    expect(find.text('Saved as "work".'), findsOneWidget);
    expect(shell.container.read(quickConnectionsProvider), isEmpty);
  }, variant: shellPlatform);

  testWidgets('password and user fields type exactly as entered', (t) async {
    await pump(t, AppLayout.explorer);
    await openWindow(t);
    final pass = t.widget<TextField>(_field('password'));
    expect(pass.autocorrect, isFalse);
    expect(pass.enableSuggestions, isFalse);
    expect(pass.smartDashesType, SmartDashesType.disabled);
    expect(pass.smartQuotesType, SmartQuotesType.disabled);
    expect(pass.textCapitalization, TextCapitalization.none);
    final user = t.widget<TextField>(_field('user'));
    expect(user.autocorrect, isFalse);
    expect(user.enableSuggestions, isFalse);
  }, variant: shellPlatform);

  testWidgets('the services with keys and the other kinds fit too', (t) async {
    await pump(
      t,
      AppLayout.explorer,
      form: DeviceForm.phone,
      brightness: Brightness.dark,
    );
    await openWindow(t);
    for (final kind in ['FTP', 'WebDAV', 'S3']) {
      await t.tap(find.widgetWithText(ChoiceChip, kind));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await shot(t, 'phone_dark_$kind');
    }
    expect(find.text('Secret key'), findsOneWidget);
  }, variant: shellPlatform);
}
