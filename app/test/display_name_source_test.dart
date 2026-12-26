/// Finds places in the views that put a file, folder or remote name on screen
/// without [displayName], by reading their source.
///
/// It looks at what is handed straight to something that shows text. A sentence
/// put together somewhere else is shown through `displayText` where it is
/// rendered, which this cannot see.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What shows its argument to a person, or reads it aloud.
final _sink = RegExp(
  r'(?:\b(?:Text|SelectableText|MacFactText)\(|'
  r'\b(?:tooltip|message|semanticsLabel|label|title|text):)\s*',
);

/// An expression that holds a name: `name`, `file.name`, `widget.path`.
final _isName = RegExp(r'(?:^|\.)(?:\w*Name|name|path|\w+Path)[!]?$');
final _interpolation = RegExp(r'(?<!\\)\$(?:\{([^{}]*)\}|(\w+))');

/// Names that are ours and never a person's: the app, a style, a choice.
final _ours = RegExp(
  r'(?:binName|favoritesName|sidebarName|storeName|primaryName|fullName|'
  r'kWebUiEnvFileName|kEncryptedBackupName|kPlaintextBackupName|'
  r'explorerPlacesName|style\.name|mode\.name|k\.name|form\.name)',
);

/// Looked at one by one. A field being edited holds the real name, and the
/// others are our own command names or a colour.
const _allowed = <String>{
  'config_import_dialog.dart: text: d.renamedTo ?? \'\${d.name}-imported\'',
  'scan_from_desktop_sheet.dart: text: d.renamedTo ?? \'\${d.name}-imported\'',
  'shell/remote_actions.dart: text: \'\${source.name}-copy\'',
  'linux/linux_rename_bubble.dart: text: file.name',
  'layout_kit/rename_field.dart: text: name',
  // KitPlace keeps the real name and marks it in its label.
  'layout_kit/places.dart: label: name',
  'layout_kit/places.dart: label: l.remote.name',
  'layout_kit/places.dart: label: r.name',
};

/// Files where `name` is a command's own name and `s.name` a colour.
const _ourNames = <String>{
  'commands/app_commands.dart',
  'explorer/explorer_command_bar_button.dart',
  'explorer/explorer_compact_bars.dart',
  'explorer/explorer_compact_commands.dart',
  'linux/linux_button.dart',
  'linux/linux_header.dart',
  'linux/linux_view_button.dart',
  'mac/mac_button.dart',
  'mac/mac_file_area_changes.dart',
  'mac/mac_menu.dart',
  'mac/mac_tv.dart',
  'settings_screen.dart',
};
final _ourName = RegExp(
  r'(?:: label: name|title: name|text: s\.name|label: widget\.name|infoName'
  r'|keys == null \? name|final name = |_picking\()',
);

/// The argument that starts at [from]: up to the `,` or `)` that ends it.
String _argument(String source, int from) {
  var depth = 0;
  String? quote;
  for (var i = from; i < source.length; i++) {
    final c = source[i];
    if (quote != null) {
      if (c == r'\') {
        i++;
      } else if (c == quote) {
        quote = null;
      }
    } else if (c == "'" || c == '"') {
      quote = c;
    } else if ('([{'.contains(c)) {
      depth++;
    } else if (')]}'.contains(c)) {
      if (depth == 0) return source.substring(from, i);
      depth--;
    } else if (depth == 0 && (c == ',' || c == ';')) {
      return source.substring(from, i);
    }
  }
  return source.substring(from);
}

bool _showsRawName(String argument) {
  final text = argument.trim();
  bool raw(String e) => _isName.hasMatch(e) && !_ours.hasMatch(e);
  if (raw(text)) return true;
  return _interpolation
      .allMatches(text)
      .any((m) => raw((m[1] ?? m[2]!).trim()));
}

List<String> rawNames(String source) => [
  for (final m in _sink.allMatches(source))
    if (_showsRawName(_argument(source, m.end)))
      '${source.substring(m.start, m.end).trim()} '
          '${_argument(source, m.end).trim()}',
];

void main() {
  test('the search sees a raw name and lets a marked one pass', () {
    expect(rawNames(r"Text(file.name)"), hasLength(1));
    expect(rawNames(r"tooltip: 'Retry $name',"), hasLength(1));
    expect(rawNames(r"title: Text('Delete ${widget.path}?'),"), isNotEmpty);
    expect(rawNames(r"Text(displayName(file.name))"), isEmpty);
    expect(rawNames(r"tooltip: 'Retry ${displayName(name)}',"), isEmpty);
    expect(rawNames(r"Text('Open ${source.storeName}')"), isEmpty);
  });

  test('no view shows a name without marking its hidden signs', () {
    final found = <String>[];
    for (final file
        in Directory('lib/src/ui')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))) {
      final path = file.path
          .replaceAll(r'\', '/')
          .substring('lib/src/ui/'.length);
      for (final hit in rawNames(file.readAsStringSync())) {
        final line = '$path: ${hit.replaceAll(RegExp(r'\s+'), ' ')}';
        if (_allowed.contains(line)) continue;
        if (_ourNames.contains(path) && _ourName.hasMatch(line)) continue;
        found.add(line);
      }
    }
    expect(
      found,
      isEmpty,
      reason:
          'Show names through displayName (lib/src/state/display_name.dart). '
          'Keep the real name for the engine, editing and copying.',
    );
  });
}
