/// The fonts of the web version: its own copies, never Google's server.
///
/// In a browser an app cannot use the fonts of the system. Flutter's web engine
/// fetches one for each script it meets (Chinese, Arabic, emoji, ...), and would
/// ask fonts.gstatic.com. web/flutter_bootstrap.js points it at [webFontsDir]
/// inside our own files instead, and this puts the fonts there. It also takes
/// out what a package puts into the build that no browser of ours loads
/// ([webUnusedDirs]).
///
///     cd app
///     flutter build web --release --no-web-resources-cdn
///     dart tool/web_fonts.dart fetch            into build/web
///     dart tool/web_fonts.dart fetch --from DIR use fonts already in DIR
///     dart tool/web_fonts.dart check DIR        is a packaged copy complete?
///     dart tool/web_fonts.dart renew            after a Flutter update
///
/// With --from, DIR holds the files at the paths web_fonts.sha256 lists. Every
/// one is checked before anything is placed; a missing or different file fails.
///
/// Which fonts: the list inside the installed Flutter. That they are the ones we
/// looked at: web_fonts.sha256. About 22 MB, so they are not in git; a browser
/// loads only the pieces a page needs, most below 40 KB, color emoji up to 700 KB.
library;

import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// Inside the web files. web/flutter_bootstrap.js and webui_assets.dart name it too.
const webFontsDir = 'fallback-fonts';
const webFontsLicense = 'OFL.txt';

/// Inside a web build, and not to be shipped. flutter_zxing adds its scanner
/// ready-built (.wasm) to every web build. The web version offers no scanner,
/// and a binary that nobody here built keeps a package out of F-Droid and
/// Flathub.
const webUnusedDirs = ['assets/packages/flutter_zxing'];

/// Where the engine would look. The only host this ever talks to.
final googleFonts = Uri.parse('https://fonts.gstatic.com/s/');

const _renewHint =
    'Renew them: cd app && dart tool/web_fonts.dart renew '
    '(then read the change to web_fonts.sha256 and commit it).';

class WebFontsError implements Exception {
  WebFontsError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// `notosansthai/v25/x.woff2` and nothing that could leave the folder.
final _fontPath = RegExp(
  r'^[a-z0-9]+/v[0-9]+/[A-Za-z0-9_-]+(\.[0-9]+)?\.woff2$',
);

String fontFamilyOf(String path) => path.split('/').first;

/// The paths in the engine's font_fallback_data.dart.
Set<String> fontsWantedBy(String engineSource) {
  final paths = {
    for (final m in RegExp(r"'([^'\s]+\.woff2)'").allMatches(engineSource))
      m[1]!,
  };
  final odd = paths.where((p) => !_fontPath.hasMatch(p));
  if (paths.isEmpty || odd.isNotEmpty) {
    throw WebFontsError(
      'Flutter keeps its list of web fonts in another way now '
      '(${paths.isEmpty ? 'none found' : odd.first}): '
      'app/tool/web_fonts.dart has to learn it.',
    );
  }
  return paths;
}

/// Path to SHA-256, from lines as sha256sum writes them.
Map<String, String> readSums(String text) {
  final sums = <String, String>{};
  for (final line in text.split('\n')) {
    final l = line.trim();
    if (l.isEmpty || l.startsWith('#')) continue;
    final m = RegExp(r'^([0-9a-f]{64})  (\S+)$').firstMatch(l);
    if (m == null || !_fontPath.hasMatch(m[2]!)) {
      throw WebFontsError('web_fonts.sha256 has a bad line: $l');
    }
    sums[m[2]!] = m[1]!;
  }
  return sums;
}

String writeSums(Map<String, String> sums) {
  final paths = sums.keys.toList()..sort();
  return [
    '# The fonts of the web version, checked by app/tool/web_fonts.dart, which also writes this.',
    for (final p in paths) '${sums[p]}  $p',
    '',
  ].join('\n');
}

/// Throws, in one line, when the installed Flutter wants other fonts.
void checkSameList(Set<String> wanted, Set<String> known) {
  final added = wanted.difference(known).length;
  final removed = known.difference(wanted).length;
  if (added + removed == 0) return;
  throw WebFontsError(
    'This Flutter wants other web fonts than app/tool/web_fonts.sha256 lists '
    '($added new, $removed gone). $_renewHint',
  );
}

/// Families [license] has no `family: copyright` line for.
List<String> familiesWithoutLicense(Iterable<String> paths, String license) {
  final named = {
    for (final m in RegExp(
      r'^([a-z0-9]+): \S',
      multiLine: true,
    ).allMatches(license))
      m[1]!,
  };
  return (paths.map(fontFamilyOf).toSet().difference(named).toList()..sort());
}

String _sum(List<int> bytes) => sha256.convert(bytes).toString();

/// What is wrong with the fonts in [webDir], a build or a packaged copy of one.
/// Empty when they are complete.
List<String> problemsIn(Directory webDir, Map<String, String> sums) {
  final problems = <String>[];
  final bootstrap = File('${webDir.path}/flutter_bootstrap.js');
  if (!bootstrap.existsSync() ||
      !RegExp(
        'fontFallbackBaseUrl["\']?\\s*:\\s*["\']$webFontsDir/["\']',
      ).hasMatch(bootstrap.readAsStringSync())) {
    problems.add('flutter_bootstrap.js does not point at $webFontsDir/');
  }
  final license = File('${webDir.path}/$webFontsDir/$webFontsLicense');
  if (!license.existsSync()) {
    problems.add('missing: $webFontsDir/$webFontsLicense');
  } else {
    for (final f in familiesWithoutLicense(
      sums.keys,
      license.readAsStringSync(),
    )) {
      problems.add('no copyright line in $webFontsLicense for $f');
    }
  }
  for (final path in webUnusedDirs) {
    if (Directory('${webDir.path}/$path').existsSync()) {
      problems.add('not to be shipped: $path');
    }
  }
  if (sums.isEmpty) problems.add('web_fonts.sha256 lists nothing');
  sums.forEach((path, sum) {
    final file = File('${webDir.path}/$webFontsDir/$path');
    if (!file.existsSync()) {
      problems.add('missing: $webFontsDir/$path');
    } else if (_sum(file.readAsBytesSync()) != sum) {
      problems.add('damaged: $webFontsDir/$path');
    }
  });
  return problems;
}

/// Fetches fonts into [cache], a few at a time.
class FontFetcher {
  FontFetcher({
    required this.cache,
    Uri? from,
    this.parallel = 6,
    this.attempts = 5,
    this.pause = const Duration(seconds: 1),
  }) : from = from ?? googleFonts;

  final Directory cache;
  final Uri from;
  final int parallel;
  final int attempts;

  /// Before the second attempt; doubled each time after.
  final Duration pause;

  int downloaded = 0;

  /// The cached file of each path. A path with a sum in [sums] is taken from the
  /// cache when it is right there, and refused when the server sends another.
  Future<Map<String, File>> fetch(
    Iterable<String> paths,
    Map<String, String> sums,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..maxConnectionsPerHost = parallel;
    final todo = paths.toList();
    final got = <String, File>{};
    Future<void> worker() async {
      while (todo.isNotEmpty) {
        final path = todo.removeLast();
        got[path] = await _one(client, path, sums[path]);
      }
    }

    try {
      await Future.wait([
        for (var i = 0; i < parallel; i++) worker(),
      ], eagerError: true);
    } finally {
      todo.clear();
      client.close(force: true);
    }
    return got;
  }

  Future<File> _one(HttpClient client, String path, String? sum) async {
    final file = File('${cache.path}/$path');
    if (sum != null &&
        file.existsSync() &&
        _sum(file.readAsBytesSync()) == sum) {
      return file;
    }
    final url = from.resolve(path);
    for (var attempt = 1; ; attempt++) {
      try {
        final bytes = await _get(
          client,
          url,
        ).timeout(const Duration(seconds: 60));
        if (sum != null && _sum(bytes) != sum) {
          throw WebFontsError(
            '$url is not the file web_fonts.sha256 describes. Do not ship it '
            'before somebody has looked. $_renewHint',
          );
        }
        file.parent.createSync(recursive: true);
        // Never half a file under the real name.
        final part = File('${file.path}.part')..writeAsBytesSync(bytes);
        part.renameSync(file.path);
        downloaded++;
        return file;
      } on Exception catch (e) {
        if (e is WebFontsError) rethrow;
        if (attempt >= attempts) {
          throw WebFontsError('Could not fetch $url: $e');
        }
        await Future<void>.delayed(pause * (1 << (attempt - 1)));
      }
    }
  }

  Future<List<int>> _get(HttpClient client, Uri url) async {
    final request = await client.getUrl(url);
    request.followRedirects = false; // nothing from anywhere else
    final response = await request.close();
    final bytes = await response.fold(<int>[], (all, b) => all..addAll(b));
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('status ${response.statusCode}');
    }
    // "wOF2": an error page with status 200 is not a font.
    if (bytes.length < 48 || String.fromCharCodes(bytes.take(4)) != 'wOF2') {
      throw const HttpException('not a woff2 font');
    }
    return bytes;
  }
}

/// Reads every font in [sums] from [source], refusing a missing or changed one.
Map<String, File> localFonts(Directory source, Map<String, String> sums) {
  if (!source.existsSync()) {
    throw WebFontsError('No folder of web fonts at ${source.path}.');
  }
  final problems = <String>[];
  final got = <String, File>{};
  if (sums.isEmpty) problems.add('web_fonts.sha256 lists nothing');
  sums.forEach((path, sum) {
    final file = File('${source.path}/$path');
    if (!file.existsSync()) {
      problems.add('missing: $path');
    } else if (_sum(file.readAsBytesSync()) != sum) {
      problems.add('damaged: $path');
    } else {
      got[path] = file;
    }
  });
  if (problems.isNotEmpty) {
    throw WebFontsError(
      'The web fonts in ${source.path} are not complete (${problems.length}): '
      '${problems.take(5).join('; ')}. '
      'Each one must match app/tool/web_fonts.sha256.',
    );
  }
  return got;
}

/// Removes [webUnusedDirs] from the build in [webDir].
void removeUnused(Directory webDir) {
  for (final path in webUnusedDirs) {
    final dir = Directory('${webDir.path}/$path');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}

/// Puts [fonts] into [webDir] and removes the ones of an earlier Flutter.
void placeFonts(Map<String, File> fonts, Directory webDir) {
  final dir = Directory('${webDir.path}/$webFontsDir');
  if (dir.existsSync()) {
    for (final old in dir.listSync().whereType<Directory>()) {
      old.deleteSync(recursive: true);
    }
  }
  fonts.forEach((path, from) {
    final to = File('${dir.path}/$path');
    to.parent.createSync(recursive: true);
    from.copySync(to.path);
  });
}

Future<void> main(List<String> args) async {
  final app = File.fromUri(Platform.script).parent.parent;
  final sumsFile = File('${app.path}/tool/web_fonts.sha256');
  final cache = Directory('${app.path}/.dart_tool/web_fonts');
  final license = File('${app.path}/web/$webFontsDir/$webFontsLicense');

  Set<String> wanted() {
    // <flutter>/bin/cache/dart-sdk/bin/dart
    final flutterCache = File(
      Platform.resolvedExecutable,
    ).parent.parent.parent.path;
    final list = File(
      '$flutterCache/flutter_web_sdk/lib/ui/src/engine/font_fallback_data.dart',
    );
    if (!list.existsSync()) {
      throw WebFontsError(
        'No list of web fonts at ${list.path}. Use the dart that comes with '
        'Flutter, after "flutter build web" or "flutter precache --web".',
      );
    }
    return fontsWantedBy(list.readAsStringSync());
  }

  Map<String, String> known() => readSums(sumsFile.readAsStringSync());

  void check(Directory dir) {
    final sums = known();
    final problems = problemsIn(dir, sums);
    if (problems.isNotEmpty) {
      throw WebFontsError(
        'The web files in ${dir.path} are not right (${problems.length}): '
        '${problems.take(5).join('; ')}. '
        'Put them right: cd app && dart tool/web_fonts.dart fetch',
      );
    }
    stdout.writeln('Web fonts complete: ${sums.length} files in ${dir.path}');
  }

  try {
    switch (args) {
      case ['fetch', ...final rest]:
        String? from;
        final positional = <String>[];
        for (var i = 0; i < rest.length; i++) {
          final arg = rest[i];
          if (arg == '--from') {
            if (i + 1 >= rest.length) {
              throw WebFontsError('--from needs a folder');
            }
            from = rest[++i];
          } else if (arg.startsWith('--from=')) {
            from = arg.substring('--from='.length);
            if (from.isEmpty) throw WebFontsError('--from needs a folder');
          } else if (arg.startsWith('-')) {
            throw WebFontsError('unknown option: $arg');
          } else {
            positional.add(arg);
          }
        }
        if (positional.length > 1) {
          throw WebFontsError('fetch takes at most one web folder');
        }
        final web = Directory(
          positional.isEmpty ? '${app.path}/build/web' : positional.single,
        );
        if (!File('${web.path}/index.html').existsSync()) {
          throw WebFontsError('No web build in ${web.path}: build it first.');
        }
        final sums = known();
        checkSameList(wanted(), sums.keys.toSet());
        if (from != null) {
          final fonts = localFonts(Directory(from), sums);
          placeFonts(fonts, web);
          stdout.writeln('Web fonts: ${fonts.length} taken from $from.');
        } else {
          final fetcher = FontFetcher(cache: cache);
          placeFonts(await fetcher.fetch(sums.keys, sums), web);
          stdout.writeln('Web fonts: ${fetcher.downloaded} downloaded.');
        }
        removeUnused(web);
        check(web);
      case ['check', final dir]:
        check(Directory(dir));
      case ['renew']:
        final paths = wanted();
        final old = sumsFile.existsSync() ? known() : const <String, String>{};
        final files = await FontFetcher(cache: cache).fetch(paths, old);
        final sums = {
          for (final e in files.entries) e.key: _sum(e.value.readAsBytesSync()),
        };
        sumsFile.writeAsStringSync(writeSums(sums));
        final bytes = files.values.fold(0, (n, f) => n + f.lengthSync());
        stdout.writeln('${sums.length} fonts, $bytes bytes, sums written.');
        final unnamed = familiesWithoutLicense(
          paths,
          license.existsSync() ? license.readAsStringSync() : '',
        );
        if (unnamed.isNotEmpty) {
          throw WebFontsError(
            'New families: ${unnamed.join(', ')}. Look up the license of each '
            'and add its copyright line to app/web/$webFontsDir/$webFontsLicense.',
          );
        }
      default:
        throw WebFontsError(
          'usage: dart tool/web_fonts.dart fetch [--from DIR] [DIR] | check DIR | renew',
        );
    }
  } on WebFontsError catch (e) {
    // ::error:: puts the line on the summary page of a GitHub run.
    stderr.writeln(
      '${Platform.environment['GITHUB_ACTIONS'] == 'true' ? '::error::' : ''}$e',
    );
    exitCode = 1;
  }
}
