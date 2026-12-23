import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_details.dart';
import 'package:airclone/src/ui/explorer/explorer_form.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _tablet = DeviceForm.tablet;
const _phone = DeviceForm.phone;
const _desktop = DeviceForm.desktop;

ExplorerFit _fit(
  double width,
  double height, {
  DeviceForm device = _desktop,
  bool? touch,
  ExplorerFit? last,
}) => ExplorerFit.of(
  device: device,
  window: Size(width, height),
  touch: touch ?? (device == _phone || device == _tablet),
  last: last,
);

void main() {
  test('large text widens the columns as far as there is room', () {
    double date(double text, double room) =>
        (ExplorerColumns()..textScale = text).fit(
          room,
        )[ExplorerColumn.modified]!;
    expect(date(1, 1000), 160);
    expect(date(2, 1000), 304);
    expect(date(2, 700), inExclusiveRange(160, 304));
    // No room to spare: as with normal text.
    expect(date(2, 500), date(1, 500));
    // Without a jump while a window is dragged.
    for (var room = 300.0; room < 1200; room++) {
      final step = date(2, room + 1) - date(2, room);
      expect(step, inInclusiveRange(0, 1), reason: '$room');
    }
  });

  const wide = ExplorerForm.wide;
  const medium = ExplorerForm.medium;
  const compact = ExplorerForm.compact;
  for (final (device, w, h, form, short, docks, splits) in const [
    (_phone, 320.0, 568.0, compact, false, false, false),
    (_phone, 360.0, 800.0, compact, false, false, false),
    (_phone, 412.0, 915.0, compact, false, false, false),
    (_phone, 800.0, 360.0, compact, true, false, false),
    // Unfolded it is a tablet.
    (_tablet, 673.0, 841.0, medium, false, false, false),
    (_tablet, 768.0, 1024.0, medium, false, false, false),
    (_tablet, 1024.0, 768.0, medium, false, true, true),
    (_tablet, 1280.0, 800.0, medium, false, true, true),
    // A tablet app in a third of the screen.
    (_tablet, 400.0, 800.0, compact, false, false, false),
    (_desktop, 420.0, 400.0, compact, true, false, false),
    (_desktop, 599.0, 800.0, compact, false, false, false),
    (_desktop, 600.0, 800.0, medium, false, false, false),
    (_desktop, 839.0, 800.0, medium, false, false, false),
    (_desktop, 840.0, 800.0, medium, false, false, true),
    (_desktop, 959.0, 800.0, medium, false, false, true),
    (_desktop, 960.0, 480.0, wide, false, true, true),
    (_desktop, 1280.0, 479.0, wide, true, true, true),
    (_desktop, 3840.0, 2160.0, wide, false, true, true),
    (DeviceForm.tv, 960.0, 540.0, ExplorerForm.tv, false, false, false),
    (DeviceForm.tv, 960.0, 400.0, ExplorerForm.tv, false, false, false),
  ]) {
    test('${device.name} at ${w.round()} x ${h.round()}: ${form.name}', () {
      final fit = _fit(w, h, device: device);
      expect(
        (fit.form, fit.short, fit.docksNav, fit.splits),
        (form, short, docks, splits),
      );
    });
  }

  test('a mouse on a tablet makes it a window, and back', () {
    final fingers = _fit(1280, 800, device: _tablet);
    expect(fingers.sizing, same(ExplorerSizing.finger));
    final mouse = _fit(1280, 800, device: _tablet, touch: false, last: fingers);
    expect((mouse.form, mouse.touch), (wide, false));
    expect(mouse.sizing, same(ExplorerSizing.mouse));
    expect(_fit(1280, 800, device: _tablet, last: mouse), fingers);
  });

  test('an edge trembling around a limit changes the form once', () {
    for (final (limit, below, above) in [
      (600.0, compact, medium),
      (960.0, medium, wide),
    ]) {
      final seen = <ExplorerForm>[];
      ExplorerFit? last;
      for (final by in [40, 2, -1, 1, -2, 10, 23, 24, 1]) {
        last = _fit(limit + by, 800, last: last);
        if (seen.isEmpty || seen.last != last.form) seen.add(last.form);
      }
      expect(seen, [above, below, above]);
    }
  });

  test('so do the split and the height', () {
    var fit = _fit(840, 480);
    expect((fit.splits, fit.short), (true, false));
    fit = _fit(839, 479, last: fit);
    expect((fit.splits, fit.short), (false, true));
    fit = _fit(863, 503, last: fit);
    expect((fit.splits, fit.short), (false, true));
    fit = _fit(864, 504, last: fit);
    expect((fit.splits, fit.short), (true, false));
  });

  test('a minimised window keeps what there was', () {
    final fit = _fit(700, 800);
    expect(_fit(0, 0, last: fit), same(fit));
  });

  test('the bars are as high as in Windows, in the compact view too', () {
    for (final s in [ExplorerSizing.mouse, ExplorerSizing.compactMouse]) {
      expect(
        [s.tabStrip, s.navRow, s.commandBar, s.statusBar],
        [42, 48, 48, 30],
      );
    }
  });

  test('nothing to press by finger is smaller than 48', () {
    const s = ExplorerSizing.finger;
    for (final size in [
      s.button,
      s.smallButton,
      s.row,
      s.denseRow,
      s.menuRow + 4,
      s.tabStrip - 8,
      s.field,
      s.chevron,
      s.commandButton,
      s.commandWidth,
      s.statusButton,
      s.columnTitles,
    ]) {
      expect(size, greaterThanOrEqualTo(48));
    }
  });
}
