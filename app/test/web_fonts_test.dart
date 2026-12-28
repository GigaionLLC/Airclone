import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:airclone/src/webui/web_font_licenses.dart';
import 'package:airclone/src/webui/webui_assets.dart';

import '../tool/web_fonts.dart';

const thai = 'notosansthai/v25/abc-D_e.woff2';
const emoji = 'notocoloremoji/v32/xyz.3.woff2';

List<int> font(String text) => utf8.encode('wOF2${text.padRight(60, '.')}');
String sum(List<int> bytes) => sha256.convert(bytes).toString();

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('acl_web_fonts'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('what this repo ships', () {
    final sums = readSums(File('tool/web_fonts.sha256').readAsStringSync());

    test('the sums cover every script, and are written the same way', () {
      expect(sums.length, greaterThan(700));
      final families = sums.keys.map(fontFamilyOf).toSet();
      expect(
        families,
        containsAll([
          'notosans', 'notosanssc', 'notosanstc', 'notosansjp', 'notosanskr', //
          'notosansarabic', 'notosanshebrew', 'notosansdevanagari',
          'notosansthai', 'notocoloremoji', 'notosanssymbols',
        ]),
      );
      expect(
        writeSums(sums),
        File('tool/web_fonts.sha256').readAsStringSync().replaceAll('\r', ''),
      );
    });

    test('every family has its copyright line above the license text', () {
      final text = File('web/fallback-fonts/OFL.txt').readAsStringSync();
      expect(familiesWithoutLicense(sums.keys, text), isEmpty);
      expect(text, contains('SIL OPEN FONT LICENSE Version 1.1'));
      expect(text, contains('OTHER DEALINGS IN THE FONT SOFTWARE.'));
    });

    test('the page loads fonts from itself, relative to where it is', () {
      // Everything but the font files: those are not in git.
      final wrong = problemsIn(Directory('web'), sums);
      expect(wrong.where((p) => !p.endsWith('.woff2')), isEmpty);
      expect(wrong, hasLength(sums.length));
      expect(kWebUiFontsDirName, webFontsDir);
    });

    test('the scanner\'s ready-built files are taken out of a web build', () {
      final web = Directory('${tmp.path}/web');
      final scanner = File(
        '${web.path}/assets/packages/flutter_zxing/assets/web/fzx.wasm',
      )..createSync(recursive: true);
      final other = File('${web.path}/assets/packages/pdfrx/assets/pdfium.wasm')
        ..createSync(recursive: true);
      const problem = 'not to be shipped: assets/packages/flutter_zxing';
      expect(problemsIn(web, const {}), contains(problem));

      removeUnused(web);
      expect(scanner.existsSync(), isFalse);
      expect(other.existsSync(), isTrue);
      expect(problemsIn(web, const {}), isNot(contains(problem)));
      removeUnused(web); // nothing there: nothing to do
    });

    test('every workflow that builds the web files adds and checks them', () {
      var builds = 0;
      for (final f in Directory('../.github/workflows').listSync()) {
        final text = File(f.path).readAsStringSync();
        final built = 'run: flutter build web '.allMatches(text).length;
        if (built == 0) continue;
        builds += built;
        int count(String s) => s.allMatches(text).length;
        expect(count('run: dart tool/web_fonts.dart fetch'), built);
        expect(count('app/.dart_tool/web_fonts'), built, reason: f.path);
        // Packaged copies; ci.yml throws its build away.
        expect(
          count('dart tool/web_fonts.dart check "\$dest"') +
              count('dart tool/web_fonts.dart check \$dest'),
          f.path.endsWith('ci.yml') ? 0 : built,
          reason: f.path,
        );
      }
      expect(builds, 5);
    });
  });

  group('the list inside Flutter', () {
    test('is read', () {
      expect(
        fontsWantedBy("NotoFont('Thai', '$thai'),\nNotoFont('E','$emoji')"),
        {thai, emoji},
      );
    });

    test('in another form it is refused, not half read', () {
      expect(() => fontsWantedBy('nothing'), throwsA(isA<WebFontsError>()));
      for (final odd in ['../x/v1/a.woff2', 'https://x/a.woff2', 'a.woff2']) {
        expect(
          () => fontsWantedBy("'$thai', '$odd'"),
          throwsA(isA<WebFontsError>()),
        );
      }
    });

    test('changed by an update: one line says how to renew', () {
      checkSameList({thai}, {thai});
      expect(
        () => checkSameList({thai, 'notosans/v38/a.woff2'}, {thai, emoji}),
        throwsA(
          isA<WebFontsError>()
              .having((e) => e.message, 'counts', contains('1 new, 1 gone'))
              .having(
                (e) => e.message,
                'command',
                contains('dart tool/web_fonts.dart renew'),
              )
              .having((e) => e.message.contains('\n'), 'lines', isFalse),
        ),
      );
    });
  });

  test('a damaged list of sums is refused', () {
    for (final bad in ['abc  $thai', '${'0' * 64}  ../../x.woff2']) {
      expect(() => readSums(bad), throwsA(isA<WebFontsError>()));
    }
  });

  group('a local folder instead of Google', () {
    final sums = {thai: sum(font('thai')), emoji: sum(font('emoji'))};

    Directory source() => Directory('${tmp.path}/fonts')..createSync();

    void put(String path, List<int> bytes) {
      final file = File('${tmp.path}/fonts/$path')
        ..parent.createSync(recursive: true);
      file.writeAsBytesSync(bytes);
    }

    test('takes every font when it matches its checksum', () {
      put(thai, font('thai'));
      put(emoji, font('emoji'));
      final got = localFonts(source(), sums);
      expect(got.keys, unorderedEquals([thai, emoji]));
      expect(got[thai]!.readAsBytesSync(), font('thai'));
      expect(got[emoji]!.readAsBytesSync(), font('emoji'));
    });

    test('a missing font is an error, naming it', () {
      put(thai, font('thai'));
      expect(
        () => localFonts(source(), sums),
        throwsA(
          isA<WebFontsError>()
              .having((e) => e.message, 'says missing', contains('missing'))
              .having((e) => e.message, 'names the font', contains(emoji)),
        ),
      );
      expect(
        () => localFonts(Directory('${tmp.path}/none'), sums),
        throwsA(isA<WebFontsError>()),
      );
    });

    test('a wrong checksum is an error, naming the font', () {
      put(thai, font('thai'));
      put(emoji, font('wrong'));
      expect(
        () => localFonts(source(), sums),
        throwsA(
          isA<WebFontsError>()
              .having((e) => e.message, 'says damaged', contains('damaged'))
              .having((e) => e.message, 'names the font', contains(emoji)),
        ),
      );
    });
  });

  group('fetching', () {
    late HttpServer google;
    late Map<String, List<int>> answers;
    late List<String> asked;
    late int failFirst;
    var open = 0, most = 0;

    setUp(() async {
      answers = {thai: font('thai'), emoji: font('emoji')};
      asked = [];
      failFirst = open = most = 0;
      google = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      google.listen((r) async {
        most = ++open > most ? open : most;
        final path = r.uri.path.substring('/s/'.length);
        asked.add(path);
        await Future<void>.delayed(const Duration(milliseconds: 5));
        final body = answers[path];
        if (failFirst > 0) {
          failFirst--;
          r.response.statusCode = 503;
        } else if (body == null) {
          r.response.statusCode = 302;
          r.response.headers.set('location', '/s/$thai');
        } else {
          r.response.add(body);
        }
        open--;
        await r.response.close();
      });
    });
    tearDown(() => google.close(force: true));

    FontFetcher fetcher({int attempts = 3}) => FontFetcher(
      cache: Directory('${tmp.path}/cache'),
      from: Uri.parse('http://127.0.0.1:${google.port}/s/'),
      attempts: attempts,
      pause: const Duration(milliseconds: 1),
    );
    Map<String, String> sums() =>
        answers.map((path, bytes) => MapEntry(path, sum(bytes)));

    test('tries again, then takes the second time from the cache', () async {
      failFirst = 2;
      final got = await fetcher().fetch(answers.keys, sums());
      expect(got[thai]!.readAsBytesSync(), answers[thai]);
      expect(asked, hasLength(4));
      final again = fetcher();
      await again.fetch(answers.keys, sums());
      expect(asked, hasLength(4));
      expect(again.downloaded, 0);
      // Damaged in the cache: fetched again.
      got[thai]!.writeAsStringSync('x');
      await again.fetch(answers.keys, sums());
      expect(asked, hasLength(5));
      expect(got[thai]!.readAsBytesSync(), answers[thai]);
    });

    test('another file than the known one stops it, at once', () async {
      final known = sums();
      answers[thai] = font('something else');
      await expectLater(
        fetcher().fetch([thai], known),
        throwsA(
          isA<WebFontsError>().having((e) => '$e', 'says', contains(thai)),
        ),
      );
      expect(asked, hasLength(1));
      expect(File('${tmp.path}/cache/$thai').existsSync(), isFalse);
    });

    test('follows no redirect and takes no page for a font', () async {
      answers[emoji] = utf8.encode('<html>${'not a font ' * 9}</html>');
      for (final path in [emoji, 'notosans/v1/gone.woff2']) {
        asked.clear();
        await expectLater(
          fetcher(attempts: 2).fetch([path], const {}),
          throwsA(isA<WebFontsError>()),
        );
        expect(asked, [path, path]);
      }
    });

    test('asks for a few at a time', () async {
      for (var i = 0; i < 40; i++) {
        answers['notosanssc/v37/x.$i.woff2'] = font('$i');
      }
      await fetcher().fetch(answers.keys, sums());
      expect(asked, hasLength(42));
      expect(most, lessThanOrEqualTo(6));
    });
  });

  test('a build is complete only with every font, whole, and the rest', () {
    final web = Directory('${tmp.path}/web')..createSync();
    final cached = File('${tmp.path}/thai')..writeAsBytesSync(font('thai'));
    final sums = {thai: sum(font('thai'))};
    void write(String path, String text) => File('${web.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);

    write(
      'flutter_bootstrap.js',
      "x({fontFallbackBaseUrl: 'fallback-fonts/'})",
    );
    write('fallback-fonts/OFL.txt', 'notosansthai: Copyright 2022 Somebody');
    write('fallback-fonts/$emoji', 'left by an earlier Flutter');
    expect(problemsIn(web, sums), ['missing: fallback-fonts/$thai']);

    placeFonts({thai: cached}, web);
    expect(problemsIn(web, sums), isEmpty);
    expect(File('${web.path}/fallback-fonts/$emoji').existsSync(), isFalse);
    expect(problemsIn(web, const {}), hasLength(1));

    write('fallback-fonts/$thai', '');
    expect(problemsIn(web, sums), ['damaged: fallback-fonts/$thai']);
    placeFonts({thai: cached}, web);

    write('fallback-fonts/OFL.txt', 'other: Copyright 2022 Somebody');
    expect(problemsIn(web, sums).single, contains('notosansthai'));
    write('fallback-fonts/OFL.txt', 'notosansthai: Copyright 2022 Somebody');

    write('flutter_bootstrap.js', '_flutter.loader.load();');
    expect(problemsIn(web, sums).single, contains('flutter_bootstrap.js'));
  });

  test('the licenses of the web version include the fonts', () async {
    Future<List<LicenseEntry>> ofFonts() => LicenseRegistry.licenses
        .where((l) => l.packages.contains('Noto fonts'))
        .toList();
    addTearDown(LicenseRegistry.reset);

    LicenseRegistry.reset();
    final asked = <Uri>[];
    registerWebFontLicenses(
      client: MockClient((r) async {
        asked.add(r.url);
        return http.Response('Copyright 2022 Somebody\n\nThe license', 200);
      }),
    );
    final entry = (await ofFonts()).single;
    expect(entry.paragraphs.map((p) => p.text), [
      'Copyright 2022 Somebody',
      'The license',
    ]);
    expect(File('web/${asked.single}').existsSync(), isTrue);

    // The server gone: the page of licenses still opens.
    for (final broken in [
      MockClient((_) async => http.Response('no', 404)),
      MockClient((_) async => throw http.ClientException('offline')),
    ]) {
      LicenseRegistry.reset();
      registerWebFontLicenses(client: broken);
      expect(await ofFonts(), isEmpty);
    }
  });
}
