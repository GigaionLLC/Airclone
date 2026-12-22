import 'package:airclone/src/state/android_native.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/host_platform.dart';
import 'package:airclone/src/ui/touch.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _CountingController extends DeviceFormController {
  _CountingController() : super(isMobile: true);
  int heard = 0;

  @override
  void didChangeMetrics() {
    heard++;
    super.didChangeMetrics();
  }
}

void main() {
  group('resolveDeviceForm', () {
    final cases =
        <
          ({
            String what,
            bool web,
            bool mobile,
            bool tv,
            double side,
            DeviceForm form,
          })
        >[
          (
            what: 'desktop',
            web: false,
            mobile: false,
            tv: false,
            side: 1080,
            form: DeviceForm.desktop,
          ),
          (
            what: 'desktop with a tiny or unknown screen',
            web: false,
            mobile: false,
            tv: false,
            side: 0,
            form: DeviceForm.desktop,
          ),
          (
            what: 'phone',
            web: false,
            mobile: true,
            tv: false,
            side: 390,
            form: DeviceForm.phone,
          ),
          (
            what: 'just under the tablet limit',
            web: false,
            mobile: true,
            tv: false,
            side: 599.9,
            form: DeviceForm.phone,
          ),
          (
            what: 'exactly the tablet limit',
            web: false,
            mobile: true,
            tv: false,
            side: 600,
            form: DeviceForm.tablet,
          ),
          (
            what: 'touch device with an unknown screen',
            web: false,
            mobile: true,
            tv: false,
            side: 0,
            form: DeviceForm.phone,
          ),
          (
            what: 'TV, whatever its size',
            web: false,
            mobile: true,
            tv: true,
            side: 540,
            form: DeviceForm.tv,
          ),
          (
            what: 'large TV',
            web: false,
            mobile: true,
            tv: true,
            side: 1080,
            form: DeviceForm.tv,
          ),
          (
            what: 'browser',
            web: true,
            mobile: false,
            tv: false,
            side: 1080,
            form: DeviceForm.web,
          ),
          (
            what: 'browser on a phone-sized screen',
            web: true,
            mobile: false,
            tv: false,
            side: 390,
            form: DeviceForm.web,
          ),
        ];
    for (final c in cases) {
      test('${c.what} -> ${c.form.name}', () {
        expect(
          resolveDeviceForm(
            isWeb: c.web,
            isMobile: c.mobile,
            isTelevision: c.tv,
            shortestSide: c.side,
          ),
          c.form,
        );
      });
    }
  });

  group('deviceFormProvider', () {
    // `androidIsTelevision` is a mutable global resolved once in main().
    setUp(() => androidIsTelevision = false);
    tearDown(() => androidIsTelevision = false);

    ProviderContainer container({bool? isMobile}) {
      final c = ProviderContainer(
        overrides: [
          if (isMobile != null)
            deviceFormProvider.overrideWith(
              () => DeviceFormController(isMobile: isMobile),
            ),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    void screen(WidgetTester tester, Size logical, {double ratio = 2}) {
      tester.view.display.devicePixelRatio = ratio;
      tester.view.display.size = logical * ratio;
      addTearDown(tester.view.display.reset);
    }

    testWidgets('agrees with the host platform and touch input', (
      tester,
    ) async {
      final form = container().read(deviceFormProvider);
      expect(form == DeviceForm.desktop, HostPlatform.isDesktop);
      expect(
        form == DeviceForm.tablet || form == DeviceForm.phone,
        isTouchPrimary,
      );
    });

    testWidgets('a desktop does not become a phone in a small window', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      expect(
        container(isMobile: false).read(deviceFormProvider),
        DeviceForm.desktop,
      );
    });

    testWidgets('turning a phone sideways keeps it a phone', (tester) async {
      final c = container(isMobile: true);
      screen(tester, const Size(390, 844));
      expect(c.read(deviceFormProvider), DeviceForm.phone);
      screen(tester, const Size(844, 390));
      expect(c.read(deviceFormProvider), DeviceForm.phone);
    });

    testWidgets('folding and unfolding changes the form live', (tester) async {
      final c = container(isMobile: true);
      screen(tester, const Size(360, 780));
      final seen = <DeviceForm>[];
      c.listen(deviceFormProvider, (_, next) => seen.add(next));
      screen(tester, const Size(744, 832));
      screen(tester, const Size(360, 780));
      expect(seen.first, DeviceForm.tablet);
      expect(seen.last, DeviceForm.phone);
    });

    testWidgets('split screen does not turn a tablet into a phone', (
      tester,
    ) async {
      final c = container(isMobile: true);
      screen(tester, const Size(1024, 1366));
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(320 * 2, 1366 * 2);
      addTearDown(tester.view.reset);
      expect(c.read(deviceFormProvider), DeviceForm.tablet);
    });

    testWidgets('without a screen size the window decides', (tester) async {
      final c = container(isMobile: true);
      tester.view.display.size = Size.zero;
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(800 * 2, 1200 * 2);
      addTearDown(tester.view.reset);
      addTearDown(tester.view.display.reset);
      expect(c.read(deviceFormProvider), DeviceForm.tablet);
    });

    testWidgets('an Android TV is a TV', (tester) async {
      androidIsTelevision = true;
      screen(tester, const Size(960, 540));
      expect(container(isMobile: true).read(deviceFormProvider), DeviceForm.tv);
    });

    testWidgets('stops listening once disposed', (tester) async {
      // Counted, because a controller left on the binding is silent: Riverpod
      // ignores what a disposed one reports.
      final controller = _CountingController();
      final c = ProviderContainer(
        overrides: [deviceFormProvider.overrideWith(() => controller)],
      );
      addTearDown(() => tester.binding.removeObserver(controller));
      screen(tester, const Size(390, 844));
      expect(c.read(deviceFormProvider), DeviceForm.phone);
      screen(tester, const Size(1024, 1366));
      expect(c.read(deviceFormProvider), DeviceForm.tablet);
      final heard = controller.heard;
      expect(heard, greaterThan(0));
      c.dispose();
      screen(tester, const Size(390, 844));
      expect(controller.heard, heard);
    });
  });
}
