/// Reads the text of one file, or the start of it.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:http/http.dart' as http;

import '../state/cloud_placeholder.dart' show isOnlineOnlyPlaceholder;
import '../state/folder_lister.dart';
import '../state/text_decoding.dart';
import 'errors.dart';
import 'gate.dart';
import 'look_actions.dart';
import 'place_path.dart';
import '../state/mime_types.dart';

const kMaxReadBytes = 256 * 1024;

/// What was read from each place in the last hour. Counted in the app, so a
/// program that starts anew gets no more.
class ReadBudget {
  ReadBudget(this._now);
  final DateTime Function() _now;

  static const perHour = 4 * 1024 * 1024;
  final _read = <String, Queue<(DateTime, int)>>{};

  /// Takes [bytes] before they are read, or throws. Two calls at the same time
  /// cannot get the same ones.
  void take(String place, int bytes) {
    final now = _now();
    final all = _read[place] ??= Queue();
    while (all.isNotEmpty &&
        now.difference(all.first.$1).abs() >= const Duration(hours: 1)) {
      all.removeFirst();
    }
    if (all.fold(bytes, (sum, e) => sum + e.$2) > perHour) {
      throw const AssistantError(AssistantCode.readEnough);
    }
    all.add((now, bytes));
  }
}

Future<Answer> readFile(
  AllowedCall call,
  CallStop stop,
  ReadBudget budget,
) async {
  final at = call.target!;
  if (await call.isOwnFile(at)) {
    throw const AssistantError(AssistantCode.notFound);
  }
  if (at.path.isEmpty) throw const AssistantError(AssistantCode.notText);
  // Not asked by its name: that shows a pipe or a device as an empty file, and
  // reading one never ends. A listing leaves them out.
  final slash = at.path.lastIndexOf('/');
  final beside = await listNames(
    call.client,
    at.fs,
    slash < 0 ? '' : at.path.substring(0, slash),
  );
  final name = at.path.substring(slash + 1);
  final listed = beside.where((f) => f.name == name).firstOrNull;
  if (listed == null) throw const AssistantError(AssistantCode.notFound);
  if (listed.isDir) throw const AssistantError(AssistantCode.notText);
  final disk = at.onDisk;
  if (disk != null && isOnlineOnlyPlaceholder(disk)) {
    throw const AssistantError(AssistantCode.onlineOnly);
  }
  final file = await RcApi(call.client).operations.stat(at.fs, at.path);
  if (file == null) throw const AssistantError(AssistantCode.notFound);

  final asked = call.args['maxBytes'] as int?;
  final most = asked ?? (call.caller.cli ? kMaxReadBytes : kMaxAnswerChars);
  // No more than it had when it was looked at, however fast it grows.
  final limit = file.size < 0 || file.size > most ? most : file.size;
  budget.take(at.place.id, limit);
  final (:bytes, :cut) = limit == 0
      ? (bytes: Uint8List(0), cut: false)
      : await _start(_refOf(call.client, at), limit, stop);

  var text = _whole(decodeText(_wholeLetters(bytes, cut), cut: cut), cut);
  if (!_isText(text.codeUnits)) {
    throw const AssistantError(AssistantCode.notText);
  }
  var truncated = cut;
  if (!call.caller.cli) {
    final fits = _fitting(text, kMaxAnswerChars - 500 - at.rel.length * 6);
    truncated = truncated || fits.length < text.length;
    text = fits;
  }
  return Answer(
    {
      'place': at.place.id,
      'path': at.rel,
      'bytes': bytes.length,
      'mime': mimeTypeOf(file),
      'text': text,
    },
    truncated: truncated,
    note: '${bytes.length} bytes',
  );
}

/// Where the engine gives the file out. Its address is `[fs]/path`, and it ends
/// the `fs` at the first `]`, which a folder of this computer can have in its
/// name. From the top of the disk there is none.
ObjectRef _refOf(RcloneClient client, ResolvedPath at) {
  final remote = at.place.remote;
  final disk = at.onDisk;
  if (remote.isLocal && disk != null) {
    final top = disk.indexOf('/') + 1;
    return client.objectRef(disk.substring(0, top), disk.substring(top));
  }
  if (remote.fs.contains(']')) throw const AssistantError(AssistantCode.engine);
  return client.objectRef(remote.fs, at.path);
}

/// The first [limit] bytes. Ends as soon as something is in them that no text
/// has, or when [stop] does.
Future<({Uint8List bytes, bool cut})> _start(
  ObjectRef from,
  int limit,
  CallStop stop,
) async {
  final client = http.Client();
  final enough = Completer<void>();
  try {
    final answer = await client.send(
      http.AbortableRequest(
        'GET',
        Uri.parse(from.url),
        abortTrigger: Future.any([stop.whenStopped, enough.future]),
      )..headers.addAll(from.headers),
    );
    if (answer.statusCode == 404) {
      throw const AssistantError(AssistantCode.notFound);
    }
    if (answer.statusCode != 200) {
      throw const AssistantError(AssistantCode.engine);
    }
    final all = BytesBuilder(copy: false);
    int? first;
    await for (final part in answer.stream) {
      first ??= part.firstOrNull;
      // UTF-16 has zeros. It begins with one of these, and is looked at later.
      if (first != 0xFF && first != 0xFE && !_isText(part)) {
        throw const AssistantError(AssistantCode.notText);
      }
      all.add(part);
      if (all.length > limit) break;
    }
    final bytes = all.takeBytes();
    return bytes.length > limit
        ? (bytes: Uint8List.sublistView(bytes, 0, limit), cut: true)
        : (bytes: bytes, cut: false);
  } on http.ClientException {
    // It names the address.
    throw AssistantError(stop.why ?? AssistantCode.engine);
  } finally {
    enough.complete();
    client.close();
  }
}

/// Whether there is no sign in it that only other files have. A terminal's
/// colours begin with 0x1B.
bool _isText(List<int> units) => units.every(
  (u) => u >= 0x20 ? u != 0x7F : const {8, 9, 10, 12, 13, 0x1B}.contains(u),
);

/// Without the first part of a letter that was [cut] in the middle.
List<int> _wholeLetters(Uint8List bytes, bool cut) {
  if (!cut) return bytes;
  for (var i = bytes.length - 1; i >= 0 && i >= bytes.length - 3; i--) {
    final b = bytes[i];
    if (b & 0xC0 == 0x80) continue; // Goes on with one from before.
    final long = b >= 0xF0
        ? 4
        : b >= 0xE0
        ? 3
        : b >= 0xC0
        ? 2
        : 1;
    return i + long > bytes.length ? Uint8List.sublistView(bytes, 0, i) : bytes;
  }
  return bytes;
}

/// The same for a sign that takes two units.
String _whole(String text, bool cut) =>
    cut && text.isNotEmpty && text.codeUnits.last & 0xFC00 == 0xD800
    ? text.substring(0, text.length - 1)
    : text;

/// As much of [text] as takes [most] characters in JSON.
String _fitting(String text, int most) {
  if (text.length * 6 <= most) return text;
  var (left, end) = (most, 0);
  for (final rune in text.runes) {
    final sign = String.fromCharCode(rune);
    left -= jsonEncode(sign).length - 2;
    if (left < 0) break;
    end += sign.length;
  }
  return text.substring(0, end);
}
