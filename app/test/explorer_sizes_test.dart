/// The Explorer layout on small screens. The larger ones are in
/// `explorer_sizes_large_test.dart`, and a television, which has pages of its
/// own, is in `explorer_tv_sizes_test.dart`.
library;

import 'package:airclone/src/state/device_form.dart';

import 'support/explorer_sizes.dart';

void main() => testExplorerSizes(const [
  (DeviceForm.phone, 320, 568),
  (DeviceForm.phone, 360, 800),
  (DeviceForm.phone, 412, 915),
  (DeviceForm.phone, 800, 360),
  (DeviceForm.tablet, 673, 841),
  (DeviceForm.desktop, 420, 400),
  // Low windows, where all the bars share one row.
  (DeviceForm.desktop, 700, 470),
  (DeviceForm.tablet, 600, 470),
  (DeviceForm.desktop, 1280, 400),
]);
