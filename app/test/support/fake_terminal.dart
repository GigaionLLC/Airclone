/// A computer that notes which terminal it was asked for. Nothing is started.
library;

import 'dart:io' show ProcessException;

import 'package:airclone/src/native/recycle_bin_paths.dart';
import 'package:airclone/src/state/open_terminal.dart';
import 'package:flutter/foundation.dart';

class FakeTerminalSystem implements TerminalSystem {
  FakeTerminalSystem({
    this.os = TargetPlatform.windows,
    this.programs = const {},
    this.aliases = const {},
    this.environment = const {},
    this.answers = const {},
    this.texts = const {},
    this.links = const {},
    this.broken = const {},
    this.missing = const {},
    this.silent = const {},
    this.macDefault,
    this.inFlatpak = false,
    this.systemFolder = r'C:\Windows\System32',
  });

  @override
  final TargetPlatform os;
  @override
  final bool inFlatpak;
  @override
  final Map<String, String> environment;
  @override
  final String? systemFolder;

  final Set<String> programs;
  final Set<String> aliases;

  /// By the program and its arguments, with spaces between.
  final Map<String, String> answers;
  final Map<String, String> texts;
  final Map<String, String> links;

  /// Programs that the system refuses to start.
  final Set<String> broken;

  /// Folders that are gone.
  final Set<String> missing;

  /// Folders that do not answer in time, unless they are asked for as mounted.
  final Set<String> silent;
  final String? macDefault;

  final started = <TerminalLaunch>[];
  final tried = <String>[];
  final looked = <String>[];
  final asked = <String>[];

  @override
  Future<String> exactFolder(String fs, String path) async {
    final windows = os == TargetPlatform.windows;
    if (path.isEmpty) return binRoot(fs, windows: windows)!;
    // Every name is on this disk the way it is asked for.
    return exactPath(
      fs,
      path,
      windows: windows,
      namesIn: (_) => path.split('/'),
    );
  }

  @override
  Future<bool> isFolder(String path, {bool mounted = false}) async {
    if (silent.contains(path) && !mounted) {
      throw const TerminalFailed('The folder does not answer.');
    }
    return !missing.contains(path);
  }

  @override
  Future<bool> isProgram(String path) async {
    looked.add(path);
    return programs.contains(path);
  }

  @override
  Future<bool> isStoreAlias(String path) async {
    looked.add(path);
    return aliases.contains(path);
  }

  @override
  Future<String?> linkTarget(String path) async => links[path];
  @override
  Future<String?> readText(String path) async => texts[path];
  @override
  Future<String?> ask(String exe, List<String> args) async {
    final line = [exe, ...args].join(' ');
    asked.add(line);
    return answers[line];
  }

  @override
  Future<String?> macDefaultTerminal() async => macDefault;

  @override
  Future<void> start(TerminalLaunch launch) async {
    checkFixedArguments(launch);
    tried.add(launch.exe);
    if (broken.contains(launch.exe) ||
        broken.any((b) => launch.args.contains(b))) {
      throw ProcessException(launch.exe, launch.args, 'refused');
    }
    started.add(launch);
  }
}
