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
    expect(await source.installedProgram(pinnedEngineVersions[2]), isNull);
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
}
