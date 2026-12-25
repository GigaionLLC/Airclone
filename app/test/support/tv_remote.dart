/// The whole app as a television starts it, and a remote control: arrow keys,
/// OK, Back, Menu and the media keys. There is no way to tap in here on purpose.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:airclone/src/state/android_native.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/ui/explorer/explorer_tv_parts.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/touch.dart' show textEditingHasFocus;
import 'package:airclone/src/ui/tv.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'explorer_shot.dart';
import 'shell_harness.dart';

/// With `--dart-define=shots=true` the walks leave pictures behind.
const tvShots = bool.fromEnvironment('shots');

/// The key maps of Flutter differ per platform, and this is the one a
/// television has.
final tvPlatform = TargetPlatformVariant.only(TargetPlatform.android);

const kTvScreen = Size(960, 540);

Map<String, dynamic> tvEntry(String path, {bool dir = false, int? size}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : size ?? 734003200,
  'ModTime': '2026-11-15T10:20:00Z',
};

Map<String, List<Map<String, dynamic>>> tvFolders() => {
  '': [
    tvEntry('Films', dir: true),
    tvEntry('Holiday photos', dir: true),
    tvEntry('Nothing yet', dir: true),
    tvEntry('Budget 2026.xlsx', size: 25600),
    for (var i = 1; i <= 40; i++) tvEntry('Meeting notes $i.md', size: 2048),
  ],
  'Films': [
    tvEntry('Films/A quiet film.mp4'),
    tvEntry('Films/Another film with a very long name that goes on.mkv'),
    tvEntry('Films/Third film.mp4'),
  ],
  'Holiday photos': [
    for (var i = 1; i <= 23; i++)
      tvEntry('Holiday photos/Beach $i.txt', size: 4096),
  ],
  'Nothing yet': [],
};

class TvRemote {
  TvRemote._(this.t, this.screen);
  final WidgetTester t;
  final Size screen;

  /// Starts the app cold, in the Explorer layout unless [layout] says another.
  static Future<TvRemote> start(
    WidgetTester t, {
    Map<String, Object> prefs = const {},
    Brightness brightness = Brightness.dark,
    double text = 1,
    AppLayout layout = AppLayout.explorer,
    Size screen = kTvScreen,
    ShellClient? client,
    List<Override> overrides = const [],
  }) async {
    androidIsTelevision = true;
    addTearDown(() => androidIsTelevision = false);
    if (tvShots) {
      await loadExplorerFonts();
    } else {
      await _loadFont();
    }
    // Settings asks for a folder of the system. A picture runs in real time, so
    // without an answer that would fail in the middle of it.
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) => Completer<Object?>().future,
    );
    await pumpApp(
      t,
      prefs: {
        'layout_tv': layout.name,
        'show_experimental_layouts': true,
        ...prefs,
      },
      client: client,
      overrides: overrides,
    );
    t.view.physicalSize = screen;
    t.platformDispatcher.textScaleFactorTestValue = text;
    t.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    final r = TvRemote._(t, screen);
    r.client.folders = tvFolders();
    await r.settle();
    return r;
  }

  /// The one of flutter_test is twice as wide as any real one.
  static Future<void> _loadFont() async {
    final file =
        Directory.fromUri(
          File(
            Platform.resolvedExecutable,
          ).parent.parent.parent.uri.resolve('material_fonts/'),
        ).listSync().whereType<File>().firstWhere(
          (f) => f.path.toLowerCase().endsWith('roboto-regular.ttf'),
        );
    final bytes = ByteData.sublistView(file.readAsBytesSync());
    for (final family in [
      'Segoe UI',
      'Segoe UI Variable Text',
      'SF Pro Text',
      'Adwaita Sans',
      'Roboto',
    ]) {
      await (FontLoader(family)..addFont(Future.value(bytes))).load();
    }
  }

  ProviderContainer get container =>
      ProviderScope.containerOf(t.element(find.byType(HomeScreen)));
  ShellClient get client =>
      container.read(engineControllerProvider).client! as ShellClient;
  BrowserState get pane =>
      container.read(paneProvider(container.read(activePaneProvider)));

  /// Not pumpAndSettle: a spinner never ends.
  Future<void> settle([int frames = 6]) async {
    for (var i = 0; i < frames; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(t.takeException(), isNull);
  }

  // ---- The keys ----

  Future<void> press(LogicalKeyboardKey key, [int times = 1]) async {
    for (var i = 0; i < times; i++) {
      await t.sendKeyEvent(key);
      await settle();
      expectFocus('after ${key.debugName}');
    }
  }

  Future<void> up([int n = 1]) => press(LogicalKeyboardKey.arrowUp, n);
  Future<void> down([int n = 1]) => press(LogicalKeyboardKey.arrowDown, n);
  Future<void> left([int n = 1]) => press(LogicalKeyboardKey.arrowLeft, n);
  Future<void> right([int n = 1]) => press(LogicalKeyboardKey.arrowRight, n);

  /// The middle button.
  Future<void> ok() => press(LogicalKeyboardKey.select);
  Future<void> menu() => press(LogicalKeyboardKey.contextMenu);

  Future<void> holdOk() async {
    await t.sendKeyDownEvent(LogicalKeyboardKey.select);
    // As a remote does while a button is down.
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 50));
      if (i >= 8) await t.sendKeyRepeatEvent(LogicalKeyboardKey.select);
    }
    await t.sendKeyUpEvent(LogicalKeyboardKey.select);
    await settle();
    expectFocus('after holding OK');
  }

  /// False when it left the app.
  Future<bool> back() async {
    var left = false;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        left |= call.method == 'SystemNavigator.pop';
        return null;
      },
    );
    await t.binding.handlePopRoute();
    await settle();
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    );
    if (!left) expectFocus('after Back');
    return !left;
  }

  // ---- The focus ----

  /// What has the focus, as a screen reader would say it.
  String get at {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return 'nowhere';
    final item = context.findAncestorWidgetOfExactType<ExplorerTvItem>();
    if (item != null) return item.label;
    if (textEditingHasFocus()) return 'a text field';
    final words = <String>[];
    void read(Element e) {
      if (e.widget case Text(:final data?)) words.add(data);
      e.visitChildren(read);
    }

    context.visitChildElements(read);
    return words.join(' ');
  }

  Rect get rect {
    final box =
        FocusManager.instance.primaryFocus!.context!.findRenderObject()!
            as RenderBox;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// Something has the focus, all of it is on the screen, and the ring is
  /// around that and nothing else.
  void expectFocus(String when) {
    final node = FocusManager.instance.primaryFocus;
    expect(node, isNotNull, reason: 'no focus $when');
    expect(node, isNot(isA<FocusScopeNode>()), reason: 'no focus $when');
    final here = rect;
    final why = '"$at" at $here $when';
    expect(here.width, greaterThan(10), reason: why);
    expect(
      here.top >= -.5 &&
          here.bottom <= screen.height + .5 &&
          here.left >= -.5 &&
          here.right <= screen.width + .5,
      isTrue,
      reason: 'out of sight: $why',
    );
    final rings = find
        .byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).border?.top.width == 3 &&
              (w.decoration as BoxDecoration).borderRadius ==
                  BorderRadius.circular(10),
        )
        .evaluate()
        .where((e) => e.findAncestorWidgetOfExactType<TvFocusOverlay>() != null)
        .map((e) {
          final box = e.renderObject! as RenderBox;
          return box.localToGlobal(Offset.zero) & box.size;
        })
        .toList();
    expect(rings, hasLength(1), reason: 'the ring: $why');
    expect(
      (rings.single.center - here.center).distance,
      lessThan(1),
      reason: 'the ring is at ${rings.single}: $why',
    );
  }

  /// Goes to the thing called [label] with the arrows alone, the way a person
  /// would: whichever way it is further off first, and the other way when that
  /// does not help.
  Future<void> goTo(Pattern label, {int most = 80}) async {
    bool there() => at.startsWith(label);
    var stuck = 0;
    for (var i = 0; i < most && !there(); i++) {
      final target = _find(label);
      final before = rect;
      final LogicalKeyboardKey key;
      if (target == null) {
        // Further down than what is built.
        key = LogicalKeyboardKey.arrowDown;
      } else {
        final d = target.center - before.center;
        final beside = before.top < target.bottom && target.top < before.bottom;
        final vertical = beside ? stuck.isOdd : stuck.isEven;
        key = vertical
            ? (d.dy > 0
                  ? LogicalKeyboardKey.arrowDown
                  : LogicalKeyboardKey.arrowUp)
            : (d.dx > 0
                  ? LogicalKeyboardKey.arrowRight
                  : LogicalKeyboardKey.arrowLeft);
      }
      final node = FocusManager.instance.primaryFocus;
      await press(key);
      // The next row of a list that scrolls can be in the very same place.
      stuck = rect == before && FocusManager.instance.primaryFocus == node
          ? stuck + 1
          : 0;
    }
    expect(there(), isTrue, reason: '"$label" not reached, but "$at"');
  }

  Rect? _find(Pattern label) {
    final e = find
        .byWidgetPredicate(
          (w) =>
              w is ExplorerTvItem && w.label.startsWith(label) ||
              w is Text && (w.data?.startsWith(label) ?? false),
        )
        .evaluate()
        .lastOrNull;
    final box = e?.renderObject;
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// Everything the focus can go to by [key] from here, in order.
  Future<List<String>> walk(LogicalKeyboardKey key, {int most = 60}) async {
    final seen = <String>[at];
    for (var i = 0; i < most; i++) {
      final node = FocusManager.instance.primaryFocus;
      await press(key);
      if (FocusManager.instance.primaryFocus == node) break;
      seen.add(at);
    }
    return seen;
  }

  Future<void> shot(String name) async {
    if (!tvShots) return;
    await settle();
    // ignore: invalid_use_of_protected_member
    final layer = t.binding.renderViews.first.layer! as OffsetLayer;
    await t.runAsync(() async {
      final image = await layer.toImage(Offset.zero & screen);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      File('build/explorer_shots/tv/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
  }
}

/// Takes the app down, and gives what is still counting the time to end.
Future<void> endTv(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 5));
}
