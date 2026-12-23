/// Windows Style and macOS Style at every width people make the window, with a
/// transfer on its way: nothing overflows, and Transfers and "More" are in sight.
/// With `--dart-define=shots=true` it leaves `build/explorer_shots/transfers/`.
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/ui/explorer/explorer_transfers.dart';
import 'package:airclone/src/ui/mac/mac_toolbar.dart';
import 'package:airclone/src/ui/mac/mac_transfers.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/explorer_shot.dart';
import 'support/explorer_sizes.dart' show loadExplorerTestFont;
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

const _shots = bool.fromEnvironment('shots');

class _Jobs extends JobsController {
  @override
  List<Job> build() => const [];
}

class _Device extends DeviceFormController {
  _Device(this.form);
  final DeviceForm form;
  @override
  DeviceForm build() => form;
}

void main() {
  for (final width in [360.0, 420.0, 600.0, 700.0, 960.0]) {
    for (final touch in [false, true]) {
      for (final light in [true, false]) {
        for (final text in [1.0, 2.0]) {
          final name =
              '${width.round()}_${touch ? 'touch' : 'mouse'}_'
              '${light ? 'light' : 'dark'}_${text.round()}00';
          testWidgets('explorer $name', (t) async {
            await (_shots ? loadExplorerFonts() : loadExplorerTestFont());
            final device = !touch
                ? DeviceForm.desktop
                : width < 600
                ? DeviceForm.phone
                : DeviceForm.tablet;
            final s = await pumpShell(
              t,
              skin: Skin.windows,
              size: Size(width, 700),
              textScale: text,
              brightness: light ? Brightness.light : Brightness.dark,
              prefs: {
                'layout_${device.name}': 'explorer',
                'show_experimental_layouts': true,
              },
              overrides: [
                deviceFormProvider.overrideWith(() => _Device(device)),
                jobsControllerProvider.overrideWith(_Jobs.new),
              ],
            );
            Future<void> shot(String what) async {
              expect(t.takeException(), isNull, reason: what);
              if (_shots) {
                await explorerShot(t, 'transfers/${name}_$what', whole: true);
              }
            }

            await shot('1idle');
            final compact = width < 600;
            final more = find.byKey(
              ValueKey(compact ? 'compact more' : 'more'),
            );
            expect(more.hitTestable(), findsOneWidget);
            await _start(s);
            await t.pumpAndSettle();
            expect(
              find.byKey(const ValueKey('open-transfers')),
              findsOneWidget,
            );
            await shot('2open');
            if (!compact) {
              await t.tapAt(const Offset(200, 680));
              await t.pumpAndSettle();
              expect(
                find.descendant(
                  of: find.byType(ExplorerTransfersButton),
                  matching: find.text('Transfers'),
                ),
                findsOneWidget,
              );
            }
            s.pane(0).selectOnly('alpha.txt');
            await t.pumpAndSettle();
            await shot('3selected');
            await t.tap(more);
            await t.pumpAndSettle();
            await shot('4more');
          }, variant: shellPlatform);
        }
      }
    }
  }

  for (final width in [420.0, 600.0, 700.0, 960.0]) {
    for (final light in [true, false]) {
      final name = 'mac_${width.round()}_${light ? 'light' : 'dark'}';
      testWidgets(name, (t) async {
        await (_shots ? loadMacFonts() : loadExplorerTestFont());
        final s = await pumpMac(
          t,
          size: Size(width, 700),
          textScale: _shots ? 1 : .5,
          brightness: light ? Brightness.light : Brightness.dark,
          overrides: [jobsControllerProvider.overrideWith(_Jobs.new)],
        );
        await _start(s);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.byKey(const ValueKey('open-transfers')), findsOneWidget);
        if (width >= 600) {
          expect(find.byType(MacTransfersButton), findsOneWidget);
          expect(find.byType(MacMoreButton).hitTestable(), findsOneWidget);
        }
        if (_shots) await explorerShot(t, 'transfers/$name', whole: true);
      }, variant: shellPlatform);
    }
  }
}

Future<void> _start(Shell s) async {
  final jobs = s.container.read(jobsControllerProvider.notifier);
  for (final f in ['alpha.txt', 'beta.txt', 'gamma.txt']) {
    final job = jobs.add(
      type: JobType.copy,
      source: 'work:Photos/$f',
      dest: 'box:Backup/$f',
    );
    jobs.update(job.id, bytes: 45, total: 100, speedBps: 10);
  }
}
