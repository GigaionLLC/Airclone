import 'package:airclone_rc/airclone_rc.dart';
import 'package:test/test.dart';

/// The `rcd` child's stdout and stderr are drained unconditionally — an unread
/// pipe blocks its WRITER once the (1 KiB, on Windows) buffer fills, and rclone
/// logs under one global mutex, so a single blocked line can stall the
/// goroutines serving an OS mount. That is the Explorer freeze reported from the
/// field. Draining is structural; what is RETAINED is the part with a decision
/// in it, and that decision lives in [isEngineFailureLine].
void main() {
  group('isEngineFailureLine', () {
    // #39: seeking or closing the player cancels a range request; nothing
    // failed. A timeout or a broken read still did.
    test('drops a request the client cancelled', () {
      expect(
        isEngineFailureLine(
          "2026/10/11 09:06:54 ERROR : Films/a.mpg: Didn't finish writing GET "
          'request (wrote 18284544/3404988416 bytes): context canceled',
        ),
        isFalse,
      );
      expect(
        isEngineFailureLine(
          "2026/10/11 09:06:54 ERROR : Films/a.mpg: Didn't finish writing GET "
          'request (wrote 1/2 bytes): context deadline exceeded',
        ),
        isTrue,
      );
      expect(
        isEngineFailureLine(
          '2026/10/11 09:06:54 ERROR : Films/a.mpg: Failed to copy: '
          'unexpected EOF',
        ),
        isTrue,
      );
    });

    test('keeps rclone failures', () {
      expect(
        isEngineFailureLine(
          '2026/09/03 11:02:01 ERROR : big.iso: Failed to copy: eof',
        ),
        isTrue,
      );
      expect(
        isEngineFailureLine('2026/09/03 11:02:01 CRITICAL: fatal error'),
        isTrue,
      );
    });

    test('drops the routine chatter a mount produces under load', () {
      // These are the lines that would otherwise fill the ring during exactly
      // the burst of activity a report needs to be readable about.
      expect(
        isEngineFailureLine(
          'NOTICE: Serving remote control on http://127.0.0.1:5572/',
        ),
        isFalse,
      );
      expect(isEngineFailureLine('DEBUG : X:/: >Statfs: errc=0'), isFalse);
      expect(isEngineFailureLine('INFO  : big.iso: Copied (new)'), isFalse);
      expect(isEngineFailureLine(''), isFalse);
    });
  });

  group('capability probes are not failures', () {
    // The line that opened a real field report. crypt-over-S3 has no concept of
    // a quota, `remote_about.dart` already catches it and shows no totals - so
    // this is working as designed, and it was the first thing the reader of
    // that report had to dismiss.
    const aboutProbe =
        '2026/09/05 11:34:52 ERROR : rc: "operations/about": error: '
        "Encrypted drive 'S3-HOME:' doesn't support about";

    test('an rc error from a probe we make ourselves is dropped', () {
      expect(isEngineFailureLine(aboutProbe), isFalse);
      expect(
        isEngineFailureLine(
          'ERROR : rc: "operations/fsinfo": error: not supported',
        ),
        isFalse,
      );
    });

    test('the same wording is KEPT when it is not a probe', () {
      // Matched on the method name, not the message, precisely so that a user
      // who asked for something and did not get it still leaves evidence.
      expect(
        isEngineFailureLine(
          'ERROR : rc: "operations/purge": error: '
          "remote doesn't support purge",
        ),
        isTrue,
      );
      expect(
        isEngineFailureLine("ERROR : big.iso: doesn't support about"),
        isTrue,
      );
    });
  });
}
