{{flutter_js}}
{{flutter_build_config}}
_flutter.loader.load({
  // As in Flutter's own copy of this file: clears out an old offline copy of the page.
  serviceWorkerSettings: {
    serviceWorkerVersion: {{flutter_service_worker_version}}
  },
  config: {
    // The engine's fonts for other scripts and emoji come from Airclone, never
    // from Google. Relative, so it follows <base href> behind a sub path too.
    // tool/web_fonts.dart puts the files there and checks this line.
    fontFallbackBaseUrl: 'fallback-fonts/',
  },
});
