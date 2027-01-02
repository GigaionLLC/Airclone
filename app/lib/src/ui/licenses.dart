import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/app_info.dart';
import '../state/build_flavor.dart' show kInMacAppStore;

/// Adds what Flutter cannot know of to the app's licenses: it lists the Dart
/// packages by itself, but not the programs that are shipped beside them, nor
/// the C and C++ libraries that a package carries inside it: of `flutter_zxing`
/// it lists that package's own license only.
void registerAppLicenses() => LicenseRegistry.addLicense(() async* {
  yield const LicenseEntryWithLineBreaks(['rclone'], _rclone);
  yield const LicenseEntryWithLineBreaks(['mpv and FFmpeg'], _mpv);
  yield const LicenseEntryWithLineBreaks(['Logos of cloud services'], _logos);
  // The QR scanner's engine, compiled into the app.
  yield LicenseEntryWithLineBreaks(const [
    'zxing-cpp',
  ], await rootBundle.loadString('assets/licenses/zxing-cpp.txt'));
  yield LicenseEntryWithLineBreaks(const [
    'zint and zueci',
  ], await rootBundle.loadString('assets/licenses/zint.txt'));
  yield const LicenseEntryWithLineBreaks(['stb_image'], _stb);
});

/// Opens the page with the licenses of everything Airclone is made of.
Future<void> openLicenses(BuildContext context, WidgetRef ref) async {
  String? version;
  try {
    version = await ref.read(appVersionProvider.future);
  } catch (_) {
    // The page does without it.
  }
  if (!context.mounted) return;
  showLicensePage(
    context: context,
    applicationName: 'Airclone',
    applicationVersion: version,
    applicationLegalese: kAppLegalese,
  );
}

const kAppLegalese =
    '© 2026 Gigaion, LLC\n'
    'Airclone is free software under the GNU Affero General Public License, '
    'version 3. Its source code is at github.com/GigaionLLC/Airclone.\n\n'
    // In the Mac App Store app macOS Style is compared with no other program.
    '${kInMacAppStore ? '' : 'The styles are modelled on file managers people know. '}'
    'Airclone is not made by, or connected with, Microsoft, Apple or the GNOME '
    'project.';

const _logos =
    'The logos of the cloud services that a remote can lead to are trademarks of '
    'their owners. They are not under Airclone\'s license. Airclone shows them '
    'only to say which service a remote leads to. None of their owners makes, '
    'supports or recommends Airclone.\n\n'
    'Which one belongs to whom, and where it is from, is in '
    'app/assets/service_logos/README.md of the source code, at '
    'github.com/GigaionLLC/Airclone.';

const _stb =
    'stb_image by Sean Barrett and contributors (github.com/nothings/stb), used '
    'under its public domain terms (unlicense.org).';

const _mpv =
    'Airclone plays video and music with libmpv, a part of mpv (mpv.io), which '
    'uses FFmpeg (ffmpeg.org).\n\n'
    'They are free software under the GNU Lesser General Public License, version '
    '2.1 or later, and in part under the GNU General Public License, version 2 '
    'or later. The texts are at gnu.org/licenses. The source code is at '
    'github.com/mpv-player/mpv and git.ffmpeg.org, and the builds that Airclone '
    'uses are at github.com/media-kit.';

const _rclone =
    'Copyright (C) 2012 by Nick Craig-Wood http://www.craig-wood.com/nick/\n\n'
    'Permission is hereby granted, free of charge, to any person obtaining a copy '
    'of this software and associated documentation files (the "Software"), to deal '
    'in the Software without restriction, including without limitation the rights '
    'to use, copy, modify, merge, publish, distribute, sublicense, and/or sell '
    'copies of the Software, and to permit persons to whom the Software is '
    'furnished to do so, subject to the following conditions:\n\n'
    'The above copyright notice and this permission notice shall be included in '
    'all copies or substantial portions of the Software.\n\n'
    'THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR '
    'IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, '
    'FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE '
    'AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER '
    'LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, '
    'OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN '
    'THE SOFTWARE.';
