import 'dart:io';

import 'package:airclone/src/rclone/beta_engine.dart';
import 'package:airclone/src/rclone/bundled_engine_source.dart';
import 'package:airclone/src/rclone/engine_version_source.dart';
import 'package:airclone/src/rclone/engine_versions.dart';
import 'package:airclone/src/rclone/program_hash.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temp;
  late String folder;
  late BundledEngineSource source;
  final pin = pinnedEngineVersions[1];

  void write(String name, String text) =>
      File('$folder${Platform.pathSeparator}$name').writeAsStringSync(text);

  final hash = sha256.convert('engine'.codeUnits).toString();

  String listOf(String file) =>
      '{"engines":[{"version":"${pin.version}","kind":"program",'
      '"file":"$file","sha256":"$hash"}]}';

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('airclone-bundled-');
    folder = '${temp.path}${Platform.pathSeparator}engines';
    Directory(folder).createSync();
    source = BundledEngineSource(
      folder,
      currentLibrary: '${temp.path}${Platform.pathSeparator}librclone',
    );
  });
  tearDown(() => temp.delete(recursive: true));

  String path(String name) => '$folder${Platform.pathSeparator}$name';

  test('gives a listed program that has its bytes', () async {
    write('old', 'engine');
    write(kBundledEngineList, listOf('old'));
    expect(source.canChoose, isTrue);
    expect(source.delivery, EngineDelivery.insideApp);
    expect(await source.installedProgram(pin), path('old'));
    expect(
      await source.installedProgram(
        const PinnedEngineVersion('v1.74.4', '2026-07-08', {}),
      ),
      isNull,
    );
    final engines = BetaEngines(temp, source: source);
    expect(await engines.installedProgram(pin), path('old'));
    expect(await engines.intact(path('old')), isTrue);
    // Not one of the folder: not its business.
    expect(await engines.intact('${temp.path}/rclone'), isTrue);
  });

  test('refuses a changed program, and one that is not listed', () async {
    write('old', 'changed');
    write('other', 'engine');
    write(kBundledEngineList, listOf('old'));
    final engines = BetaEngines(temp, source: source);
    expect(await source.installedProgram(pin), isNull);
    expect(await engines.intact(path('old')), isFalse);
    expect(await engines.intact(path('other')), isFalse);
    await expectLater(
      source.makeAvailable(pin),
      throwsA(isA<BetaEngineError>()),
    );
  });

  test('a missing or damaged list offers nothing', () async {
    write('old', 'engine');
    expect(source.canChoose, isFalse);
    expect(await source.installedProgram(pin), isNull);
    expect(await source.intact(path('old')), isFalse);
    write(kBundledEngineList, 'not json');
    expect(await source.installedProgram(pin), isNull);
  });

  test('only takes a plain file name from the list', () async {
    File('${temp.path}/outside').writeAsStringSync('engine');
    write(kBundledEngineList, listOf('../outside'));
    expect(await source.installedProgram(pin), isNull);
  });

  test('the Mac folder is in Resources; the App Store build has none', () {
    expect(
      bundledEngineFolderFor(
        isWindows: false,
        isLinux: false,
        isMacOS: true,
        macAppStoreBuild: false,
        executable: '/Applications/Airclone.app/Contents/MacOS/airclone',
        separator: '/',
      ),
      '/Applications/Airclone.app/Contents/Resources/engines',
    );
    expect(
      bundledEngineFolderFor(
        isWindows: false,
        isLinux: false,
        isMacOS: true,
        macAppStoreBuild: true,
        executable: '/Applications/Airclone.app/Contents/MacOS/airclone',
        separator: '/',
      ),
      isNull,
    );
    expect(
      bundledEngineFolderFor(
        isWindows: true,
        isLinux: false,
        isMacOS: false,
        macAppStoreBuild: false,
        executable: '/opt/Airclone/airclone.exe',
        separator: '/',
      ),
      '/opt/Airclone/engines',
    );
  });

  test('a build can give its own library list (Apple builds)', () async {
    write('lib', 'engine');
    final current = File('${temp.path}/current')..writeAsStringSync('engine');
    final fixed = BundledEngineSource.libraries({
      pin.version: (path: path('lib'), sha256: hash),
      currentEngineVersion.version: (path: current.path, sha256: hash),
    }, currentLibrary: current.path);
    expect(fixed.canChoose, isTrue);
    expect(fixed.delivery, EngineDelivery.insideApp);
    final engines = BetaEngines(temp, source: fixed);
    expect(await engines.installedLibrary(pin), path('lib'));
    expect(await engines.installedLibrary(currentEngineVersion), current.path);
    expect(await engines.installedProgram(pin), isNull);
    expect(await engines.intact(path('lib')), isTrue);
    // Paths outside its list are not its business.
    expect(await engines.intact('${temp.path}/elsewhere'), isTrue);
    current.writeAsStringSync('changed');
    expect(await engines.intact(current.path), isFalse);
    expect(await engines.installedLibrary(currentEngineVersion), isNull);
  });

  test('gives the libraries, also checks the current one', () async {
    write('lib', 'engine');
    final current = File(source.currentLibrary)..writeAsStringSync('engine');
    write(
      kBundledEngineList,
      '{"engines":['
      '{"version":"${pin.version}","kind":"library","file":"lib",'
      '"sha256":"$hash"},'
      '{"version":"${currentEngineVersion.version}","kind":"library",'
      '"sha256":"$hash"}]}',
    );
    final engines = BetaEngines(temp, source: source);
    expect(await engines.installedLibrary(pin), path('lib'));
    expect(await engines.installedProgram(pin), isNull);
    expect(
      await source.installedLibrary(currentEngineVersion),
      source.currentLibrary,
    );
    expect(await engines.intact(source.currentLibrary), isTrue);
    current.writeAsStringSync('changed!');
    ProgramHashes.forget();
    expect(await engines.intact(source.currentLibrary), isFalse);
  });

  test('a signed bundle lists its libraries without byte hashes', () async {
    write('lib', 'engine');
    final current = File('${temp.path}/current')..writeAsStringSync('engine');
    final fixed = BundledEngineSource.libraries({
      pin.version: (path: path('lib'), sha256: null),
      currentEngineVersion.version: (path: current.path, sha256: null),
    }, currentLibrary: current.path);
    final engines = BetaEngines(temp, source: fixed);
    expect(fixed.canChoose, isTrue);
    expect(fixed.delivery, EngineDelivery.insideApp);
    expect(await engines.installedLibrary(pin), path('lib'));
    expect(await engines.installedLibrary(currentEngineVersion), current.path);
    expect(await engines.intact(path('lib')), isTrue);
    // The bytes are not the check; presence is. A missing file is refused.
    write('lib', 'Apple re-signed this');
    expect(await engines.installedLibrary(pin), path('lib'));
    File(path('lib')).deleteSync();
    expect(await engines.installedLibrary(pin), isNull);
    expect(await engines.intact(path('lib')), isFalse);
    expect(await engines.intact('${temp.path}/elsewhere'), isTrue);
  });

  test('one version can take its library from engines.json and its program '
      'from the downloaded folder, each by its own trust', () async {
    final oldProgramText = 'rclone ${pin.version}';
    final oldProgramHash = sha256.convert(oldProgramText.codeUnits).toString();
    final libraryHash = sha256.convert('library'.codeUnits).toString();
    final currentHash = sha256.convert('current-library'.codeUnits).toString();
    final betaRoot = Directory(
      '${temp.path}${Platform.pathSeparator}engine-beta',
    );
    betaRoot.createSync(recursive: true);
    final oldProgram = File(BetaEngines(betaRoot).stableProgramPath(pin))
      ..createSync(recursive: true)
      ..writeAsStringSync(oldProgramText);
    final oldLibrary = File(
      '$folder${Platform.pathSeparator}librclone-${pin.version}',
    )..writeAsStringSync('library');
    write(
      kBundledEngineList,
      '{"engines":['
      '{"version":"${pin.version}","kind":"library",'
      '"file":"librclone-${pin.version}",'
      '"sha256":"$libraryHash"},'
      '{"version":"${currentEngineVersion.version}","kind":"library",'
      '"sha256":"$currentHash"}'
      ']}',
    );
    final originalHash = BetaEngines.hashOf;
    final originalProgramHash = BetaEngines.programHashFor;
    addTearDown(() {
      BetaEngines.hashOf = originalHash;
      BetaEngines.programHashFor = originalProgramHash;
      ProgramHashes.forget();
    });
    BetaEngines.hashOf = (path) async {
      try {
        return sha256.convert(await File(path).readAsBytes()).toString();
      } catch (_) {
        return null;
      }
    };
    BetaEngines.programHashFor = (p, triple) =>
        p.version == pin.version ? oldProgramHash : p.programSha256[triple];

    expect(source.downloadsProgram, isTrue);
    expect(await source.includesProgram(pin), isFalse);
    final engines = BetaEngines(betaRoot, source: source);
    expect(await engines.installedLibrary(pin), oldLibrary.path);
    expect(await engines.installedProgram(pin), oldProgram.path);
    expect(await engines.intact(oldProgram.path), isTrue);
    expect(await engines.intact(oldLibrary.path), isTrue);

    // A changed listed library breaks its list hash.
    oldLibrary.writeAsStringSync('changed-library');
    ProgramHashes.forget();
    expect(await source.installedLibrary(pin), isNull);
    expect(await engines.intact(oldLibrary.path), isFalse);
    // A changed downloaded program breaks its pinned program hash.
    oldProgram.writeAsStringSync('rclone ${pin.version} plus');
    ProgramHashes.forget();
    expect(await engines.intact(oldProgram.path), isFalse);
    expect(await engines.installedProgram(pin), isNull);
  });

  test('the Apple library paths match the build scripts', () {
    expect(
      appleEngineLibraryPath(
        isIOS: true,
        macAppStore: false,
        executable:
            '/private/var/containers/Bundle/Application/A/Runner.app/Runner',
        separator: '/',
        version: 'v1.76.1',
      ),
      '/private/var/containers/Bundle/Application/A/Runner.app/Frameworks/'
      'RcloneEngine.framework/RcloneEngine',
    );
    expect(
      appleEngineLibraryPath(
        isIOS: true,
        macAppStore: false,
        executable:
            '/private/var/containers/Bundle/Application/A/Runner.app/Runner',
        separator: '/',
        version: 'v1.75.2',
      ),
      '/private/var/containers/Bundle/Application/A/Runner.app/Frameworks/'
      'RcloneEngine_1_75_2.framework/RcloneEngine_1_75_2',
    );
    expect(
      appleEngineLibraryPath(
        isIOS: false,
        macAppStore: true,
        executable: '/Applications/Airclone.app/Contents/MacOS/Airclone',
        separator: '/',
        version: 'v1.76.1',
      ),
      '/Applications/Airclone.app/Contents/Frameworks/librclone.dylib',
    );
    expect(
      appleEngineLibraryPath(
        isIOS: false,
        macAppStore: true,
        executable: '/Applications/Airclone.app/Contents/MacOS/Airclone',
        separator: '/',
        version: 'v1.75.2',
      ),
      '/Applications/Airclone.app/Contents/Frameworks/librclone-1.75.2.dylib',
    );
    expect(
      appleEngineLibraryPath(
        isIOS: false,
        macAppStore: false,
        executable: '/Applications/Airclone.app/Contents/MacOS/Airclone',
        separator: '/',
        version: 'v1.76.1',
      ),
      isNull,
    );
  });

  test(
    'every Apple build lists the two newest rclone versions, with no hash',
    () {
      final ios = appleEngineLibraries(
        isIOS: true,
        macAppStore: false,
        executable: '/A/Runner.app/Runner',
        separator: '/',
      );
      expect(ios.keys.toList(), ['v1.76.1', 'v1.75.2']);
      expect(ios.keys.toList(), pinnedEngineVersions.map((p) => p.version));
      expect(ios.values.every((v) => v.sha256 == null), isTrue);
      expect(
        ios['v1.75.2']!.path,
        '/A/Runner.app/Frameworks/RcloneEngine_1_75_2.framework/'
        'RcloneEngine_1_75_2',
      );
      expect(ios, isNot(contains('v1.74.4')));
      expect(ios, isNot(contains('v1.73.5')));

      final mac = appleEngineLibraries(
        isIOS: false,
        macAppStore: true,
        executable: '/Applications/Airclone.app/Contents/MacOS/Airclone',
        separator: '/',
      );
      expect(mac.keys.toList(), ['v1.76.1', 'v1.75.2']);
      expect(mac.keys.toList(), pinnedEngineVersions.map((p) => p.version));
      expect(mac.values.every((v) => v.sha256 == null), isTrue);
      expect(
        mac['v1.75.2']!.path,
        '/Applications/Airclone.app/Contents/Frameworks/librclone-1.75.2.dylib',
      );
      expect(mac, isNot(contains('v1.74.4')));
      expect(mac, isNot(contains('v1.73.5')));
    },
  );
}
