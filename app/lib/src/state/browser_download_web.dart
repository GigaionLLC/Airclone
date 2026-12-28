import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// How long the link to a download stays alive. The click only asks for the
/// download: the browser reads the link afterwards, and Safari may first ask the
/// person. Nothing says when it has, so the link is given this long and no more.
const _linkLife = Duration(seconds: 40);

/// Saves [bytes] as a download named [name].
///
/// A `blob:` link keeps its bytes readable until it is revoked or the tab
/// closes, and these can be a whole config with its passwords. So the link is
/// made here, where it can be revoked: `XFile.saveTo` never revokes its own.
Future<void> browserDownload(Uint8List bytes, String name, String mime) async {
  final url = web.URL.createObjectURL(
    web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime)),
  );
  final link = web.HTMLAnchorElement()
    ..href = url
    ..download = name;
  var asked = false;
  try {
    web.document.body!.append(link);
    link.click();
    asked = true;
  } finally {
    link.remove();
    if (asked) {
      Timer(_linkLife, () => web.URL.revokeObjectURL(url));
    } else {
      web.URL.revokeObjectURL(url);
    }
  }
}
