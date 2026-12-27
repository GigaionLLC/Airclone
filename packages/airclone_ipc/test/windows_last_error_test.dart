import 'dart:ffi';
import 'dart:io';

import 'package:airclone_ipc/src/win32.dart';
import 'package:ffi/ffi.dart';
import 'package:test/test.dart';

/// The Dart runtime can clear the last error of Windows between a call that
/// failed and the question why. It did so in round 179 of the first test here,
/// when that one still asked just once.
void main() {
  test('a failed open always has its reason', () {
    final w = Win32.instance;
    final name = r'\\.\pipe\airclone-nobody-has-this'.toNativeUtf16();
    addTearDown(() => malloc.free(name));
    for (var i = 0; i < 5000; i++) {
      final opened = w.opening(
        () => w.createFileW(name, 0x80000000, 0, nullptr, 3, 0, 0),
      );
      expect(opened.handle, -1);
      expect(opened.error, 2, reason: 'round $i: file not found');
    }
  }, skip: !Platform.isWindows ? 'Windows only' : false);

  test('a started wait for a client is never taken for a failed one', () {
    final w = Win32.instance;
    final name = '\\\\.\\pipe\\airclone-last-error-$pid'.toNativeUtf16();
    addTearDown(() => malloc.free(name));
    for (var i = 0; i < 2000; i++) {
      final pipe = w
          .opening(
            () => w.createNamedPipeW(
              name,
              0x40000003, // both ways, overlapped
              0x8, // no clients of other computers
              255,
              4096,
              4096,
              0,
              nullptr,
            ),
          )
          .handle;
      expect(pipe, isNot(-1));
      final event = w.createEventW(nullptr, 1, 0, nullptr);
      final overlapped = calloc<WinOverlapped>();
      overlapped.ref.hEvent = event;
      final error = w.startAccept(pipe, overlapped);
      // End the wait first, so a failed check leaves nothing behind.
      w.cancelIoEx(pipe, overlapped);
      final wait = w.waitForSingleObject(event, 5000);
      final ended = w.ended(overlapped);
      w.closeHandle(pipe);
      w.closeHandle(event);
      if (wait == 0) calloc.free(overlapped);
      expect(error, 997, reason: 'round $i: still waiting');
      expect(wait, 0);
      expect(ended, 995, reason: 'round $i: cancelled');
    }
  }, skip: !Platform.isWindows ? 'Windows only' : false);
}
