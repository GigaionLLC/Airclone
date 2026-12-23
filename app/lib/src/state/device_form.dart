import 'dart:ui' show FlutterView;

import 'package:flutter/widgets.dart'
    show WidgetsBinding, WidgetsBindingObserver;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'android_native.dart' show androidIsTelevision;
import 'host_platform.dart';

/// What kind of device the app is on, for settings that differ per device (the
/// Layout choice, see `app_layout.dart`).
///
/// This is NOT "how much room is there right now": a desktop window dragged
/// narrow is still [desktop]. The window's fit is a separate question, asked on
/// every resize; the form only changes when the device itself does, such as a
/// foldable being opened.
///
/// Names are part of stored preference keys, so renaming one loses the choice
/// saved under it.
enum DeviceForm {
  desktop,
  tablet,
  phone,
  tv,
  web;

  /// What the app calls the device it is on, such as "this phone". In a browser
  /// the files are those of the computer that serves the page.
  String get thisOne => switch (this) {
    tablet => 'this tablet',
    phone => 'this phone',
    tv => 'this TV',
    desktop || web => 'this computer',
  };

  /// [thisOne] as a heading.
  String get thisOneTitle => 'T${thisOne.substring(1)}';
}

/// A touch device whose screen is at least this wide on its SHORT side is a
/// tablet. The short side, because it does not change when the device turns.
const double kTabletShortestSide = 600;

/// Which [DeviceForm] this is. Pure - unit-tested.
///
/// [isWeb] is asked first because a browser is none of the host platforms
/// ([HostPlatform]), whatever device it runs on. [isMobile] is what
/// `isTouchPrimary` is built from, so tablet and phone are exactly the forms
/// with touch-first input. [shortestSide] is the SCREEN's, in logical pixels,
/// and only matters on a touch device; an unknown screen (0) reads as a phone,
/// the form that offers least.
DeviceForm resolveDeviceForm({
  required bool isWeb,
  required bool isMobile,
  required bool isTelevision,
  required double shortestSide,
}) {
  if (isWeb) return DeviceForm.web;
  if (isTelevision) return DeviceForm.tv;
  if (!isMobile) return DeviceForm.desktop;
  return shortestSide >= kTabletShortestSide
      ? DeviceForm.tablet
      : DeviceForm.phone;
}

/// The short side of the screen [view] is on, in logical pixels.
///
/// The screen and not the window: a tablet app in a third of a split screen is
/// still on a tablet, and must not start using the phone's saved choice.
double screenShortestSide(FlutterView view) {
  try {
    final display = view.display;
    final side = display.size.shortestSide / display.devicePixelRatio;
    if (side.isFinite && side > 0) return side;
  } catch (_) {
    // The engine has not reported a display for this view.
  }
  final side = view.physicalSize.shortestSide / view.devicePixelRatio;
  return side.isFinite ? side : 0;
}

/// Keeps the current [DeviceForm]. On a touch device it listens for screen
/// changes, because unfolding turns a phone into a tablet while the app runs.
///
/// Android reports the new screen when that happens. Flutter 3.47 on iOS sends
/// the screen's size only when the app starts, so there the form stays what it
/// was at launch.
class DeviceFormController extends Notifier<DeviceForm>
    with WidgetsBindingObserver {
  /// [isMobile] stands in for the host platform in tests, which only ever run
  /// on a desktop.
  DeviceFormController({bool? isMobile})
    : _isMobile = isMobile ?? HostPlatform.isMobile;

  final bool _isMobile;

  @override
  DeviceForm build() {
    // Nothing on the other forms depends on the screen, so do not listen to
    // every step of a desktop window resize.
    if (_isMobile) {
      final binding = WidgetsBinding.instance;
      binding.addObserver(this);
      ref.onDispose(() => binding.removeObserver(this));
    }
    return _resolve();
  }

  DeviceForm _resolve() => resolveDeviceForm(
    isWeb: HostPlatform.isWeb,
    isMobile: _isMobile,
    isTelevision: androidIsTelevision,
    shortestSide: _isMobile ? _shortestSide() : 0,
  );

  double _shortestSide() {
    final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
    return view == null ? 0 : screenShortestSide(view);
  }

  @override
  void didChangeMetrics() {
    // No view for a moment (the activity is being recreated) says nothing
    // about the device, so it must not turn a tablet into a phone.
    if (WidgetsBinding.instance.platformDispatcher.views.isEmpty) return;
    state = _resolve();
  }
}

/// The form of the device the app is running on.
final deviceFormProvider = NotifierProvider<DeviceFormController, DeviceForm>(
  DeviceFormController.new,
);
