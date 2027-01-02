import 'dart:io' show exit;

import 'package:airclone_rc/startup_trace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import 'src/assistant/host.dart';
import 'src/headless/cli_info.dart';
import 'src/headless/headless_runner.dart';
import 'src/state/android_native.dart';
import 'src/state/app_layout.dart';
import 'src/state/engine_controller.dart';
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
import 'src/ui/startup_content_trace.dart';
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
    EngineController.unattended = true;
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
    EngineController.unattended = true;
    return runWebUi(args);
  }
  // Started by a program that wants to ask Airclone something: the ordinary app
  // with its window not shown, see assistant/host.dart. The build that has no
  // such access must not stay behind unseen.
  final assistantHost = args.contains(kAssistantHostFlag);
  if (assistantHost && !assistantPossibleHere) exit(4);
  // The hidden host answers CLI/MCP calls: it must not wait on a question or
  // start a download in the background of its start.
  if (assistantHost) EngineController.unattended = true;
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
  // Settings recovery has finished. These jobs can run together, but the
  // first frame must know the real layout, interface size and device roots.
  final (layoutPreferences, initialScale, _, _) = await (
    loadLayoutPreferences().then((prefs) {
      startupMark('layout loaded');
      return prefs;
    }),
    scaled == null ? Future<double?>.value() : loadInitialInterfaceScale(),
    _prepareDeviceRoots(),
    _prepareWindowBackdrop(),
  ).wait;
  if (scaled != null && initialScale != null) scaled.scale = initialScale;
  startupMark('interface size loaded');

  if (HostPlatform.isWeb) {
    MediaKit.ensureInitialized();
    startupMark('media kit initialized');
  } else {
    // The first browse frame contains no media player. Register before
    // runApp so this runs before the post-frame engine bootstrap.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      MediaKit.ensureInitialized();
      startupMark('media kit initialized');
    });
  }
  // --log-input: report every key event and where focus is, for working out
  // why a machine cannot type. Watches only; never consumes an event.
  if (inputLoggingRequested(args)) startInputLogging();
  // Whether this is a new install has to be known before anything is stored.
  // When the stored ones cannot be read that is not known, and nobody is asked.
  final lookStart = settingsStart.stored
      ? await startLookIntro(layoutPreferences)
      : null;
  startupMark('runApp');
  if (startupTracing) {
    traceStartupFrames();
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
        if (assistantHost) hiddenTrayOverride,
      ],
      child: assistantPossibleHere
          ? AssistantHost(hidden: assistantHost, child: const AircloneApp())
          : const AircloneApp(),
    ),
  );
}

Future<void> _prepareDeviceRoots() async {
  // Android needs the real multi-user storage root and the TV form. iOS
  // supplies its own Documents root. The providers reading them are synchronous.
  await Future.wait<void>([
    initAndroidStorageRoot(),
    initAndroidIsTelevision(),
    initIosDocumentsRoot(),
  ]);
  startupMark('device paths and form loaded');
}

Future<void> _prepareWindowBackdrop() async {
  if (HostPlatform.isDesktop) {
    // Initialize the plugin and read its setting independently. Apply the
    // backdrop before exposing the window to avoid flashing the default.
    final (_, backdrop) = await (
      initWindowBackdrop(),
      loadSavedBackdrop(),
    ).wait;
    await applyWindowBackdrop(backdrop);
  }
  startupMark('backdrop prepared');
}
