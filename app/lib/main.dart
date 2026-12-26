import 'package:airclone_rc/startup_trace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import 'src/headless/cli_info.dart';
import 'src/headless/headless_runner.dart';
import 'src/state/android_native.dart';
import 'src/state/app_layout.dart';
import 'src/state/host_platform.dart';
import 'src/state/interface_scale.dart';
import 'src/state/local_locations.dart';
import 'src/state/look_intro.dart';
import 'src/state/mac_start.dart';
import 'src/state/settings_file.dart';
import 'src/state/window_backdrop.dart';
import 'src/ui/app.dart';
import 'src/ui/error_surface.dart';
import 'src/ui/popout_image_app.dart';
import 'src/headless/update_cli.dart';
import 'src/ui/input_log.dart';
import 'src/ui/licenses.dart';
import 'src/webui/web_font_licenses.dart';
import 'src/webui/webui_options.dart';
import 'src/webui/webui_runner.dart';

Future<void> main(List<String> args) async {
  startupMark('main');
  // Headless background entrypoint (`--run-task <id>` / `--run-due`), invoked by
  // the OS scheduler registrations. It boots the engine and runs saved tasks
  // with NO UI, so it must branch before any window/backdrop init: the
  // flutter_acrylic pre-frame backdrop sequence below has no window to tint here
  // and, on mobile, hangs before the first frame (see cc9d330 +
  // window_backdrop.dart). runHeadless owns its own binding init and exits the
  // process, so this never returns.
  // `--version` / `--help`: answered FIRST, before anything can fail. A user
  // asking what version they are running must not need a display, an engine, a
  // config, or a working install - and on Linux, asking used to abort on a
  // missing libGLESv2 because the window came first. Never returns.
  if (!HostPlatform.isWeb && isCliInfoInvocation(args)) {
    await runCliInfo(args);
  }
  // `--update`: fetch, verify and install a newer release, then exit. Before the
  // headless runner and the Web UI for the same reason --version is before
  // everything: it is a whole invocation, not a mode of the app.
  if (!HostPlatform.isWeb && isUpdateInvocation(args)) {
    await runUpdateCliAndExit(args);
  }
  if (isHeadlessInvocation(args)) {
    return runHeadless(args);
  }
  // Web UI host (`--webui`): boot the engine and serve this app's web build to
  // browsers instead of opening a window. Branches here for the same reasons as
  // the headless runner above — it owns its own binding init, never calls
  // runApp, and must not touch the pre-frame backdrop sequence — and it never
  // returns. The `!HostPlatform.isWeb` guard is a compile-time constant, so in
  // the browser build this branch and the server behind it are eliminated
  // entirely: the page you are looking at cannot also be the thing serving it.
  if (!HostPlatform.isWeb && isWebUiInvocation(args)) {
    return runWebUi(args);
  }
  // Desktop gets Airclone's own Interface size (issue #32): a binding that can
  // scale the whole window. It has to be the FIRST binding, so it replaces the
  // plain one here rather than wrapping it. The size is read before anything
  // paints, so the window never shows at the wrong size first. Phones follow
  // the system display size; the browser has its own zoom.
  ScaledFlutterBinding? scaled;
  if (!HostPlatform.isWeb &&
      (HostPlatform.isWindows ||
          HostPlatform.isMacOS ||
          HostPlatform.isLinux)) {
    // Binding first: reading the saved size needs the plugin channels. Null
    // when a test harness installed its own binding before main() ran: then
    // that one is used, unscaled.
    scaled = ScaledFlutterBinding.ensureInitialized();
    if (scaled == null) WidgetsFlutterBinding.ensureInitialized();
  } else {
    WidgetsFlutterBinding.ensureInitialized();
  }
  // Before any window of ours is built, a pop-out included.
  startupMark('binding initialized');
  await macPluginsReady();
  startupMark('mac plugins ready');
  installVisibleErrorWidget();
  registerAppLicenses();
  if (HostPlatform.isWeb) registerWebFontLicenses();
  // Pop-out image sub-window (desktop only). desktop_multi_window spins up a
  // SECOND FlutterEngine in THIS process for each popped-out image; that engine
  // re-runs main(), but its payload arrives via the plugin channel
  // (WindowController.fromCurrentEngine().arguments), NOT argv — so it never
  // trips the argv-based headless check above, and the PRIMARY window (empty
  // arguments) simply falls through to the normal launch. This branch must run
  // BEFORE MediaKit/backdrop/Android-init/ProviderScope: a pop-out is a bare
  // image viewer that reuses this process's rcd (via the URL + auth header
  // baked into its args) and needs none of that init. It must never call
  // exit()/quit() — see popout_image_app.dart. Guarded to desktop so mobile
  // never touches the plugin channel.
  if (HostPlatform.isWindows || HostPlatform.isMacOS || HostPlatform.isLinux) {
    final popoutArgs = await readPopoutImageArgs();
    if (popoutArgs != null) {
      scaled?.scale = await loadInitialInterfaceScale();
      runApp(PopoutImageApp(args: popoutArgs));
      return;
    }
  }
  // Before anything reads a setting: a damaged file must not stop the app. Not
  // in a pop-out, which leaves that to the window it came from.
  startupMark('popout checked');
  final settingsStart = await openSettings();
  startupMark('settings opened');
  scaled?.scale = await loadInitialInterfaceScale();
  startupMark('interface size loaded');
  MediaKit.ensureInitialized(); // libmpv backend for video/audio previews
  startupMark('media kit initialized');
  // Android: resolve the real shared-storage root (multi-user aware) before
  // the location providers build. No-op elsewhere.
  await initAndroidStorageRoot();
  // Android: TV or not, which decides the shell. No-op elsewhere.
  await initAndroidIsTelevision();
  // iOS: resolve the app's Documents directory, which is the whole of "local"
  // there. Same reason as above - the location providers stay synchronous.
  await initIosDocumentsRoot();
  startupMark('device paths and form loaded');
  if (HostPlatform.isWindows || HostPlatform.isMacOS || HostPlatform.isLinux) {
    // Prepare the window-effect plugin and apply the saved backdrop (if any)
    // before the first frame so there's no flash. Desktop only: on mobile the
    // acrylic plugin would hang the app before the first frame (see
    // window_backdrop.dart), and there is no window to tint anyway.
    await initWindowBackdrop();
    await applyWindowBackdrop(await loadSavedBackdrop());
  }
  startupMark('backdrop prepared');
  // --log-input: report every key event and where focus is, for working out
  // why a machine cannot type. Watches only; never consumes an event.
  if (inputLoggingRequested(args)) startInputLogging();
  // The chosen layout has to be known before the first frame, or the window
  // would open in one layout and change to another.
  final layoutPreferences = await loadLayoutPreferences();
  startupMark('layout loaded');
  // Whether this is a new install has to be known before anything is stored.
  // When the stored ones cannot be read that is not known, and nobody is asked.
  final lookStart = settingsStart.stored
      ? await startLookIntro(layoutPreferences)
      : null;
  startupMark('runApp');
  if (startupTracing) {
    WidgetsBinding.instance.waitUntilFirstFrameRasterized.then((_) {
      startupMark('first frame rasterized');
    });
  }
  runApp(
    ProviderScope(
      overrides: [
        layoutPreferencesProvider.overrideWithValue(layoutPreferences),
        lookStartProvider.overrideWithValue(lookStart),
        settingsStartProvider.overrideWithValue(settingsStart),
      ],
      child: const AircloneApp(),
    ),
  );
}
