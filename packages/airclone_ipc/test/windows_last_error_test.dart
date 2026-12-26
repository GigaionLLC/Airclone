import 'dart:ffi';
import 'dart:io';

import 'package:airclone_ipc/src/win32.dart';
import 'package:ffi/ffi.dart';
import 'package:test/test.dart';

/// The Dart runtime can set the last error of Windows back to 0 between a call
/// that failed and the question why. These tests do that on purpose.
void main() {
  test('the reason of a failed open survives a cleared last error', () {
    final w = Win32.instance;
    final clear = _clearLastError();
    final name = r'\\.\pipe\airclone-nobody-has-this'.toNativeUtf16();
    addTearDown(() => malloc.free(name));
    for (var i = 0; i < 2000; i++) {
      expect(w.createFileW(name, 0x80000000, 0, nullptr, 3, 0, 0), -1);
      if (i.isEven) clear(0);
      expect(w.lastError(), 2, reason: 'round $i: file not found');
    }
  }, skip: !Platform.isWindows ? 'Windows only' : false);

  test('a started wait for a client is not taken for a failed one', () {
    final w = Win32.instance;
    final clear = _clearLastError();
    final name = '\\\\.\\pipe\\airclone-last-error-$pid'.toNativeUtf16();
    addTearDown(() => malloc.free(name));
    for (var i = 0; i < 300; i++) {
      final pipe = w.createNamedPipeW(
        name,
        0x40000003, // both ways, overlapped
        0x8, // no clients of other computers
        255,
        4096,
        4096,
        0,
        nullptr,
      );
      expect(pipe, isNot(-1));
      final event = w.createEventW(nullptr, 1, 0, nullptr);
      final overlapped = calloc<WinOverlapped>();
      overlapped.ref.hEvent = event;
      final ok = w.connectNamedPipe(pipe, overlapped);
      if (i.isEven) clear(0);
      final error = w.lastError();
      // End the wait first, so a failed check leaves nothing behind.
      w.cancelIoEx(pipe, overlapped);
      final ended = w.waitForSingleObject(event, 5000);
      w.closeHandle(pipe);
      w.closeHandle(event);
      if (ended == 0) calloc.free(overlapped);
      expect(ok, 0);
      expect(error, 997, reason: 'round $i: still waiting');
      expect(ended, 0);
    }
  }, skip: !Platform.isWindows ? 'Windows only' : false);
}

void Function(int) _clearLastError() => DynamicLibrary.open('kernel32.dll')
    .lookupFunction<Void Function(Uint32), void Function(int)>(
      'SetLastError',
      isLeaf: true,
    );
