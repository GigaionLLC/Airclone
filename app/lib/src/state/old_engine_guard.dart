/// What an rclone before 1.76.1 may not be asked to do.
///
/// 1.76.0 stopped the local backend from removing outside its root through a
/// link, and 1.76.1 did the same for more ways of reading, writing and moving.
/// So on an older engine nothing is done to a link on this computer, or through
/// one, or to a folder that holds one. It is asked here, in front of the engine
/// itself, so that no screen, scheduled run, command or Assistant goes around
/// it. A command in rclone's own words runs only when it just reads. What cannot
/// be found out, or not in time, is refused.
///
/// The look comes before the engine acts, so somebody who can write in the
/// folder could put a link there in between. That is part of what "older
/// versions have known security holes" means, and the app says so.
library;

import 'dart:async';
import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';

import '../rclone/rclone_engine.dart';
import 'name_conflict.dart';
import 'remote_nature.dart';
import 'transfer_options.dart';

/// The first engine that is trusted with links.
const kTrustedWithLinks = '1.76.1';

/// Why a saved task with [options] cannot run with the engine behind [client]:
/// it is two-way and that engine is too old for it. Null when it can, or when
/// the engine does not say which it is; [OldEngineGuard] still stands then.
///
/// A schedule asks before it runs, so that the task is not counted as run and
/// runs by itself once the engine is new enough, and its history says why once.
Future<String?> twoWayOff(RcloneClient? client, TransferOptions options) async {
  if (client == null || options.mode != TransferMode.bisync || options.dryRun) {
    return null;
  }
  final String? version;
  try {
    version = await RcApi(client).core.version();
  } catch (_) {
    return null;
  }
  if (version == null ||
      RcloneEngine.compareRcloneVersions(version, kTrustedWithLinks) >= 0) {
    return null;
  }
  return 'Not run: two-way sync is off with rclone $version. It runs again by '
      'itself once you are back on rclone $kTrustedWithLinks.';
}

/// The folder [root] on this computer, and what is asked for below it.
typedef _Spot = ({String root, String below});

/// Under this key a [Zone] says whether the one who asked has stopped, as a
/// `bool Function()`. The look for links then ends at once.
const kLookStopped = #airclone.lookStopped;

/// What an archive of the app's own is asked about, with the words of its
/// command under `arg`.
const kArchiveCreate = 'airclone/archive';

class OldEngineGuard {
  OldEngineGuard(this._client, {this.limit = const Duration(seconds: 30)});

  /// How long the look for links may take.
  final Duration limit;

  /// The engine itself. Only what reads is asked of it here.
  final RcloneClient _client;
  String? _version;

  static const _way = 'Switch to rclone $kTrustedWithLinks in Settings.';

  /// The only commands that run below [kTrustedWithLinks]. None of them changes
  /// anything by itself; what a switch of theirs would write is refused apart.
  static const _reading = {
    'about', 'cat', 'check', 'cryptcheck', 'hashsum', 'help', 'listremotes',
    'ls', 'lsd', 'lsf', 'lsjson', 'lsl', 'md5sum', 'sha1sum', 'size',
    'tree', 'version', //
  };

  /// Switches that make a reading command write a file.
  static const _writing = {
    '--log-file', '--combined', '--differ', '--match', '--missing-on-src',
    '--missing-on-dst', '--error', '--output', '--output-file',
    '--cpuprofile', '--memprofile', //
  };

  /// Whether the command [words] only reads. The first word has to be one of the
  /// known verbs itself: a switch before it, another verb, an alias or `rc` is
  /// not, and neither is anything after `--`.
  static bool _onlyReads(List<String> words) {
    if (words.isEmpty || !_reading.contains(words.first)) return false;
    for (final word in words.skip(1)) {
      if (word == '--') return false;
      // `--rc`, `--rc=true`, `--rc-addr` and the rest open a remote control in
      // the new process, with nothing in front of it.
      if (RegExp(r'^--rc($|[=-])').hasMatch(word)) return false;
      if (_writing.contains(word.split('=').first)) return false;
      // `-o` of `tree`, also among other one-letter switches.
      if (words.first == 'tree' && RegExp('^-[^-]*o').hasMatch(word)) {
        return false;
      }
    }
    return true;
  }

  /// Throws a [RcloneException] when [method] may not be run.
  Future<void> check(String method, Map<String, dynamic> params) async {
    final asked = _asked(method, params);
    if (asked == null) return;
    final version = _version ??= await RcApi(_client).core.version();
    if (version != null &&
        RcloneEngine.compareRcloneVersions(version, kTrustedWithLinks) >= 0) {
      return;
    }
    final running = version ?? 'of an unknown version';
    RcloneException no(String why) =>
        RcloneException(method, '$why Nothing was changed. $_way');
    if (asked.refused case final why?) {
      throw no('$why with rclone $running.');
    }
    final unknown =
        'Airclone cannot tell whether there are links in this, and rclone '
        '$running is not safe with them.';
    final bool? links;
    try {
      links = await _bounded((over) async {
        bool? all = false;
        for (final (:fs, :path, :tree) in asked.places) {
          final here = await _links(fs, path, tree, over);
          if (here == true) return true;
          if (here == null) all = null;
        }
        return all;
      });
    } on _Unfinished catch (e) {
      throw no(
        '${e.stopped ? 'Stopped while looking' : 'Looking'} for links '
        '${e.stopped ? '' : 'took too long '}in this, and rclone $running is '
        'not safe with them.',
      );
    } catch (_) {
      throw no(unknown);
    }
    if (links == null) throw no(unknown);
    if (links) {
      throw no(
        'There is a link to another place in this, and rclone $running is not '
        'safe with links.',
      );
    }
  }

  /// [look], but no longer than [limit] and not after a stop. Also when a folder
  /// never answers, as on a share that is gone.
  Future<T> _bounded<T>(Future<T> Function(bool Function() over) look) {
    final stopped = Zone.current[kLookStopped] as bool Function()?;
    final watch = Stopwatch()..start();
    final done = Completer<T>();
    var given = false;
    bool over() => given;
    void giveUp() {
      final byUser = stopped?.call() ?? false;
      if (!byUser && watch.elapsed < limit) return;
      given = true;
      if (!done.isCompleted) done.completeError(_Unfinished(byUser));
    }

    giveUp();
    if (done.isCompleted) return done.future;
    final beat = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => giveUp(),
    );
    look(over).then(
      (value) {
        giveUp();
        if (!done.isCompleted) done.complete(value);
      },
      onError: (Object e, StackTrace s) {
        if (!done.isCompleted) done.completeError(e, s);
      },
    );
    return done.future.whenComplete(beat.cancel);
  }

  /// What [method] would change or go through, or why it never runs. Null when
  /// it changes nothing.
  ({List<({String fs, String path, bool tree})> places, String? refused})?
  _asked(String method, Map<String, dynamic> p) {
    ({String fs, String path, bool tree}) at(
      String fs,
      String path, [
      bool tree = false,
    ]) => (fs: '${p[fs] ?? ''}', path: '${p[path] ?? ''}', tree: tree);
    ({List<({String fs, String path, bool tree})> places, String? refused}) no(
      String why,
    ) => (places: const [], refused: why);
    if (method == 'core/command') {
      final words = [
        '${p['command'] ?? ''}',
        for (final a in p['arg'] is List ? p['arg'] as List : const []) '$a',
      ];
      // `opt` would add switches that are not among the words.
      final opt = p['opt'];
      return _onlyReads(words) && (opt == null || (opt is Map && opt.isEmpty))
          ? null
          : no(
              'Only commands that just read are run (${_reading.join(', ')}; '
              'the command first, its switches after it), as others are not '
              'safe',
            );
    }
    // Several calls in one, which would go by unseen.
    if (method == 'job/batch' || method == 'backend/command') {
      return no('This is not safe');
    }
    // Only two-way sync knows a `dryRun` of its own. Any other call carries it
    // out for real, so it is looked at like every other.
    if (method == 'sync/bisync') {
      return p['dryRun'] == true ? null : no('Two-way sync is not safe');
    }
    final places = switch (method) {
      'operations/deletefile' ||
      'operations/rmdir' ||
      'operations/mkdir' ||
      'operations/copyurl' ||
      'operations/uploadfile' => [at('fs', 'remote')],
      'operations/purge' ||
      'operations/rmdirs' ||
      'operations/delete' ||
      'mount/mount' ||
      'serve/start' => [at('fs', 'remote', true)],
      'operations/copyfile' || 'operations/movefile' => [
        at('srcFs', 'srcRemote'),
        at('dstFs', 'dstRemote'),
      ],
      'sync/copy' || 'sync/move' || 'sync/sync' => [
        at('srcFs', '', true),
        at('dstFs', '', true),
        if (p['_config'] case {'BackupDir': final String dir})
          (fs: dir, path: '', tree: true),
      ],
      // Every word of it that is not a switch can be a place.
      kArchiveCreate => [
        for (final a in (p['arg'] as List).skip(1))
          if (!'$a'.startsWith('-'))
            (fs: '$a', path: '', tree: true)
          else if ('$a'.contains('='))
            (fs: '$a'.substring('$a'.indexOf('=') + 1), path: '', tree: true),
      ],
      _ => null,
    };
    return places == null ? null : (places: places, refused: null);
  }

  /// Whether there is a link on the way to [path] in [fs], or, for a [tree],
  /// anywhere in it. Null when that cannot be told.
  Future<bool?> _links(
    String fs,
    String path,
    bool tree,
    bool Function() over,
  ) async {
    // The mark under which rclone shows a link as a file.
    const mark = '.rclonelink';
    if (fs.contains('links=true') && path.endsWith(mark)) {
      path = path.substring(0, path.length - mark.length);
    }
    final spots = await _spots(fs, path, 0);
    if (spots == null) return null;
    for (final spot in spots) {
      if (await _linkOn(spot, tree, over)) return true;
    }
    return false;
  }

  /// Where [path] in [fs] is on this computer: nowhere for a cloud or a server,
  /// several places for a remote that puts folders together, null when that
  /// cannot be told. Where the names differ, the whole folder is taken.
  Future<List<_Spot>?> _spots(String fs, String path, int depth) async {
    if (fs.isEmpty) return const [];
    if (depth > 8) return null;
    final parts = placeOf(fs);
    final head = parts.first;
    final below = [
      ...parts.skip(1),
      ...path.split('/'),
    ].where((s) => s.isNotEmpty).join('/');
    if (Natures.isDisk(fs)) return [(root: fs, below: path)];
    final (:name, :options) = Natures.partsOf(head);
    final Map<String, Object?> config = name.startsWith(':')
        ? {'type': name.substring(1), ...options}
        : {...await RcApi(_client).config.get(name), ...options};
    final type = config['type'];
    final remote = config['remote'];
    if (type == null) return null;
    if (type == 'local') {
      final windows = RegExp('^[A-Za-z]:').hasMatch(below);
      return [
        (
          root: windows
              ? '${below.substring(0, 2)}/'
              : head.endsWith('/')
              ? '/'
              : '.',
          below: windows ? below.substring(2) : below,
        ),
      ];
    }
    if (const {'alias', 'chunker', 'hasher'}.contains(type)) {
      return remote is String ? _spots(remote, below, depth + 1) : null;
    }
    if (const {'crypt', 'compress'}.contains(type)) {
      return remote is String ? _spots(remote, '', depth + 1) : null;
    }
    final upstreams = config['upstreams'];
    if ((type == 'union' || type == 'combine') && upstreams is String) {
      final all = <_Spot>[];
      for (var up in upstreams.split(
        RegExp(r'\s+(?=(?:[^"]*"[^"]*")*[^"]*$)'),
      )) {
        up = up.replaceAll('"', '');
        if (up.isEmpty) continue;
        var rest = below;
        if (type == 'combine') {
          final label = up.substring(0, up.indexOf('=') + 1);
          up = up.substring(label.length);
          final first = below.split('/').first;
          if (first.isNotEmpty) {
            if ('$first=' != label) continue;
            rest = below.substring(first.length);
          }
        } else {
          up = up.replaceFirst(RegExp(r':(ro|nc|writeback(=\d+)?)$'), '');
        }
        final its = await _spots(up, rest, depth + 1);
        if (its == null) return null;
        all.addAll(its);
      }
      return all;
    }
    // Something else on top of another remote: fine only if nothing is here.
    for (final under in [remote, upstreams]) {
      if (under is! String || !under.contains(RegExp('[:/]'))) continue;
      final its = await _spots(under, '', depth + 1);
      if (its == null || its.isNotEmpty) return null;
    }
    return const [];
  }

  Future<bool> _linkOn(_Spot spot, bool tree, bool Function() over) async {
    Future<bool> isLink(String path) async =>
        await FileSystemEntity.type(path, followLinks: false) ==
        FileSystemEntityType.link;
    var at = spot.root.replaceAll('\\', '/');
    // `\\?\` in front of a path of Windows is looked past: behind it Windows
    // takes a path only with `\`, and the look uses `/`.
    if (Platform.isWindows) {
      at = at
          .replaceFirst(RegExp(r'^//[?.]/UNC/', caseSensitive: false), '//')
          .replaceFirst(RegExp(r'^//[?.]/(?=[A-Za-z]:)'), '');
    }
    while (at.length > 1 && at.endsWith('/') && !at.endsWith(':/')) {
      at = at.substring(0, at.length - 1);
    }
    // The folders of the path to the root, but not one directly in `/`, which
    // is the system's (`/tmp` on a Mac). On a drive of Windows every one.
    final way = at.split('/');
    final first = Platform.isWindows && at.indexOf(':') == 1 ? 2 : 3;
    for (var i = first; i <= way.length; i++) {
      if (await isLink(way.take(i).join('/'))) return true;
    }
    // There `\` parts folders too; anywhere else it is part of a name.
    final below = Platform.isWindows
        ? spot.below.replaceAll('\\', '/')
        : spot.below;
    for (final part in below.split('/')) {
      if (part.isEmpty) continue;
      at = at.endsWith('/') ? '$at$part' : '$at/$part';
      if (await isLink(at)) return true;
    }
    if (!tree) return false;
    if (await FileSystemEntity.type(at) != FileSystemEntityType.directory) {
      return false;
    }
    // Throws where a folder cannot be read, and that is refused.
    await for (final entry in Directory(
      at,
    ).list(recursive: true, followLinks: false)) {
      if (entry is Link) return true;
      // Nobody waits for this any more; leaving the loop ends the listing.
      if (over()) return false;
    }
    return false;
  }
}

/// The look ran out of time, or was [stopped].
class _Unfinished implements Exception {
  _Unfinished(this.stopped);
  final bool stopped;
}
