import 'package:airclone/src/state/column_widths.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('widths are remembered per remote, also after a restart', () async {
    SharedPreferences.setMockInitialValues({});
    final first = ProviderContainer();
    addTearDown(first.dispose);
    final widths = first.read(columnWidthsProvider.notifier);
    await widths.setAll('work:', 260);
    await widths.setWidth('work:', 1, 5000);
    await widths.setFitNames('box:', true);

    final second = ProviderContainer();
    addTearDown(second.dispose);
    second.read(columnWidthsProvider);
    await pumpEventQueue();
    final work = second.read(columnWidthsProvider.notifier).of('work:');
    expect(work.widthOf(0, standard: 200), 260);
    expect(work.widthOf(1, standard: 200), kColumnMaxWidth);
    expect(work.fitNames, isFalse);
    final box = second.read(columnWidthsProvider.notifier).of('box:');
    expect(box.fitNames, isTrue);
    expect(box.widthOf(0, standard: 200), 200);
  });

  test('a width set before the saved ones are read loses nothing', () async {
    SharedPreferences.setMockInitialValues({
      'column_view_widths_v1': '{"work:":{"all":300},"box:":{"all":"bad"}}',
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container
        .read(columnWidthsProvider.notifier)
        .setWidth('new:', 0, 150);
    final widths = container.read(columnWidthsProvider.notifier);
    expect(widths.of('work:').all, 300);
    expect(widths.of('box:').all, isNull);
    expect(widths.of('new:').widthOf(0, standard: 200), 150);
  });
}
