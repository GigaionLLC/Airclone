import 'package:airclone/src/state/windows_task_scheduler.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the default runner never reaches Task Scheduler from a test', () async {
    // On Windows the real one always answers something for this machine-wide
    // query, so an error naming the guard proves nothing was started.
    final result = await WindowsTaskScheduler().runForTest('schtasks', [
      '/Query',
    ]);
    expect(result.exitCode, isNot(0));
    expect(result.stderr, 'Not available in tests');
  });
}
