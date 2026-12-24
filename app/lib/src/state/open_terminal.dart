/// Opening the terminal of the system in a folder.
///
/// **The name of the folder is hostile.** It can hold quotes, `;`, `&`, `$` or a
/// line break, and it can begin with `-`. So it is never part of an argument and
/// never seen by a shell: it is only the working directory of the program, and
/// the arguments are the constants in this file. Where a terminal wants to be
/// told its folder, it is told `.`.
///
/// **What lies in the folder is hostile too**, such as a `wt.exe`. A program is
/// started by its full path from a folder of the system, never looked up through
/// `PATH` or the current folder.
library;

import 'dart:io' show ProcessException;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../native/terminal_system.dart';
import 'build_flavor.dart';
import 'flatpak_host_access.dart';
import 'host_platform.dart';
import 'recycle_bin.dart' show BinFailed, BinRefused;

/// One program to start in [folder], with [args] that hold nothing from outside.
@immutable
class TerminalLaunch {
  const TerminalLaunch(
    this.exe,
    this.args, {
    required this.folder,
    required this.environment,
    this.waits = false,
  });

  final String exe;
  final List<String> args;
  final String folder;

  /// All of it: nothing is added from our own.
  final Map<String, String> environment;

  /// Whether the program only passes the request on, so that its exit code says
  /// whether that worked.
  final bool waits;

  @override
  String toString() => '$exe $args in $folder';
}

/// Why no terminal opened, as a sentence for the user.
class TerminalFailed implements Exception {
  const TerminalFailed(this.message, {String? forLog})
    : forLog = forLog ?? message;
  final String message;

  /// The same without names of the user: the log can be sent to others.
  final String forLog;
  @override
  String toString() => message;
}

/// What opening a terminal needs from the computer. The real one is in
/// `native/terminal_system_io.dart`.
abstract interface class TerminalSystem {
  TargetPlatform get os;
  bool get inFlatpak;
  Map<String, String> get environment;

  /// The path on the disk of [path] below [fs], as the engine lists it. Throws
  /// what `exactPath` throws.
  Future<String> exactFolder(String fs, String path);

  /// Throws a [TerminalFailed] when there is no answer. One that is [mounted]
  /// gets more time, because its cloud may have to be asked first.
  Future<bool> isFolder(String path, {bool mounted = false});

  /// Whether [path] is a file that may be started.
  Future<bool> isProgram(String path);

  /// Windows: whether [path] is a link to an app from the Store.
  Future<bool> isStoreAlias(String path);

  /// Where the link [path] leads in the end, or null.
  Future<String?> linkTarget(String path);
  Future<String?> readText(String path);

  /// What [exe] answers, or null when it fails or takes long.
  Future<String?> ask(String exe, List<String> args);

  /// Windows: the System32 folder, from the system and not from a variable.
  String? get systemFolder;

  /// macOS: the bundle id of the app that the user has made the default one for
  /// shell programs, when it opens folders too.
  Future<String?> macDefaultTerminal();

  /// Starts it apart from us, so that it stays when Airclone quits. It has to
  /// pass [checkFixedArguments] first. Throws a
  /// [ProcessException] when the system does not start it.
  /// [TerminalFailed] when this build may not start programs at all.
  Future<void> start(TerminalLaunch launch);
}

final terminalSystemProvider = Provider<TerminalSystem>(
  (_) => systemTerminal(),
);

/// Whether this build opens terminals. The Mac App Store build may not start
/// programs, and nothing from Apple says that a sandboxed app can open a folder
/// in Terminal.
final openTerminalPossibleProvider = Provider<bool>(
  (_) => HostPlatform.isDesktop && subprocessAllowedHere,
);

/// Why this package cannot do it now, or null.
final openTerminalBlockedProvider = Provider<String?>(
  (_) => terminalBlockedReason(
    flatpak: kRunningInFlatpak,
    hostCommands: kFlatpakHostCommandsAllowed,
    snap: (HostPlatform.environment['SNAP'] ?? '').isNotEmpty,
  ),
);

String? terminalBlockedReason({
  required bool flatpak,
  required bool hostCommands,
  required bool snap,
}) {
  if (flatpak && !hostCommands) {
    return 'The Flatpak may not start other apps. To allow it, run '
        '"${flatpakHostAccessCommand()}" and start Airclone again';
  }
  return snap ? 'The Snap may not start other apps' : null;
}

/// Opens a terminal in the folder [path] of the disk [fs], both as the engine
/// has them. With [mounted] it is in a mount of ours. Throws [TerminalFailed].
Future<void> openTerminalIn(
  TerminalSystem system,
  String fs,
  String path, {
  bool mounted = false,
}) async {
  final String exact;
  try {
    exact = await system.exactFolder(fs, path);
  } on BinFailed catch (e) {
    throw TerminalFailed(e.why);
  } on BinRefused catch (e) {
    throw TerminalFailed(e.why);
  }
  final windows = system.os == TargetPlatform.windows;
  final folder = windows ? windowsWorkingFolder(exact) : exact;
  if (!await system.isFolder(folder, mounted: mounted)) {
    throw const TerminalFailed(
      'The folder is not there any more, or it cannot be opened.',
    );
  }
  final launches = switch (system.os) {
    TargetPlatform.windows => await windowsTerminals(system, folder),
    TargetPlatform.macOS => await macTerminals(system, folder),
    TargetPlatform.linux => await linuxTerminals(system, folder),
    _ => const <TerminalLaunch>[],
  };
  for (final launch in launches) {
    try {
      return await system.start(launch);
    } on ProcessException {
      // The next one.
    }
  }
  throw TerminalFailed(
    launches.isEmpty
        ? 'No terminal was found on this computer.'
        : 'The terminal could not be started.',
  );
}

/// Throws an [ArgumentError] for a [launch] that this file does not know, so that
/// the name of a folder cannot get into the arguments by a later change either.
/// Whole lists are compared, not single words.
void checkFixedArguments(TerminalLaunch launch) {
  var TerminalLaunch(:exe, :args) = launch;
  if (exe == _flatpakSpawn) {
    final at = args.length < 2 ? -1 : args[1].lastIndexOf('/');
    if (at < 0 ||
        args.first != '--host' ||
        !_programFolders.contains(args[1].substring(0, at))) {
      throw ArgumentError('Not a program of the system.');
    }
    args = args.sublist(2);
  }
  final known = exe == _macOpen
      ? args.length == 3 &&
            args[0] == '-b' &&
            _bundleId.hasMatch(args[1]) &&
            args[2] == '.'
      : [
          const <String>[],
          _wtArgs,
          _exoArgs,
          ...linuxTerminalArgs.values,
        ].any((fixed) => listEquals(fixed, args));
  if (!known) {
    throw ArgumentError('Only fixed arguments are passed to a terminal.');
  }
}

// ---- Windows ----

/// Not the folder: a ";" in it would begin a second command.
const _wtArgs = ['-d', '.'];

/// [exact], which has the `\\?\` form, as a folder that a program can work in.
/// That is Windows' own limit, whatever the settings for long paths are.
String windowsWorkingFolder(String exact) {
  final path = exact.startsWith(r'\\?\UNC\')
      ? '\\\\${exact.substring(8)}'
      : exact.startsWith(r'\\?\')
      ? exact.substring(4)
      : exact;
  if (path.length > 258) {
    throw const TerminalFailed(
      'The path of this folder is too long for a terminal on Windows.',
    );
  }
  // Without the prefix Windows drops these, and that is another folder.
  if (path.split(r'\').any((n) => n.endsWith('.') || n.endsWith(' '))) {
    throw const TerminalFailed(
      'Windows opens no terminal in a folder with a dot or a space at the end '
      'of its name.',
    );
  }
  return path;
}

/// Windows Terminal, which opens what the user has set as the default profile,
/// then PowerShell where it can begin in the folder, then the Command Prompt.
Future<List<TerminalLaunch>> windowsTerminals(
  TerminalSystem system,
  String folder,
) async {
  final env = terminalEnvironment(system.environment, os: system.os);
  final user = _value(system.environment, 'LOCALAPPDATA') ?? '';
  final wt = '$user\\Microsoft\\WindowsApps\\wt.exe';
  final own = system.systemFolder;
  // Windows PowerShell takes the folder it is started in for a pattern: with a
  // "[" or "]" in the path it begins in its own folder instead (seen in 5.1).
  final pattern = folder.contains(RegExp(r'[\[\]]'));
  final launches = [
    if (_drivePath.hasMatch(user) && await system.isStoreAlias(wt))
      TerminalLaunch(wt, _wtArgs, folder: folder, environment: env),
    if (own != null)
      for (final exe in [
        if (!pattern) '$own\\WindowsPowerShell\\v1.0\\powershell.exe',
        // It cannot work in a folder of the network, and goes elsewhere.
        if (!folder.startsWith(r'\\')) '$own\\cmd.exe',
      ])
        if (await system.isProgram(exe))
          TerminalLaunch(exe, const [], folder: folder, environment: env),
  ];
  if (pattern && launches.isEmpty) {
    throw const TerminalFailed(
      'PowerShell cannot begin in a folder with "[" or "]" in its path. '
      'Windows Terminal can.',
    );
  }
  return launches;
}

final _drivePath = RegExp(r'^[A-Za-z]:\\');

// ---- macOS ----

const _macOpen = '/usr/bin/open';
const _appleTerminal = 'com.apple.Terminal';

Future<List<TerminalLaunch>> macTerminals(
  TerminalSystem system,
  String folder,
) async {
  final env = terminalEnvironment(system.environment, os: system.os);
  final chosen = await system.macDefaultTerminal();
  return [
    for (final id in {
      if (chosen != null && _bundleId.hasMatch(chosen)) chosen,
      _appleTerminal,
    })
      TerminalLaunch(
        _macOpen,
        ['-b', id, '.'],
        folder: folder,
        environment: env,
        waits: true,
      ),
  ];
}

final _bundleId = RegExp(r'^[A-Za-z0-9][A-Za-z0-9.-]*$');

// ---- Linux ----

/// Only these are searched, and only an administrator can write to them.
const _programFolders = [
  '/usr/local/bin',
  '/usr/bin',
  '/bin',
  '/run/current-system/sw/bin',
  '/snap/bin',
];

/// The terminals known, and what makes each open a NEW window in the folder it
/// is started in. Most do so by themselves.
const linuxTerminalArgs = <String, List<String>>{
  // Without the option it can bring back its last windows instead.
  'ptyxis': ['--new-window', '--working-directory=.'],
  'kgx': [],
  'gnome-terminal': [],
  // Not in a Konsole that runs already: that one works in another folder.
  'konsole': ['--separate', '--workdir', '.'],
  'xfce4-terminal': [],
  'mate-terminal': [],
  'qterminal': [],
  'lxterminal': [],
  // Without them it only shows the window that is there, or its last tabs.
  'io.elementary.terminal': ['--new-window', '--new-tab'],
  'cosmic-term': [],
  'deepin-terminal': [],
  'ghostty': ['--gtk-single-instance=false', '--working-directory=inherit'],
  'kitty': [],
  'alacritty': [],
  'foot': [],
  'wezterm': ['start', '--cwd', '.'],
  'tilix': [],
  'terminator': ['--no-dbus'],
  'urxvt': [],
  'xterm': [],
};

/// The programs behind the names that `xdg-terminal-exec` gives.
const _byDesktopEntry = {
  'org.gnome.Ptyxis': 'ptyxis',
  'org.gnome.Console': 'kgx',
  'org.gnome.Terminal': 'gnome-terminal',
  'org.kde.konsole': 'konsole',
  'com.mitchellh.ghostty': 'ghostty',
  'Alacritty': 'alacritty',
  'org.wezfurlong.wezterm': 'wezterm',
  'com.gexperts.Tilix': 'tilix',
  'com.system76.CosmicTerm': 'cosmic-term',
};

/// The terminal that belongs to a desktop, by a word of `XDG_CURRENT_DESKTOP`.
const _byDesktop = {
  'kde': ['konsole'],
  'gnome': ['ptyxis', 'kgx', 'gnome-terminal'],
  'unity': ['gnome-terminal'],
  'x-cinnamon': ['gnome-terminal'],
  'budgie': ['gnome-terminal', 'tilix'],
  'xfce': ['xfce4-terminal'],
  'mate': ['mate-terminal'],
  'lxqt': ['qterminal'],
  'lxde': ['lxterminal'],
  'pantheon': ['io.elementary.terminal'],
  'cosmic': ['cosmic-term'],
  'deepin': ['deepin-terminal'],
};

/// Where each desktop keeps the choice of its user.
const _settings = {
  'gnome': 'org.gnome.desktop.default-applications.terminal',
  'unity': 'org.gnome.desktop.default-applications.terminal',
  'budgie': 'org.gnome.desktop.default-applications.terminal',
  'x-cinnamon': 'org.cinnamon.desktop.default-applications.terminal',
  'mate': 'org.mate.applications-terminal',
};

/// The terminal the user chose, by `xdg-terminal-exec` and then by the setting
/// of the desktop, then that of the desktop, then any that is known.
Future<List<TerminalLaunch>> linuxTerminals(
  TerminalSystem system,
  String folder,
) async {
  final flatpak = system.inFlatpak;
  if (flatpak && !_sharedWithFlatpak(folder)) {
    throw const TerminalFailed(
      'This folder belongs to the Flatpak. A terminal outside of it cannot open '
      'it.',
    );
  }
  final own = system.environment;
  final env = terminalEnvironment(own, os: system.os);
  // The programs of the computer itself, as a Flatpak sees them.
  final root = flatpak ? '/run/host' : '';

  Future<String?> find(String name) async {
    for (final at in _programFolders) {
      if (await system.isProgram('$root$at/$name')) return '$at/$name';
    }
    return null;
  }

  Future<String?> ask(String exe, List<String> args) => flatpak
      ? system.ask(_flatpakSpawn, ['--host', exe, ...args])
      : system.ask(exe, args);

  final launches = <TerminalLaunch>[];
  void add(String exe, List<String> args) => launches.add(
    TerminalLaunch(
      flatpak ? _flatpakSpawn : exe,
      // It passes on the folder that it is started in itself.
      flatpak ? ['--host', exe, ...args] : args,
      folder: folder,
      environment: env,
    ),
  );
  final tried = <String>{};
  Future<bool> addKnown(String? name) async {
    final args = linuxTerminalArgs[name];
    if (args == null) return false;
    if (!tried.add(name!)) return true;
    final exe = await find(name);
    if (exe != null) add(exe, args);
    return exe != null;
  }

  if (await find('xdg-terminal-exec') case final exe?) {
    // Early versions would take the option for a command to run.
    final tells =
        (await system.readText('$root$exe'))?.contains('--print-id') ?? false;
    final entry = tells ? await ask(exe, const ['--print-id']) : null;
    final name = entry?.trim().split(':').first.replaceFirst('.desktop', '');
    if (!await addKnown(_byDesktopEntry[name] ?? name)) add(exe, const []);
  }

  final desktops = [
    for (final d in (own['XDG_CURRENT_DESKTOP'] ?? '').split(':'))
      d.toLowerCase(),
  ];
  for (final d in desktops) {
    if (_settings[d] case final schema?) {
      if (await find('gsettings') case final gsettings?) {
        final said = await ask(gsettings, ['get', schema, 'exec']);
        await addKnown(_programName(said));
      }
    }
    if (d == 'kde') {
      await addKnown(_programName(await _kdeTerminal(system)));
    }
    if (d == 'xfce') {
      if (await find('exo-open') case final exo?) {
        add(exo, _exoArgs);
      }
    }
  }
  // Debian's own setting. What it names can be a wrapper with its own options.
  if (await find('x-terminal-emulator') case final exe?) {
    final target = await system.linkTarget('$root$exe');
    await addKnown(
      target?.split('/').last.replaceFirst(RegExp(r'\.wrapper$'), ''),
    );
  }
  for (final d in desktops) {
    for (final name in _byDesktop[d] ?? const <String>[]) {
      await addKnown(name);
    }
  }
  for (final name in linuxTerminalArgs.keys) {
    await addKnown(name);
  }
  return launches;
}

const _exoArgs = ['--launch', 'TerminalEmulator'];
const _flatpakSpawn = '/usr/bin/flatpak-spawn';

/// The program that a setting names, or null when it is more than a name: a
/// command line is not taken apart here, and nothing in it is run.
String? _programName(String? setting) {
  var text = setting?.trim() ?? '';
  if (text.length > 1 && text.startsWith("'") && text.endsWith("'")) {
    text = text.substring(1, text.length - 1);
  }
  final at = text.lastIndexOf('/');
  if (at >= 0 && !_programFolders.contains(text.substring(0, at))) return null;
  return text.substring(at + 1);
}

Future<String?> _kdeTerminal(TerminalSystem system) async {
  final home = system.environment['HOME'] ?? '';
  // A Flatpak has a settings folder of its own, and this is about the desktop.
  final config = system.inFlatpak
      ? null
      : system.environment['XDG_CONFIG_HOME'];
  final text = await system.readText(
    '${config == null || !config.startsWith('/') ? '$home/.config' : config}'
    '/kdeglobals',
  );
  var section = '';
  for (final line in (text ?? '').split('\n')) {
    final l = line.trim();
    if (l.startsWith('[')) section = l;
    if (section == '[General]' && l.startsWith('TerminalApplication=')) {
      return l.substring(l.indexOf('=') + 1);
    }
  }
  return null;
}

/// Whether [folder] is the same one outside of the Flatpak. These are its own,
/// whatever it may see of the computer.
bool _sharedWithFlatpak(String folder) {
  bool within(String top) => folder == top || folder.startsWith('$top/');
  if (const ['/run/media', '/var/home', '/var/mnt', '/var/srv'].any(within)) {
    return true;
  }
  return folder != '/' &&
      !const [
        ...['/app', '/bin', '/boot', '/dev', '/efi', '/etc', '/lib', '/lib32'],
        ...['/lib64', '/proc', '/root', '/run', '/sbin', '/sys', '/tmp'],
        ...['/usr', '/var'],
      ].any(within);
}

// ---- The environment ----

/// Ours without what a terminal must not get: the engine's password for the
/// config and whatever else rclone reads, and what is true for this process
/// alone.
Map<String, String> terminalEnvironment(
  Map<String, String> own, {
  required TargetPlatform os,
}) {
  final windows = os == TargetPlatform.windows;
  final list = windows ? ';' : ':';
  final appImage = windows ? null : own['APPDIR'];
  final env = <String, String>{};
  own.forEach((name, value) {
    final key = name.toUpperCase();
    // RCLONE_CONFIG is a path, and the rclone of the user needs it to find the
    // same remotes. RCLONE_CONFIG_PASS and RCLONE_CONFIG_<REMOTE>_<KEY> are not.
    if (key.startsWith('RCLONE_') && key != 'RCLONE_CONFIG') return;
    // The password of the Web UI among them.
    if (key.startsWith('AIRCLONE_')) return;
    if (_oursAlone.contains(key)) return;
    if (appImage != null && appImage.isNotEmpty) {
      if (_appImageOnly.contains(key)) return;
      if (value.contains(appImage)) {
        value = [
          for (final part in value.split(list))
            if (part != appImage && !part.startsWith('$appImage/')) part,
        ].join(list);
        if (value.isEmpty) return;
      }
    }
    // An entry without a full path means the folder that the terminal is in.
    if (key == 'PATH') {
      value = [
        for (final part in value.split(list))
          if (windows ? _fullPath.hasMatch(part) : part.startsWith('/')) part,
      ].join(list);
    }
    env[name] = value;
  });
  return env;
}

final _fullPath = RegExp(r'^"?([A-Za-z]:|\\)\\');

const _oursAlone = {
  // The folder that we were started in.
  ...{'PWD', 'OLDPWD'},
  // They belong to our start. Ghostty opens the home folder with the last two.
  ...{'DESKTOP_STARTUP_ID', 'XDG_ACTIVATION_TOKEN'},
  ...{'GIO_LAUNCHED_DESKTOP_FILE', 'GIO_LAUNCHED_DESKTOP_FILE_PID'},
};
const _appImageOnly = {'APPIMAGE', 'APPDIR', 'ARGV0', 'OWD'};

/// The value of [name] in the environment of Windows, where case is nothing.
String? _value(Map<String, String> environment, String name) {
  for (final MapEntry(:key, :value) in environment.entries) {
    if (key.toUpperCase() == name) return value;
  }
  return null;
}
