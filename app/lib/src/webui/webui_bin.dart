/// The bin of this computer, for the browsers signed in to it. The other side is
/// `webui_bin_client.dart`.
///
/// It lets a browser do nothing it could not do before. A session may already
/// delete any file here for good, with `operations/deletefile` and
/// `operations/purge` on a path of the disk; this takes the same path, one entry
/// at a time, and only moves it to where it can be brought back. It takes no
/// pattern, no option and no destination, cannot empty the bin or list it, and
/// refuses the folders that the desktop app refuses too.
library;

import '../state/recycle_bin.dart';
import 'webui_param_guards.dart';
import 'webui_protocol.dart';

/// Why a request to the bin must be refused, or null when it may proceed.
String? binViolation(Map<String, Object?> body) {
  final fs = body['fs'];
  final problem = fsValueViolation(fs);
  if (problem != null) return problem;
  // A disk of this computer: `/`, `/home/me` or `C:/`. Never a remote.
  if (fs is! String || !RegExp(r'^(/|[A-Za-z]:[/\\])').hasMatch(fs)) {
    return 'Only files on a disk of this computer go to its bin.';
  }
  bool bad(Object? path, {bool empty = false}) =>
      path is! String ||
      path.contains('\x00') ||
      !(empty && path.isEmpty) &&
          path.split('/').any(const {'', '.', '..'}.contains);
  final entries = body['entries'];
  final wrong = switch (body['do']) {
    'name' => bad(body['folder'], empty: true),
    'put' => bad(body['path']) || body['isDir'] is! bool,
    'check' =>
      entries is! List ||
          entries.length > kMaxBinEntries ||
          entries.any(
            (e) => e is! Map || bad(e['path']) || e['isDir'] is! bool,
          ),
    _ => true,
  };
  return wrong ? 'That is not something the bin can do.' : null;
}

/// Answers [body], which [binViolation] had nothing against. Without a [bin],
/// as on a server, everything is deleted for good, and the question says that.
Future<Map<String, Object?>> answerBin(
  RecycleBin? bin,
  Map<String, Object?> body,
) async {
  const none = 'Airclone runs on that computer as a server, without its bin.';
  final fs = body['fs']! as String;
  switch (body['do']) {
    case 'name':
      return {'name': await bin?.nameFor(fs, body['folder']! as String)};
    case 'check':
      final entries = [
        for (final e in (body['entries']! as List).cast<Map>())
          (path: e['path'] as String, isDir: e['isDir'] as bool),
      ];
      final checks =
          await bin?.check(fs, entries) ??
          [for (final _ in entries) const BinCheck.no(none)];
      return {
        'checks': [for (final c in checks) c.toJson()],
      };
    default:
      if (bin == null) return {'result': 'refused', 'why': none};
      try {
        await bin.put(fs, (
          path: body['path']! as String,
          isDir: body['isDir']! as bool,
        ));
        return {'result': 'done'};
      } on BinRefused catch (e) {
        return {'result': 'refused', 'why': e.why};
      } on BinFailed catch (e) {
        return {'result': 'failed', 'why': e.why};
      }
  }
}
