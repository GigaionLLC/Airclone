import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a storage without extra attributes is a notice, not an error', () {
    const line =
        'ERROR : DCIM/a.jpg: xattrs not supported - disabling: '
        'operation not supported';
    expect(isEngineNoticeLine(line), isTrue);
    expect(
      isEngineNoticeLine('ERROR : a.jpg: Failed to copy: denied'),
      isFalse,
    );
  });
}
