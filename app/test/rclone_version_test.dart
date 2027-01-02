/// The order of rclone's versions, and which names of betas are accepted.
library;

import 'package:airclone/src/rclone/rclone_engine.dart';
import 'package:airclone/src/rclone/rclone_version.dart';
import 'package:flutter_test/flutter_test.dart';

const _beta = 'v1.77.0-beta.10947.8c7410122';

void main() {
  test('versions in order, each older than the next', () {
    const inOrder = [
      'v1.73.5-beta.9000.aaaaaaaaa',
      '1.73.5',
      'rclone v1.76.1',
      '1.77.0-beta',
      '1.77.0-beta.9',
      '1.77.0-beta.999.fffffffff',
      _beta,
      'rclone v1.77.0-beta.10948.000000000',
      'v1.77.0',
      '1.77.1-beta.1.8c7410122',
      '1.77.1',
      '1.100.0',
      '2.0.0-beta.1.8c7410122',
    ];
    for (var i = 0; i < inOrder.length; i++) {
      for (var j = 0; j < inOrder.length; j++) {
        expect(
          RcloneEngine.compareRcloneVersions(inOrder[i], inOrder[j]).sign,
          i.compareTo(j),
          reason: '${inOrder[i]} and ${inOrder[j]}',
        );
      }
    }
  });

  test('a stable version of a Linux distribution is no beta', () {
    expect(RcloneEngine.compareRcloneVersions('v1.76.1-DEV', '1.76.1'), 0);
    expect(RcloneVersion.parse('v1.76.1-DEV')!.isBeta, isFalse);
    expect(RcloneEngine.meetsMinRclone('v1.73.5-DEV'), isTrue);
    expect(RcloneEngine.meetsSecureRclone('v1.75.1-DEV'), isFalse);
    expect(RcloneEngine.meetsSecureRclone('v1.76.1-DEV'), isTrue);
  });

  test('a beta of the oldest version that will do is too old', () {
    const min = RcloneEngine.minRcloneVersion;
    const secure = RcloneEngine.secureRcloneVersion;
    expect(RcloneEngine.meetsMinRclone('$min-beta.9000.aaaaaaaaa'), isFalse);
    expect(
      RcloneEngine.meetsSecureRclone('$secure-beta.9000.aaaaaaaaa'),
      isFalse,
    );
    expect(RcloneEngine.meetsMinRclone(_beta), isTrue);
    expect(RcloneEngine.meetsSecureRclone(_beta), isTrue);
  });

  test('the engine that came with Airclone and a downloaded one', () {
    EngineSource pick(String managed, String bundled) =>
        RcloneEngine.pickNewerEngine(
          managedVersion: 'rclone $managed',
          bundledVersion: 'rclone $bundled',
        );
    expect(pick('v1.76.1', _beta), EngineSource.bundled);
    expect(pick('v1.77.0', _beta), EngineSource.managed);
    expect(pick(_beta, 'v1.77.0'), EngineSource.bundled);
  });

  test('names of betas that are accepted', () {
    for (final text in [
      _beta,
      '1.77.0-beta.10947.8c7410122',
      ' v1.77.0-beta.10947.8c7410122\n',
      'rclone v1.77.0-beta.10947.8c7410122\r\n',
    ]) {
      expect(betaVersionName(text), _beta, reason: text);
    }
  });

  test('everything else is not', () {
    for (final text in [
      '',
      'v1.77.0',
      '1.77.0-beta',
      '1.77.0-beta.10947',
      '1.77.0-beta.10947.xyz',
      '1.77.0-beta.10947.8C7410122',
      '1.77.0-beta.10947.8c7410122.fix-1234-name',
      '1.77.0-beta.10947.8c7410122/../../x',
      '../1.77.0-beta.10947.8c7410122',
      r'..\1.77.0-beta.10947.8c7410122',
      '1.77.0-beta.10947.8c7410122?a=b',
      '1.77.0-beta.10947.8c7410122#a',
      '1.77.0-beta.10947.8c7410122%2f',
      '1.77.0-beta.10947.8c7410122\nv1.77.0-beta.10947.8c7410122',
      '1.77.0-beta.10947.8c7410122 x',
      'https://beta.rclone.org/v1.77.0-beta.10947.8c7410122',
      '-1.77.0-beta.10947.8c7410122',
      '1.77.0-beta.99999999999999999999.8c7410122',
      '１.77.0-beta.10947.8c7410122',
    ]) {
      expect(betaVersionName(text), isNull, reason: text);
    }
  });

  test('the engine in plain words', () {
    final built = DateTime.utc(2026, 12, 21, 18, 14);
    expect(
      engineLabel(_beta, built: built),
      'rclone 1.77.0 beta 10947, built December 21, 2026',
    );
    expect(engineLabel(_beta), 'rclone 1.77.0 beta 10947');
    expect(engineLabel('v1.76.1', built: built), 'rclone v1.76.1');
    expect(engineLabel(null), 'rclone');
    expect(
      engineLabelInFull(_beta, built: built),
      '$_beta (rclone 1.77.0 beta 10947, built December 21, 2026)',
    );
    expect(engineLabelInFull('v1.76.1'), 'v1.76.1');
    expect(engineLabelInFull(null), isNull);
  });

  test('the About line on every platform', () {
    expect(engineAboutLabel('v1.76.1'), 'rclone v1.76.1');
    expect(
      engineAboutLabel('v1.76.1', builtIn: true),
      'rclone v1.76.1, built in',
    );
    expect(engineAboutLabel(null), 'rclone (not running)');
    expect(
      engineAboutLabel(_beta, built: DateTime.utc(2026, 12, 21)),
      'rclone 1.77.0 beta 10947, built December 21, 2026',
    );
    expect(
      engineAboutLabel(_beta, built: DateTime.utc(2026, 12, 21), builtIn: true),
      'rclone 1.77.0 beta 10947, built December 21, 2026 · built in',
    );
  });
}
