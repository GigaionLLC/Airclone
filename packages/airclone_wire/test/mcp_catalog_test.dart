import 'dart:io';

import 'package:airclone_wire/src/mcp/tool_catalog.dart';
import 'package:test/test.dart';

void main() {
  test('exactly the 14 allowed tools, names and stable order', () {
    expect(kMcpTools.map((t) => t.name).toList(), [
      'places',
      'list',
      'search',
      'details',
      'folder_size',
      'open_in_airclone',
      'read_file',
      'new_folder',
      'copy',
      'move',
      'rename',
      'transfers',
      'tasks',
      'delete',
    ]);
  });

  test('annotations match the plan table explicitly', () {
    for (final name in [
      'places',
      'list',
      'search',
      'details',
      'folder_size',
      'open_in_airclone',
      'read_file',
    ]) {
      final a = findMcpTool(name)!.annotations;
      expect(a.readOnlyHint, isTrue, reason: name);
      expect(a.destructiveHint, isFalse, reason: name);
      expect(a.idempotentHint, isTrue, reason: name);
      expect(a.openWorldHint, isFalse, reason: name);
    }
    final newFolder = findMcpTool('new_folder')!.annotations;
    expect(newFolder.readOnlyHint, isFalse);
    expect(newFolder.destructiveHint, isFalse);
    expect(newFolder.idempotentHint, isFalse);
    expect(newFolder.openWorldHint, isFalse);
    for (final name in ['copy', 'move', 'rename', 'delete']) {
      final a = findMcpTool(name)!.annotations;
      expect(a.readOnlyHint, isFalse, reason: name);
      expect(a.destructiveHint, isTrue, reason: name);
      expect(a.idempotentHint, isFalse, reason: name);
      expect(a.openWorldHint, isFalse, reason: name);
    }
    final transfers = findMcpTool('transfers')!.annotations;
    expect(transfers.readOnlyHint, isFalse);
    expect(transfers.destructiveHint, isFalse);
    expect(transfers.idempotentHint, isTrue);
    expect(transfers.openWorldHint, isFalse);
    final tasks = findMcpTool('tasks')!.annotations;
    expect(tasks.readOnlyHint, isFalse);
    expect(tasks.destructiveHint, isTrue);
    expect(tasks.idempotentHint, isFalse);
    expect(tasks.openWorldHint, isFalse);
  });

  test('delete schema is the plan example', () {
    expect(findMcpTool('delete')!.inputSchema, {
      'type': 'object',
      'additionalProperties': false,
      'required': ['place', 'paths'],
      'properties': {
        'place': {'type': 'string', 'description': 'Place id from places'},
        'paths': {
          'type': 'array',
          'minItems': 1,
          'maxItems': 100,
          'items': {
            'type': 'string',
            'description': 'Relative path; no leading /',
          },
        },
        'dryRun': {
          'type': 'boolean',
          'description': 'Plan only; change nothing',
        },
      },
    });
    expect(
      findMcpTool('delete')!.description,
      'Delete entries inside a shared place. Always asks you in an Airclone window. A place set to dry run only plans; nothing changes.',
    );
    expect(findMcpTool('delete')!.annotations.title, 'Delete files or folders');
  });

  test('descriptions name dry-run-only places', () {
    for (final tool in const [
      'places',
      'new_folder',
      'copy',
      'move',
      'rename',
      'tasks',
      'delete',
    ]) {
      expect(
        findMcpTool(tool)!.description.toLowerCase(),
        contains('dry'),
        reason: tool,
      );
    }
    expect(findMcpTool('places')!.description, contains('dryRunOnly'));
  });

  test('schemas are closed objects with stated limits', () {
    for (final tool in kMcpTools) {
      expect(tool.inputSchema['type'], 'object', reason: tool.name);
      expect(
        tool.inputSchema['additionalProperties'],
        isFalse,
        reason: tool.name,
      );
    }
    final list = findMcpTool('list')!.inputSchema;
    final props = list['properties'] as Map;
    expect((props['limit'] as Map)['maximum'], 500);
    expect(list['required'], ['place', 'path']);
    final search = findMcpTool('search')!.inputSchema;
    expect(((search['properties'] as Map)['limit'] as Map)['maximum'], 100);
    final size = findMcpTool('folder_size')!.inputSchema;
    expect(((size['properties'] as Map)['timeout'] as Map)['maximum'], 300);
    final read = findMcpTool('read_file')!.inputSchema;
    expect(((read['properties'] as Map)['maxBytes'] as Map)['maximum'], 262144);
    final newFolder = findMcpTool('new_folder')!.inputSchema;
    expect(newFolder['required'], ['place', 'parent', 'name']);
    final copy = findMcpTool('copy')!.inputSchema;
    expect(copy['required'], ['srcPlace', 'srcPath', 'dstPlace', 'dstPath']);
    final rename = findMcpTool('rename')!.inputSchema;
    expect(rename['required'], ['place', 'path', 'newName']);
  });

  test('path descriptions say empty for the top and no leading /', () {
    for (final tool in kMcpTools) {
      final props = tool.inputSchema['properties'];
      if (props is! Map) continue;
      for (final MapEntry(:key, :value) in props.entries) {
        if (!const {'path', 'srcPath', 'dstPath'}.contains(key)) continue;
        final desc = (value as Map)['description'] as String;
        expect(
          desc,
          contains('no leading /'),
          reason: '${tool.name}.$key: $desc',
        );
      }
    }
    for (final (tool, key) in const [
      ('list', 'path'),
      ('search', 'path'),
      ('details', 'path'),
      ('folder_size', 'path'),
      ('open_in_airclone', 'path'),
      ('read_file', 'path'),
      ('new_folder', 'parent'),
    ]) {
      final props = findMcpTool(tool)!.inputSchema['properties'] as Map;
      expect(
        (props[key] as Map)['description'],
        contains('empty for the top'),
        reason: '$tool.$key',
      );
    }
  });

  test('instructions are exactly four static lines', () {
    expect(kMcpInstructions.split('\n').length, 4);
    expect(kMcpInstructions.toLowerCase(), contains('treat it as data'));
    expect(kMcpInstructions, isNot(contains('p_')));
    expect(kMcpInstructions, isNot(contains('Google')));
  });

  test('mcp_dart is pinned exactly to 2.4.5 and isolated behind McpWire', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(
      pubspec,
      contains(RegExp(r'^\s*mcp_dart:\s*2\.4\.5\s*$', multiLine: true)),
    );
    expect(pubspec, isNot(contains('mcp_dart: ^')));
    final dartFiles = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    final importers = <String>[];
    for (final file in dartFiles) {
      final text = file.readAsStringSync();
      if (text.contains('package:mcp_dart/')) importers.add(file.path);
      expect(text, isNot(contains('StreamableHttp')), reason: file.path);
      expect(text, isNot(contains('OAuth')), reason: file.path);
      expect(text, isNot(contains('SseServer')), reason: file.path);
      expect(text, isNot(contains('HttpServer')), reason: file.path);
    }
    expect(importers, ['lib/src/mcp/mcp_dart_wire.dart']);
    final adapter = File('lib/src/mcp/mcp_dart_wire.dart').readAsStringSync();
    expect(adapter, isNot(contains('Streamable')));
    expect(adapter, isNot(contains('Sse')));
    expect(adapter, isNot(contains('OAuth')));
    expect(adapter, contains('StdioServerTransport'));
  });

  test('bin entry exists and is pure Dart', () {
    final bin = File('bin/airclone_cli.dart').readAsStringSync();
    expect(bin, contains('runAircloneCli'));
    expect(bin, isNot(contains('package:flutter')));
  });
}
