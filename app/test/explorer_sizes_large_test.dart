/// The Explorer layout on tablets, laptops and monitors. The smaller ones are
/// in `explorer_sizes_test.dart`.
library;

import 'package:airclone/src/state/device_form.dart';

import 'support/explorer_sizes.dart';

void main() => testExplorerSizes(const [
  (DeviceForm.tablet, 768, 1024),
  (DeviceForm.tablet, 1024, 768),
  (DeviceForm.tablet, 1280, 800),
  (DeviceForm.desktop, 768, 700),
  (DeviceForm.desktop, 1280, 720),
  (DeviceForm.desktop, 1366, 768),
  (DeviceForm.desktop, 1536, 864),
  (DeviceForm.desktop, 1920, 1080),
  (DeviceForm.desktop, 2560, 1440),
  (DeviceForm.desktop, 3440, 1440),
  (DeviceForm.desktop, 3840, 2160),
]);
