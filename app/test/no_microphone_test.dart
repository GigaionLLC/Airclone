import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Airclone records no sound and asks for no microphone on an iPhone or a Mac.
///
/// Apple reads the program: a plugin that only contains microphone code can
/// make an upload need a purpose string. So this reads the Swift and
/// Objective-C of every package pubspec.lock resolves to, iOS and shared
/// Darwin, and of the two copied camera packages, and fails when such code is
/// there, for example after an upgrade. Playing sound is fine.
///
/// Sources only: a library that arrives ready-built is not read.
final _microphone = RegExp(
  r'AVMediaTypeAudio|AVMediaType\.audio|(for|mediaType):\s*\.audio\b|'
  r'AVCaptureAudio|AVAudioRecorder|[Rr]ecordPermission|[Mm]icrophone|'
  r'AVAudioSessionCategory(Record|PlayAndRecord)|\.playAndRecord\b|'
  r'Category\.record\b|setCategory\(\s*\.record\b|'
  r'AudioQueueNewInput|\.inputNode\b',
);

/// [source] without its comments and the text of its strings.
String _code(String source) => source.replaceAllMapped(
  RegExp(r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\\n])*"'),
  (m) => m[0]!.startsWith('"') ? '""' : ' ',
);

/// The lines of the Apple sources under [dir] that use the microphone.
({int files, List<String> found}) _scan(Directory dir) {
  var files = 0;
  final found = <String>[];
  if (!dir.existsSync()) return (files: files, found: found);
  for (final f in dir.listSync(recursive: true, followLinks: false)) {
    if (f is! File || !RegExp(r'\.(swift|m|mm|h)$').hasMatch(f.path)) continue;
    final inside = f.path.substring(dir.path.length).replaceAll('\\', '/');
    if (RegExp(r'/(example|test|Tests|build|\.[^/]+)/').hasMatch(inside)) {
      continue;
    }
    files++;
    final text = utf8.decode(f.readAsBytesSync(), allowMalformed: true);
    for (final line in _code(text).split('\n')) {
      if (_microphone.hasMatch(line)) found.add('${f.path}: ${line.trim()}');
    }
  }
  return (files: files, found: found);
}

/// Where each package of pubspec.lock is, as `pub get` resolved it.
Map<String, Directory> _resolved() {
  final locked = {
    for (final m in RegExp(
      r'^  ([a-z0-9_]+):\r?$',
      multiLine: true,
    ).allMatches(File('pubspec.lock').readAsStringSync()))
      m[1]!,
  };
  final configFile = File('.dart_tool/package_config.json').absolute;
  final config = jsonDecode(configFile.readAsStringSync()) as Map;
  return {
    for (final p in (config['packages'] as List).cast<Map<dynamic, dynamic>>())
      if (locked.contains(p['name']))
        p['name'] as String: Directory.fromUri(
          configFile.uri.resolve('${p['rootUri']}/'),
        ),
  };
}

void main() {
  test('microphone code is told from playing sound', () {
    for (final line in [
      'let d = AVCaptureDevice.default(for: .audio)!',
      'AVCaptureDevice.requestAccess(for: .audio) { ok in }',
      '[AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];',
      'let out = AVCaptureAudioDataOutput()',
      'AVAudioSession.sharedInstance().requestRecordPermission { _ in }',
      'try session.setCategory(.playAndRecord)',
      'try session.setCategory(.record, mode: .default)',
      '[s setCategory:AVAudioSessionCategoryRecord error:nil];',
      'let types = [AVCaptureDevice.DeviceType.builtInMicrophone]',
    ]) {
      expect(_microphone.hasMatch(_code(line)), isTrue, reason: line);
    }
    for (final line in [
      'try session.setCategory(.playback, mode: .moviePlayback)',
      '[s setCategory:AVAudioSessionCategoryPlayback error:nil];',
      'let d = AVCaptureDevice.default(for: .video)',
      '// asks for no microphone',
      '/* AVMediaType.audio */',
      'message: "This build has no microphone code"',
    ]) {
      expect(_microphone.hasMatch(_code(line)), isFalse, reason: line);
    }
  });

  test('no iOS plugin the app resolves to has microphone code', () {
    final packages = _resolved();
    // The copy without it, not the published plugin.
    expect(
      packages['camera_avfoundation']!.uri.pathSegments,
      containsAllInOrder(['packages', 'camera_avfoundation']),
    );
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('path: ../packages/camera_avfoundation'),
    );

    final read = <String>{};
    final found = <String>[];
    for (final MapEntry(key: name, value: root) in packages.entries) {
      for (final folder in ['ios', 'darwin']) {
        final result = _scan(Directory.fromUri(root.uri.resolve('$folder/')));
        if (result.files > 0) read.add(name);
        found.addAll(result.found);
      }
    }
    // Or a scan that reads nothing would pass.
    expect(read, containsAll(['camera_avfoundation', 'media_kit_video']));
    expect(found, isEmpty);
  });

  test('neither does the copied macOS camera, or the app itself', () {
    for (final path in [
      '../packages/camera_desktop_macos/macos',
      '../packages/camera_avfoundation/darwin',
      'ios/Runner',
      'macos/Runner',
    ]) {
      final result = _scan(Directory(path));
      expect(result.files, greaterThan(0), reason: path);
      expect(result.found, isEmpty, reason: path);
    }
  });

  test('no purpose string and no entitlement asks for the microphone', () {
    for (final path in [
      'ios/Runner/Info.plist',
      'macos/Runner/Info.plist',
      for (final f in Directory('macos/Runner').listSync())
        if (f.path.endsWith('.entitlements')) f.path,
    ]) {
      final text = File(path).readAsStringSync();
      expect(
        text,
        isNot(contains('NSMicrophoneUsageDescription')),
        reason: path,
      );
      expect(text, isNot(contains('device.audio-input')), reason: path);
      expect(text, isNot(contains('device.microphone')), reason: path);
    }
  });
}
