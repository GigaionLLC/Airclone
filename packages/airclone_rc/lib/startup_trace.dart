import 'dart:developer' as developer;

/// Opt-in startup timings, stripped from release builds.
const startupTracing =
    !bool.fromEnvironment('dart.vm.product') &&
    bool.fromEnvironment('AIRCLONE_STARTUP_TRACE');

/// Only pass fixed milestone names. Startup logs can be shared.
void startupMark(String milestone) {
  if (!startupTracing) return;
  final micros = developer.Timeline.now;
  developer.Timeline.instantSync(milestone);
  // ignore: avoid_print
  print('airclone-startup $micros $milestone');
}
