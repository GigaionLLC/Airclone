import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Adds the fonts of the web version to the app's licenses. Only that version
/// has them (tool/web_fonts.dart), with this text beside them, so it is read
/// from there and the other builds do not carry it.
void registerWebFontLicenses({http.Client? client}) {
  LicenseRegistry.addLicense(() async* {
    final http.Response response;
    try {
      // Relative to the page, like the fonts themselves.
      final file = Uri.parse('fallback-fonts/OFL.txt');
      response = await (client?.get(file) ?? http.get(file));
    } on http.ClientException {
      return; // offline: the other licenses still show
    }
    if (response.statusCode != 200) return;
    yield LicenseEntryWithLineBreaks(const ['Noto fonts'], response.body);
  });
}
