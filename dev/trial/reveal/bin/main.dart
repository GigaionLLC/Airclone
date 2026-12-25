import 'dart:io';
import 'show_in_explorer_io.dart';

String ps(String c) => (Process.runSync('powershell', ['-NoProfile', '-Command', c]).stdout as String).trim();
const list = r"(New-Object -ComObject Shell.Application).Windows() | % { $_.Document.Folder.Self.Path + ' | ' + (($_.Document.SelectedItems() | % Path) -join ';') }";
const quit = r"(New-Object -ComObject Shell.Application).Windows() | % { $_.Quit() }";

Future<void> main() async {
  if (Platform.environment['GITHUB_ACTIONS'] != 'true') exit(1);
  var bad = 0;
  Future<void> one(String title, String path, bool want) async {
    final ok = await showInExplorer(path);
    final cut = path.lastIndexOf(r'\');
    final watch = Stopwatch()..start();
    var got = '';
    do {
      await Future<void>.delayed(const Duration(seconds: 2));
      got = ps(list);
    } while (want && !got.endsWith(' | $path') && watch.elapsed.inSeconds < 15);
    title = '$title after ${watch.elapsed.inSeconds}s';
    final right = ok == want && (want ? got == '${path.substring(0, cut)} | $path' : got.isEmpty);
    if (!right) bad++;
    print('${right ? 'PASS' : 'FAIL'} $title | $path | returned $ok | windows: [$got]');
  }

  final paths = [r'C:\Work\Doe, Jane\plain.txt', r'C:\Work\a,b.txt', r'C:\Work\c=d.txt', r'C:\Work\e, f=g h.txt', r'C:\Work\normal name.txt'];
  for (final p in paths) {
    File(p)..createSync(recursive: true)..writeAsStringSync('x');
  }
  for (final p in [...paths.reversed, ...paths, ...paths.reversed]) {
    await one('new window', p, true);
    ps(quit);
    await Future<void>.delayed(const Duration(seconds: 2));
  }
  await one('missing', r'C:\Work\not there.txt', false);
  ps(quit);
  Process.runSync('explorer.exe', [r'C:\Work']);
  await Future<void>.delayed(const Duration(seconds: 5));
  print('open before: [${ps(list)}]');
  for (final p in paths.skip(1)) {
    await one('folder already open', p, true);
  }
  exit(bad == 0 ? 0 : 1);
}
