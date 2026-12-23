/// The browser's side of the bin: it asks the computer that runs Airclone. The
/// other side is `webui_bin.dart`.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../state/recycle_bin.dart';
import 'webui_protocol.dart';

class WebBin implements RecycleBin {
  WebBin({http.Client? client, Uri? base})
    : _http = client ?? http.Client(),
      _base = base ?? Uri.base;

  final http.Client _http;
  final Uri _base;

  static const _unreachable = 'Airclone could not be reached.';

  Future<Map<String, Object?>> _ask(Map<String, Object?> what) async {
    final http.Response answer;
    try {
      answer = await _http.post(
        _base.resolve(kBinPath),
        headers: const {
          'Content-Type': 'application/json',
          kWebUiCsrfHeader: '1',
        },
        body: jsonEncode(what),
      );
    } on http.ClientException {
      throw const BinFailed(_unreachable);
    }
    try {
      final map = (jsonDecode(answer.body) as Map).cast<String, Object?>();
      if (answer.statusCode == 200) return map;
      throw BinFailed(map['error'] as String? ?? _unreachable);
    } on FormatException {
      throw const BinFailed(_unreachable);
    } on TypeError {
      throw const BinFailed(_unreachable);
    }
  }

  @override
  Future<String?> nameFor(String fs, String folder) async =>
      (await _ask({'do': 'name', 'fs': fs, 'folder': folder}))['name']
          as String?;

  @override
  Future<List<BinCheck>> check(String fs, List<BinEntry> entries) async {
    final out = <BinCheck>[];
    // In parts, for the limit on the size of one question.
    for (var i = 0; i < entries.length; i += kMaxBinEntries) {
      final part = entries.skip(i).take(kMaxBinEntries).toList();
      final answer = await _ask({
        'do': 'check',
        'fs': fs,
        'entries': [
          for (final e in part) {'path': e.path, 'isDir': e.isDir},
        ],
      });
      final checks = answer['checks'];
      out.addAll([
        for (var at = 0; at < part.length; at++)
          BinCheck.fromJson(
            checks is List && at < checks.length ? checks[at] : null,
          ),
      ]);
    }
    return out;
  }

  @override
  Future<void> put(String fs, BinEntry entry) async {
    final answer = await _ask({
      'do': 'put',
      'fs': fs,
      'path': entry.path,
      'isDir': entry.isDir,
    });
    final why = answer['why'] as String? ?? 'The bin did not take it.';
    switch (answer['result']) {
      case 'done':
        return;
      case 'refused':
        throw BinRefused(why);
      default:
        throw BinFailed(why);
    }
  }
}
