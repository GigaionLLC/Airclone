import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_form.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

/// Thirty files each for a, b and c, in name order.
class _Client implements RcloneClient {
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async => method == 'operations/list'
      ? {
          'list': [
            for (final l in ['a', 'b', 'c'])
              for (var i = 10; i < 40; i++)
                {'Name': '$l$i.txt', 'Path': '$l$i.txt', 'IsDir': false},
          ],
        }
      : const {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeEngine extends EngineController {
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _Client());
  @override
  Future<void> bootstrap() async {}
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final skin in Skin.values) {
    testWidgets('typing a letter brings its first row into view, and moves '
        'nothing when it already is (${skin.name})', (tester) async {
      tester.view
        ..physicalSize = const Size(1400, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [engineControllerProvider.overrideWith(_FakeEngine.new)],
          child: MaterialApp(
            theme: AppTheme.build(skin, Brightness.light),
            home: const HomeScreen(),
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomeScreen)),
      );
      await container
          .read(browserAProvider.notifier)
          .open(const Remote(name: 'gd', type: 'drive', fs: 'gd:'));
      await tester.pump(const Duration(seconds: 1));

      Future<void> type(LogicalKeyboardKey key, {String? character}) async {
        await tester.sendKeyEvent(key, character: character);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1)); // scroll + typing pause
      }

      ScrollPosition scrollPosition() => tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(ExplorerFileArea),
                  matching: find.byWidgetPredicate(
                    (w) =>
                        w is Scrollable &&
                        w.axisDirection == AxisDirection.down,
                  ),
                )
                .first,
          )
          .position;
      final sizing = ExplorerSizing.of(
        tester.element(find.byType(ExplorerFileArea)),
      );
      final rowHeight = sizing.row > sizing.textRow
          ? sizing.row
          : sizing.textRow;
      await type(LogicalKeyboardKey.keyC);
      expect(container.read(browserAProvider).selected, {'c10.txt'});
      // Row 60 sits exactly at the bottom edge, after the rows' top inset.
      final shown = scrollPosition();
      expect(
        shown.pixels,
        closeTo(4 + 61 * rowHeight - shown.viewportDimension, 0.01),
      );

      // Already on screen: the prefix still matches it, so nothing moves.
      final still = scrollPosition().pixels;
      await type(LogicalKeyboardKey.digit1, character: '1');
      expect(container.read(browserAProvider).selected, {'c10.txt'});
      expect(scrollPosition().pixels, still);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await type(LogicalKeyboardKey.keyA);
      expect(scrollPosition().pixels, 0);
    });
  }
}
