import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _LocaleInfoC =
    Int32 Function(Pointer<Utf16>, Uint32, Pointer<Utf16>, Int32);
typedef _LocaleInfo =
    int Function(Pointer<Utf16>, int, Pointer<Utf16>, int);

/// The short date and time of the region set in Windows, with what the user has
/// changed about them, or null elsewhere. Not in tests, which must not depend on
/// the computer they run on.
({String date, String time, String am, String pm})? readSystemFormats() {
  if (!Platform.isWindows || Platform.environment.containsKey('FLUTTER_TEST')) {
    return null;
  }
  try {
    return readWindowsFormats();
  } catch (_) {
    return null;
  }
}

/// [readSystemFormats] without the questions asked first. Windows only.
({String date, String time, String am, String pm})? readWindowsFormats() {
  final info = DynamicLibrary.open(
    'kernel32.dll',
  ).lookupFunction<_LocaleInfoC, _LocaleInfo>('GetLocaleInfoEx');
  return using((arena) {
    const room = 256;
    final text = arena<Uint16>(room).cast<Utf16>();
    // The first is LOCALE_NAME_USER_DEFAULT.
    String? read(int what) =>
        info(nullptr, what, text, room) > 0 ? text.toDartString() : null;
    const shortDate = 0x1F, shortTime = 0x79, am = 0x28, pm = 0x29;
    final date = read(shortDate);
    final time = read(shortTime);
    if (date == null || date.isEmpty || time == null || time.isEmpty) {
      return null;
    }
    return (date: date, time: time, am: read(am) ?? '', pm: read(pm) ?? '');
  });
}
