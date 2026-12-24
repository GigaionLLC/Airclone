// The start file of the app for the App Store pictures (ios-screenshots.yml).
//
// It is the real app and not a test: this only puts the settings and the made-up
// clouds in place, starts the app's own main(), and then listens on this machine
// for "tap this", so that tool/ios_store_tour.py can walk through it while
// `simctl io screenshot` takes the pictures.
//
// Why not integration_test: its binding draws the frames itself, and the views
// with thumbnails hung in it for hours. Nothing is between the app and the
// screen here. Why no taps from outside: simctl cannot tap.
//
// Only for a simulator, whose apps can read this Mac's /tmp and be reached on
// its 127.0.0.1. No released build contains this file.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:airclone/main.dart' as app;
import 'package:airclone/src/state/build_flavor.dart';

/// Where tool/ios_store_tour.py puts what this run starts with: `prefs.json`,
/// `rclone.conf` and `device/`, the files that are "On My Device".
const _seed = '/tmp/airclone-tour';
const _port = 8765;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIosAppStoreBuild) {
    throw StateError(
      'Build with --dart-define=AIRCLONE_IOS_STORE=true: pictures for the App '
      'Store have to be of the app that is in it.',
    );
  }
  await _putInPlace();
  WidgetsBinding.instance.addObserver(_Events());
  await _listen();
  await app.main(const []);
}

Future<void> _putInPlace() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.clear();
  final settings =
      jsonDecode(File('$_seed/prefs.json').readAsStringSync()) as Map;
  for (final MapEntry(:key as String, :value) in settings.entries) {
    await switch (value) {
      final bool v => prefs.setBool(key, v),
      final int v => prefs.setInt(key, v),
      final double v => prefs.setDouble(key, v),
      _ => prefs.setString(key, value as String),
    };
  }
  final support = await getApplicationSupportDirectory();
  support.createSync(recursive: true);
  File('$_seed/rclone.conf').copySync('${support.path}/rclone.conf');

  final documents = await getApplicationDocumentsDirectory();
  for (final old in documents.listSync()) {
    old.deleteSync(recursive: true);
  }
  final device = Directory('$_seed/device');
  if (!device.existsSync()) return;
  for (final e in device.listSync(recursive: true)) {
    final to = documents.path + e.path.substring(device.path.length);
    if (e is Directory) {
      Directory(to).createSync(recursive: true);
    } else if (e is File) {
      File(to).parent.createSync(recursive: true);
      e.copySync(to);
      File(to).setLastModifiedSync(e.lastModifiedSync());
    }
  }
}

// -- What tool/ios_store_tour.py asks ----------------------------------------

Future<void> _listen() async {
  final server = await HttpServer.bind(
    InternetAddress.loopbackIPv4,
    _port,
    shared: true,
  );
  server.listen((request) async {
    Object? answer;
    try {
      answer = await _answer(request.uri.path, request.uri.queryParameters);
    } catch (e) {
      answer = {'error': '$e'};
    }
    request.response
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(answer));
    await request.response.close();
  });
}

Future<Object?> _answer(String what, Map<String, String> ask) async {
  switch (what) {
    case '/state':
      return _state(open: ask['open'] == '1');
    case '/tap' || '/hold':
      final at = _find(ask);
      if (at == null) return {'found': false};
      await _press(at, hold: what == '/hold');
      // A tablet opens a file with the second tap.
      if (ask['twice'] == '1') await _press(at);
      return {'found': true, 'x': at.dx, 'y': at.dy};
    case '/at':
      await _press(Offset(_number(ask['x']), _number(ask['y'])));
      return {'found': true};
    case '/drag':
      await _drag(
        Offset(_number(ask['x']), _number(ask['y'])),
        Offset(_number(ask['dx']), _number(ask['dy'])),
      );
      return {'found': true};
  }
  return {'error': 'unknown: $what'};
}

double _number(String? text) => double.parse(text ?? '0');

typedef _Seen = ({String kind, String text, Rect rect, bool open});

/// Everything on screen with words to it. Pages behind another one are left out,
/// and [_Seen.open] is false for what something else covers, if [open] asks.
List<_Seen> _all({void Function(Element)? also, bool open = true}) {
  final seen = <_Seen>[];
  void look(Element e) {
    also?.call(e);
    final found = switch (e.widget) {
      final RichText w => ('text', w.text.toPlainText()),
      final Tooltip w when w.message != null => ('tip', w.message!),
      Widget(key: ValueKey<String>(:final value)) => ('key', value),
      final Semantics w when w.properties.label != null => (
        'label',
        w.properties.label!,
      ),
      _ => null,
    };
    if (found != null) {
      final box = e.renderObject;
      if (box is RenderBox && box.attached && box.hasSize) {
        final rect = box.localToGlobal(Offset.zero) & box.size;
        seen.add((
          kind: found.$1,
          text: found.$2,
          rect: rect,
          open: open && _isOpen(box, rect.center),
        ));
      }
    }
    e.debugVisitOnstageChildren(look);
  }

  WidgetsBinding.instance.rootElement?.debugVisitOnstageChildren(look);
  return seen;
}

/// Whether a finger at [at] reaches [box] or something in it.
bool _isOpen(RenderBox box, Offset at) {
  final view = WidgetsBinding.instance.platformDispatcher.implicitView!;
  final hit = HitTestResult();
  WidgetsBinding.instance.hitTestInView(hit, at, view.viewId);
  return hit.path.any((entry) {
    Object? target = entry.target;
    while (target is RenderObject) {
      if (target == box) return true;
      target = target.parent;
    }
    return false;
  });
}

/// The middle of what `text`, `tip`, `key` or `label` names: exactly, or else
/// by how it begins. `n` is which one of several.
Offset? _find(Map<String, String> ask) {
  final n = int.parse(ask['n'] ?? '0');
  for (final kind in const ['text', 'tip', 'key', 'label']) {
    final wanted = ask[kind];
    if (wanted == null) continue;
    final there = _all().where((s) => s.kind == kind && s.open).toList();
    for (final fits in <bool Function(String)>[
      (t) => t == wanted,
      (t) => t.startsWith(wanted),
    ]) {
      final found = there.where((s) => fits(s.text)).toList();
      if (n < found.length) return found[n].rect.center;
    }
  }
  return null;
}

Map<String, Object?> _state({required bool open}) {
  var busy = 0;
  var pictures = 0;
  final all = _all(
    open: open,
    also: (e) {
      final w = e.widget;
      if (w is ProgressIndicator && w.value == null) busy++;
      if (w is RawImage && w.image != null) pictures++;
    },
  );
  final view = WidgetsBinding.instance.platformDispatcher.implicitView!;
  final size = view.physicalSize / view.devicePixelRatio;
  return {
    'width': size.width,
    'height': size.height,
    'busy': busy,
    'pictures': pictures,
    if (open) 'events': _Events.seen,
    'seen': [
      for (final s in all)
        [
          s.kind,
          s.text,
          s.rect.left.round(),
          s.rect.top.round(),
          s.rect.width.round(),
          s.rect.height.round(),
          s.open,
        ],
    ],
  };
}

/// What the system tells the app about its window, for whoever wonders why a menu
/// went away.
class _Events with WidgetsBindingObserver {
  static final seen = <String>[];

  static void _add(String what) =>
      seen.add('${_time.elapsedMilliseconds} $what');

  @override
  void didChangeMetrics() {
    final v = WidgetsBinding.instance.platformDispatcher.implicitView!;
    _add(
      'metrics ${v.physicalSize} padding ${v.viewPadding} insets ${v.viewInsets}',
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _add(state.name);
}

// -- A finger ----------------------------------------------------------------

int _pointer = 9000;
final _time = Stopwatch()..start();

Future<void> _press(Offset at, {bool hold = false}) =>
    _finger(at, [at], hold ? 900 : 70);

Future<void> _drag(Offset from, Offset by) =>
    _finger(from, [for (var i = 1; i <= 20; i++) from + by * (i / 20)], 16);

Future<void> _finger(Offset from, List<Offset> way, int each) async {
  final pointer = _pointer++;
  final view = WidgetsBinding.instance.platformDispatcher.implicitView!.viewId;
  void send(PointerEvent e) => GestureBinding.instance.handlePointerEvent(e);
  send(
    PointerDownEvent(
      viewId: view,
      timeStamp: _time.elapsed,
      pointer: pointer,
      position: from,
    ),
  );
  var last = from;
  for (final to in way) {
    await Future<void>.delayed(Duration(milliseconds: each));
    if (to != last) {
      send(
        PointerMoveEvent(
          viewId: view,
          timeStamp: _time.elapsed,
          pointer: pointer,
          position: to,
          delta: to - last,
        ),
      );
    }
    last = to;
  }
  send(
    PointerUpEvent(
      viewId: view,
      timeStamp: _time.elapsed,
      pointer: pointer,
      position: last,
    ),
  );
}
