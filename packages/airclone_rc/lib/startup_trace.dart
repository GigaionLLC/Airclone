import 'dart:developer' as developer;

/// Opt-in startup timings, stripped from release builds.
const startupTracing =
    !bool.fromEnvironment('dart.vm.product') &&
    bool.fromEnvironment('AIRCLONE_STARTUP_TRACE');

/// The clock of the marks, in microseconds. Frame timings have the same one.
int startupNow() => developer.Timeline.now;

/// Only pass fixed milestone names and numbers. Startup logs can be shared.
/// [at] is for something that is only known afterwards.
void startupMark(String milestone, {int? at}) {
  if (!startupTracing) return;
  final micros = at ?? startupNow();
  developer.Timeline.instantSync(milestone);
  // ignore: avoid_print
  print('airclone-startup $micros $milestone');
}
