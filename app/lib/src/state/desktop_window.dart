/// The desktop runners' own window channel (#54): hide and show the main
/// window, ask whether this launch should start hidden in the tray, whether a
/// tray host exists at all (Linux), the sign-in launch entry on Windows and
/// macOS, and on Windows a title bar that Airclone draws itself (use
/// `title_bar.dart` for that).
///
/// Implemented by hand in each runner, not by a plugin:
///   * windows/runner/flutter_window.cpp
///   * linux/runner/my_application.cc
///   * macos/Runner/MainFlutterWindow.swift
///
/// Every call is failure-tolerant. A runner that does not answer (mobile, the
/// web, a pop-out image window's engine, a test) reads as "no tray, start
/// visible, no autostart", which is exactly the behaviour Airclone had before
/// any of this existed.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class DesktopWindow {
  DesktopWindow._();

  static const MethodChannel _channel = MethodChannel('airclone/window');

  static Future<void> Function()? _onCloseRequested;
  static bool _handlerInstalled = false;

  /// Hide the main window. The process, engine and every transfer carry on.
  static Future<void> hide() => _call<void>('hide');

  /// Show the main window again and bring it to the front.
  static Future<void> show() => _call<void>('show');

  /// Bring the window up for a question. A hidden one comes up small and does
  /// not count as opened: `untilShown` is not answered. True when it is small,
  /// null when it cannot be shown.
  static Future<bool?> showQuestion() => _call<bool>('showQuestion');

  /// Hide the window if it still is small. True when it was.
  static Future<bool> endQuestion() async =>
      await _call<bool>('endQuestion') ?? false;

  /// True when the runner was started with `--tray` (or, on macOS, as a login
  /// item): the window stays hidden until the user opens it from the tray.
  static Future<bool> startedHidden() async =>
      await _call<bool>('startedHidden') ?? false;

  /// Whether a tray icon would actually be seen. Always true on Windows and
  /// macOS. On Linux it asks the session bus for a StatusNotifier host: stock
  /// GNOME has none, and hiding a window there would strand it.
  static Future<bool> trayHostAvailable() async =>
      await _call<bool>('trayHostAvailable') ?? false;

  /// True while the system is logging off, restarting or shutting down, or (on
  /// Windows) an installer is closing apps. A quit that arrives then must not
  /// wait on a question that can be skipped. Linux cannot tell, and reads false.
  static Future<bool> sessionEnding() async =>
      await _call<bool>('sessionEnding') ?? false;

  /// macOS: route the window's close button to [onCloseRequested] instead of
  /// closing (which there quits the app). Ignored elsewhere, where the close
  /// already arrives as an exit request Dart can answer.
  static Future<void> setInterceptClose(bool intercept) =>
      _call<void>('setInterceptClose', intercept);

  /// Windows: hide on minimize while a tray icon can bring the window back.
  static Future<void> setMinimizeToTray(bool enabled) =>
      _call<void>('setMinimizeToTray', enabled);

  /// Windows (Run key) and macOS 13+ (SMAppService): whether Airclone starts
  /// at sign-in. Null when the runner cannot do it here.
  static Future<bool?> nativeAutostartEnabled() =>
      _call<bool>('autostartEnabled');

  /// Turns the native sign-in launch on or off. Returns the state the OS
  /// reports afterwards, or null when it could not be changed.
  static Future<bool?> setNativeAutostart(bool enabled) =>
      _call<bool>('setAutostart', enabled);

  /// macOS: the window's close button was pressed while close is intercepted.
  static void onCloseRequested(Future<void> Function()? handler) {
    _onCloseRequested = handler;
    _listen();
  }

  static void _listen() {
    if (_handlerInstalled) return;
    _handlerInstalled = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'closeRequested':
          await _onCloseRequested?.call();
        case 'titleBarState':
          final said = call.arguments;
          if (said is Map) _onTitleBarState?.call(said);
      }
      return null;
    });
  }

  // -- Windows: the title bar ---------------------------------------------

  static void Function(Map<Object?, Object?> said)? _onTitleBarState;

  /// What the window is like now, whenever that changes while the title bar is
  /// ours.
  static void onTitleBarState(
    void Function(Map<Object?, Object?> said)? handler,
  ) {
    _onTitleBarState = handler;
    if (handler != null) _listen();
  }

  /// Takes the title bar away from Windows, or gives it back. Answers what the
  /// window is like now, or null when the runner cannot do it.
  static Future<Map<Object?, Object?>?> setTitleBar(bool ours) async {
    final said = await _call<Object>('setTitleBar', ours);
    return said is Map ? said : null;
  }

  /// Left, top, right and bottom, in physical pixels of the Flutter view.
  static Future<void> setTitleBarRegions({
    required Int32List drag,
    required Int32List maximize,
  }) => _call<void>('setTitleBarRegions', {'drag': drag, 'max': maximize});

  /// Has to follow every change of the window's material, which decides how the
  /// frame is drawn.
  static Future<void> setTitleBarGlass(bool on) =>
      _call<void>('setTitleBarGlass', on);

  /// The same as the buttons of an ordinary title bar: a close, for one, still
  /// arrives as an exit request.
  static Future<void> minimize() => _call<void>('minimize');
  static Future<void> toggleMaximize() => _call<void>('toggleMaximize');
  static Future<void> close() => _call<void>('close');

  static Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('airclone/window $method failed: ${e.message}');
      return null;
    }
  }
}
