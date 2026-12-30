import 'dart:async';

import 'package:airclone/src/state/file_times.dart';
import 'package:airclone/src/state/transfer_defaults.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/transfer_options_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

/// Pumps a host that opens the transfer-options dialog. [isRunNow] mirrors the
/// ad-hoc browser flow (true, destructive confirms apply) vs task definition
/// (false, Run just returns the options). [onResult] captures what the dialog
/// resolves to.
Future<void> _open(
  WidgetTester tester, {
  bool isRunNow = true,
  bool editingExisting = false,
  bool newTask = false,
  bool filesOnly = false,
  ({bool from, bool to}) noDetails = (from: false, to: false),
  TransferOptions initial = const TransferOptions(),
  void Function(TransferOptions?)? onResult,
}) async {
  // The dialog is 720x560; give it a window big enough to fully lay out.
  tester.view.physicalSize = const Size(1200, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ElevatedButton(
                    onPressed: () async {
                      final r = await showTransferOptionsDialog(
                        ctx,
                        fromLabel: 'gdrive:Work',
                        toLabel: 's3:backup',
                        isRunNow: isRunNow,
                        editingExisting: editingExisting,
                        newTask: newTask,
                        filesOnly: filesOnly,
                        noDetails: noDetails,
                        initial: initial,
                      );
                      onResult?.call(r);
                    },
                    child: const Text('open'),
                  ),
                  const Text('screen below'),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Checkbox _boxFor(WidgetTester tester, String label) {
  final row = find
      .ancestor(of: find.text(label), matching: find.byType(InkWell))
      .first;
  return tester.widget<Checkbox>(
    find.descendant(of: row, matching: find.byType(Checkbox)).first,
  );
}

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  final list = find.byType(ListView).first;
  for (var i = 0; i < 25 && target.hitTestable().evaluate().isEmpty; i++) {
    await tester.drag(list, const Offset(0, -100), warnIfMissed: false);
    await tester.pumpAndSettle();
  }
}

Future<void> _toTop(WidgetTester tester) async {
  await tester.drag(
    find.byType(ListView).first,
    const Offset(0, 2000),
    warnIfMissed: false,
  );
  await tester.pumpAndSettle();
}

const _keepLabel = 'Keep file details (metadata)';
const _keepHelp =
    "Same as rclone's --metadata. Permissions, owner, extra attributes and "
    'cloud details; copied with the file, later changes to details alone are '
    'not copied.';
const _keepKey = 'transfer_keep_file_details_default';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('no file details box for a phone that refuses them', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({_keepKey: true});
    TransferOptions? result;
    await _open(
      tester,
      noDetails: (from: false, to: true),
      onResult: (r) => result = r,
    );
    await _scrollTo(tester, find.text(kNoFileDetails));
    expect(find.text(kNoFileDetails), findsOneWidget);
    expect(find.text(_keepLabel), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Run'));
    await tester.pumpAndSettle();
    expect(result!.keepFileDetails, isFalse);
  });

  testWidgets('a new task is saved, and may be saved as a dry run', (t) async {
    TransferOptions? result;
    await _open(t, isRunNow: false, newTask: true, onResult: (r) => result = r);
    expect(find.text('Run'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Save'), findsOneWidget);
    await t.tap(find.text('Save as dry run'));
    await t.pumpAndSettle();
    expect(result!.dryRun, isTrue);
  });

  testWidgets('Edit of a dry-run task keeps it one and says so', (t) async {
    TransferOptions? result;
    await _open(
      t,
      isRunNow: false,
      editingExisting: true,
      initial: const TransferOptions(dryRun: true),
      onResult: (r) => result = r,
    );
    expect(find.textContaining('only does dry runs'), findsOneWidget);
    expect(find.text('Dry run'), findsNothing);
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(result!.dryRun, isTrue);
  });

  testWidgets('from such a phone the box stays', (tester) async {
    await _open(tester, noDetails: (from: true, to: false));
    await _scrollTo(tester, find.text(_keepLabel));
    expect(find.text(_keepLabel), findsOneWidget);
  });

  testWidgets('Settings tab teaches the rclone flag on each option', (
    tester,
  ) async {
    await _open(tester);
    // Skip rules carry their flag in the help line.
    expect(find.textContaining('--update'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(find.textContaining('--ignore-existing'), findsOneWidget);
    // Dry run is a first-class footer button next to Run.
    expect(find.widgetWithText(OutlinedButton, 'Dry run'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Run'), findsOneWidget);
  });

  testWidgets('Move says that it sends everything and skips what is there', (
    tester,
  ) async {
    await _open(tester);
    expect(find.textContaining('A move sends every file'), findsNothing);
    await tester.tap(find.text('Move'));
    await tester.pumpAndSettle();
    expect(find.textContaining('stays in the source'), findsOneWidget);
    final note = find.textContaining('A move sends every file');
    for (var i = 0; i < 10 && note.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -150));
      await tester.pumpAndSettle();
    }
    expect(note, findsOneWidget);
    expect(
      find.text('(default) — size + mod-time', skipOffstage: false),
      findsNothing,
    );
  });

  testWidgets('On a low screen the title scrolls away and every option can be '
      'reached, also with the keyboard open', (tester) async {
    await _open(tester);
    tester.view.physicalSize = const Size(700, 320);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final from = find.text('gdrive:Work').hitTestable();
    expect(from, findsOneWidget);
    final last = find.text('Parallel checkers').hitTestable();
    for (var i = 0; i < 40 && last.evaluate().isEmpty; i++) {
      await tester.dragFrom(const Offset(350, 150), const Offset(0, -60));
      await tester.pumpAndSettle();
    }
    expect(last, findsOneWidget);
    expect(from, findsNothing);
    expect(find.text('Run').hitTestable(), findsOneWidget);

    // The keyboard takes room, and the field keeps what is typed in it.
    tester.view.physicalSize = const Size(400, 640);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    final field = find.byType(TextField, skipOffstage: false).first;
    await tester.tap(field);
    await tester.enterText(field, '*.jpg');
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.widget<TextField>(field).controller?.text, '*.jpg');
    expect(tester.testTextInput.hasAnyClients, isTrue);
  });

  testWidgets('Sync mode reveals the --max-delete cap field', (tester) async {
    await _open(tester);
    // Copy is the default mode — the sync-only cap is hidden.
    expect(find.text('--max-delete'), findsNothing);
    await tester.tap(find.text('Sync'));
    await tester.pumpAndSettle();
    // The options list is a lazy, height-constrained ListView — the sync-only
    // cap sits below its fold and is only built once scrolled into view, so
    // drag the list until the field materialises.
    final target = find.text('Abort if more than N files would be deleted');
    final list = find.byType(ListView).first;
    var guard = 0;
    while (target.evaluate().isEmpty && guard++ < 10) {
      await tester.drag(list, const Offset(0, -250), warnIfMissed: false);
      await tester.pumpAndSettle();
    }
    expect(target, findsOneWidget);
    expect(find.text('--max-delete'), findsOneWidget);
  });

  testWidgets('Run on a real Sync shows the destructive confirm first', (
    tester,
  ) async {
    await _open(tester);
    await tester.tap(find.text('Sync'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Run'));
    await tester.pumpAndSettle();
    // The confirm gate appears with a dry-run escape and a destructive action.
    expect(find.text('Sync deletes destination files'), findsOneWidget);
    expect(
      find.widgetWithText(OutlinedButton, 'Dry run first'),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Run sync'), findsOneWidget);
  });

  testWidgets('a Sync of single files warns of no deletions', (tester) async {
    TransferOptions? result;
    await _open(
      tester,
      filesOnly: true,
      initial: const TransferOptions(mode: TransferMode.sync),
      onResult: (r) => result = r,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Run'));
    await tester.pumpAndSettle();
    expect(find.text('Sync deletes destination files'), findsNothing);
    expect(result?.mode, TransferMode.sync);
  });

  testWidgets('Run on Copy does NOT show the sync confirm', (tester) async {
    await _open(tester);
    // Default mode is Copy; Run should pop straight through, no delete warning.
    await tester.tap(find.widgetWithText(FilledButton, 'Run'));
    await tester.pumpAndSettle();
    expect(find.text('Sync deletes destination files'), findsNothing);
  });

  testWidgets(
    'Task definition (isRunNow: false) never confirms and never bakes dryRun',
    (tester) async {
      // Regression guard: the confirm used to fire for the task-definition
      // caller too, and its "Dry run first" nudge persisted dryRun: true into
      // the saved task — a scheduled backup that silently never ran.
      TransferOptions? result;
      await _open(tester, isRunNow: false, onResult: (r) => result = r);
      await tester.tap(find.text('Sync'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Run'));
      await tester.pumpAndSettle();
      expect(find.text('Sync deletes destination files'), findsNothing);
      expect(result, isNotNull);
      expect(result!.mode, TransferMode.sync);
      expect(result!.dryRun, isFalse);
    },
  );

  testWidgets('Filters tab labels each field with its flag', (tester) async {
    await _open(tester);
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    expect(find.text('--include'), findsOneWidget);
    expect(find.text('--exclude'), findsOneWidget);
    expect(find.text('--filter'), findsOneWidget);
  });

  testWidgets('rclone cmd tab shows the command and Copy puts it on the '
      'clipboard', (tester) async {
    final clip = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') clip.add(call);
          return null;
        });
    await _open(tester);
    await tester.tap(find.text('rclone cmd'));
    await tester.pumpAndSettle();
    expect(find.textContaining('rclone copy'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Copy'));
    await tester.pumpAndSettle();
    expect(find.text('Copied'), findsOneWidget);
    expect(clip, isNotEmpty);
    expect(
      (clip.first.arguments['text'] as String).startsWith('rclone copy'),
      isTrue,
    );
  });

  testWidgets('Keep file details is offered for every mode with its plain '
      'help', (tester) async {
    await _open(tester);
    for (final mode in [null, 'Move', 'Sync', 'Two-way sync']) {
      if (mode != null) {
        await _toTop(tester);
        await tester.tap(find.text(mode));
        await tester.pumpAndSettle();
      }
      final keep = find.text(_keepLabel);
      await _scrollTo(tester, keep);
      expect(keep, findsOneWidget, reason: '$mode');
      expect(find.text(_keepHelp), findsOneWidget, reason: '$mode');
      expect(
        find.textContaining("Same as rclone's --metadata."),
        findsOneWidget,
        reason: '$mode',
      );
      expect(
        find.text('Use this choice for new tasks'),
        findsOneWidget,
        reason: '$mode',
      );
    }
  });

  testWidgets('a remembered default pre-ticks a new window, but editing an '
      'existing task shows its own value', (tester) async {
    SharedPreferences.setMockInitialValues({_keepKey: true});
    await _open(tester);
    await _scrollTo(tester, find.text(_keepLabel));
    expect(_boxFor(tester, _keepLabel).value, isTrue);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await _open(
      tester,
      isRunNow: false,
      editingExisting: true,
      initial: const TransferOptions(keepFileDetails: false),
    );
    await _scrollTo(tester, find.text(_keepLabel));
    expect(_boxFor(tester, _keepLabel).value, isFalse);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // The other direction: remembered off, the task itself on.
    SharedPreferences.setMockInitialValues({});
    await _open(
      tester,
      isRunNow: false,
      editingExisting: true,
      initial: const TransferOptions(keepFileDetails: true),
    );
    await _scrollTo(tester, find.text(_keepLabel));
    expect(_boxFor(tester, _keepLabel).value, isTrue);
  });

  testWidgets('Use this choice saves on or off on confirm, and Cancel saves '
      'nothing', (tester) async {
    await _open(tester);
    await _scrollTo(tester, find.text('Use this choice for new tasks'));
    expect(_boxFor(tester, _keepLabel).value, isFalse);
    await tester.tap(find.text(_keepLabel));
    await tester.tap(find.text('Use this choice for new tasks'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Run'));
    await tester.pumpAndSettle();

    var prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(_keepKey), isTrue);

    // A new window starts from the saved choice.
    await _open(tester);
    await _scrollTo(tester, find.text('Use this choice for new tasks'));
    expect(_boxFor(tester, _keepLabel).value, isTrue);
    // Choose off and remember that.
    await tester.tap(find.text(_keepLabel));
    await tester.tap(find.text('Use this choice for new tasks'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Run'));
    await tester.pumpAndSettle();
    prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(_keepKey), isFalse);

    // Tick both and cancel: nothing is saved.
    await _open(tester);
    await _scrollTo(tester, find.text('Use this choice for new tasks'));
    await tester.tap(find.text(_keepLabel));
    await tester.tap(find.text('Use this choice for new tasks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(_keepKey), isFalse);
  });

  testWidgets('the Keep file details row fits a 320px phone and both choices '
      'can be tapped', (tester) async {
    await _open(tester);
    tester.view.physicalSize = const Size(320, 750);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final keep = find.text(_keepLabel);
    final remember = find.text('Use this choice for new tasks');
    await _scrollTo(tester, keep);
    expect(keep.hitTestable(), findsOneWidget);
    await tester.tap(keep);
    await tester.pumpAndSettle();
    await _scrollTo(tester, find.text(_keepHelp));
    expect(find.text(_keepHelp).hitTestable(), findsOneWidget);
    expect(find.textContaining("Same as rclone's --metadata."), findsOneWidget);
    await _scrollTo(tester, remember);
    expect(remember.hitTestable(), findsOneWidget);
    await tester.tap(remember);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_boxFor(tester, _keepLabel).value, isTrue);
    expect(_boxFor(tester, 'Use this choice for new tasks').value, isTrue);
  });

  testWidgets('a confirmed window closes at once and saves while the store is '
      'slow', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = _SlowWriteStore();
    SharedPreferencesStorePlatform.instance = store;
    TransferOptions? result;
    await _open(tester, isRunNow: false, onResult: (r) => result = r);
    await _scrollTo(tester, find.text('Use this choice for new tasks'));
    await tester.tap(find.text(_keepLabel));
    await tester.tap(find.text('Use this choice for new tasks'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Run'));
    await tester.pumpAndSettle();

    // The window is final and the result delivered before the store answers;
    // there is no Cancel left to turn the confirmed window into a cancel.
    expect(find.text(_keepLabel), findsNothing);
    expect(result, isNotNull);
    expect(result!.keepFileDetails, isTrue);
    expect(store.wrote, isFalse);

    store.writeGate.complete();
    await tester.pumpAndSettle();
    expect(store.wrote, isTrue);
    expect(store.written, isTrue);
  });

  testWidgets('a failed remembered-default write does not lose the transfer', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = _SlowWriteStore(fail: true);
    SharedPreferencesStorePlatform.instance = store;
    TransferOptions? result;
    await _open(tester, isRunNow: false, onResult: (r) => result = r);
    await _scrollTo(tester, find.text('Use this choice for new tasks'));
    await tester.tap(find.text(_keepLabel));
    await tester.tap(find.text('Use this choice for new tasks'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Run'));
    await tester.pumpAndSettle();
    expect(find.text(_keepLabel), findsNothing);
    expect(result?.keepFileDetails, isTrue);

    store.writeGate.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a late load updates the visible box while the window is open', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = _SlowReadStore({'flutter.$_keepKey': true});
    SharedPreferencesStorePlatform.instance = store;
    addTearDown(() {
      if (!store.loadGate.isCompleted) store.loadGate.complete();
    });
    await _open(tester, isRunNow: false);
    await _scrollTo(tester, find.text(_keepLabel));
    expect(_boxFor(tester, _keepLabel).value, isFalse);

    store.loadGate.complete();
    await tester.pumpAndSettle();
    expect(_boxFor(tester, _keepLabel).value, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Run before a load sends exactly the value shown', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = _SlowReadStore({'flutter.$_keepKey': true});
    SharedPreferencesStorePlatform.instance = store;
    addTearDown(() {
      if (!store.loadGate.isCompleted) store.loadGate.complete();
    });
    TransferOptions? result;
    await _open(tester, isRunNow: false, onResult: (r) => result = r);
    await _scrollTo(tester, find.text(_keepLabel));
    expect(_boxFor(tester, _keepLabel).value, isFalse);
    await tester.tap(find.widgetWithText(FilledButton, 'Run'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.keepFileDetails, isFalse);

    // The saved on arrives after the window closed: the sent value stands.
    store.loadGate.complete();
    await tester.pumpAndSettle();
    expect(result!.keepFileDetails, isFalse);
  });

  testWidgets('Cancel and back with a pending load return nothing and leave '
      'the screen below open', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = _SlowReadStore({'flutter.$_keepKey': true});
    SharedPreferencesStorePlatform.instance = store;
    addTearDown(() {
      if (!store.loadGate.isCompleted) store.loadGate.complete();
    });
    final results = <TransferOptions?>[];
    await _open(tester, isRunNow: false, onResult: results.add);
    expect(find.text('screen below', skipOffstage: false), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(results, [null]);
    expect(find.text('screen below'), findsOneWidget);
    expect(find.text('Run'), findsNothing);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Run'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(results, [null, null]);
    expect(find.text('screen below'), findsOneWidget);
    expect(find.text('Run'), findsNothing);

    store.loadGate.complete();
    await tester.pumpAndSettle();
    expect(results, [null, null]);
    expect(find.text('screen below'), findsOneWidget);
  });

  testWidgets('double tapping Run confirms once and keeps the screen below '
      'open', (tester) async {
    final results = <TransferOptions?>[];
    await _open(tester, isRunNow: false, onResult: results.add);
    final run = find.widgetWithText(FilledButton, 'Run');
    await tester.tap(run);
    await tester.tap(run, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(results, hasLength(1));
    expect(results.single!.keepFileDetails, isFalse);
    expect(find.text('screen below'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed saved-default read opens a new window with off', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    SharedPreferencesStorePlatform.instance = _BrokenReadStore();
    TransferOptions? result;
    await _open(tester, isRunNow: false, onResult: (r) => result = r);
    await _scrollTo(tester, find.text(_keepLabel));
    expect(_boxFor(tester, _keepLabel).value, isFalse);
    await tester.tap(find.widgetWithText(FilledButton, 'Run'));
    await tester.pumpAndSettle();
    expect(result?.keepFileDetails, isFalse);
  });

  test(
    'a choice made while the saved default is still loading is kept',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = _SlowReadStore({'flutter.$_keepKey': true});
      SharedPreferencesStorePlatform.instance = store;
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(keepFileDetailsDefaultProvider.notifier);
      // The saved "on" arrives late; an explicit "off" chosen meanwhile stands.
      final saving = n.set(false);
      store.loadGate.complete();
      await saving;
      await pumpEventQueue();
      expect(c.read(keepFileDetailsDefaultProvider), isFalse);
    },
  );

  test(
    'remembered-default writes run in order so the newest choice wins',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = _FirstSlowWriteStore();
      SharedPreferencesStorePlatform.instance = store;
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(keepFileDetailsDefaultProvider.notifier);
      await pumpEventQueue();
      final first = n.set(true);
      await pumpEventQueue();
      expect(store.calls, 1);
      // Starts while the first write is still hanging in the store.
      final second = n.set(false);
      await pumpEventQueue();
      store.firstWriteGate.complete();
      await first;
      await second;
      final stored = await store.getAll();
      expect(stored['flutter.$_keepKey'], isFalse);
    },
  );
}

class _SlowWriteStore extends InMemorySharedPreferencesStore {
  _SlowWriteStore({this.fail = false}) : super.withData({});
  final bool fail;
  final writeGate = Completer<void>();
  bool wrote = false;
  Object? written;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    await writeGate.future;
    if (fail) throw StateError('write failed');
    wrote = true;
    written = value;
    return super.setValue(valueType, key, value);
  }
}

class _SlowReadStore extends InMemorySharedPreferencesStore {
  _SlowReadStore(super.data) : super.withData();
  final loadGate = Completer<void>();

  @override
  Future<Map<String, Object>> getAll() async {
    await loadGate.future;
    return super.getAll();
  }
}

class _BrokenReadStore extends InMemorySharedPreferencesStore {
  _BrokenReadStore() : super.empty();

  @override
  Future<Map<String, Object>> getAll() async => throw StateError('read failed');
}

class _FirstSlowWriteStore extends InMemorySharedPreferencesStore {
  _FirstSlowWriteStore() : super.withData({});
  final firstWriteGate = Completer<void>();
  int calls = 0;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    calls += 1;
    if (calls == 1) await firstWriteGate.future;
    return super.setValue(valueType, key, value);
  }
}
