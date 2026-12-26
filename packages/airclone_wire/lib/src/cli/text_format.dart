import '../bridge/bridge_client.dart';
import '../format.dart';
import '../json_safe.dart';
import 'parse.dart';

Map<String, Object?> normalizedCallData(
  CallAction action,
  BridgeCallResult result,
) {
  final data = Map<String, Object?>.from(result.data);
  final kind = action.renderKind;
  if (kind == 'ls' || kind == 'find') {
    final existing = data['truncated'];
    data['truncated'] = existing == true || result.truncated;
  } else if (result.truncated) {
    data['truncated'] = true;
  }
  if (kind == 'places' && data['places'] is List) {
    data['places'] = [
      for (final raw in data['places'] as List)
        if (raw is Map)
          (Map<String, Object?>.from(raw.cast<String, Object?>())
            ..remove('permissions'))
        else
          raw,
    ];
  }
  // The app's answer is shown as it came: dry runs carry `planned`
  // (delete also carries its dry-run `report`), never a made-up `dryRun`.
  return data;
}

int exitCodeForCallData(CallAction action, Map<String, Object?> data) {
  if (action.options.dryRun) return 0;
  switch (action.renderKind) {
    case 'delete':
      final report = data['report'];
      if (report is Map) {
        final failed = report['failed'];
        final stopped = report['stopped'] == true;
        final refused = report['refused'];
        if (failed is num && failed > 0) return 1;
        if (refused is num && refused > 0) return 1;
        if (stopped) return 1;
      }
      // Partly done: what is left, or a folder that may be only in part gone.
      final left = data['left'];
      if (left is List && left.isNotEmpty) return 1;
      if (data['maybeInPart'] == true || data['partly'] == true) return 1;
      return 0;
    case 'copy':
    case 'move':
      final status = data['status'];
      if (status is String &&
          (status == 'failed' ||
              status == 'partial' ||
              status == 'stopped' ||
              status == 'cancelled' ||
              status == 'canceled' ||
              status == 'timeout')) {
        return 1;
      }
      return 0;
    case 'rename':
      if (data['ok'] == false) return 1;
      return 0;
    case 'size':
      if (data['complete'] == false) return 1;
      return 0;
    case 'taskRun':
      final status = data['status'];
      if (status is String &&
          (status == 'failed' ||
              status == 'partial' ||
              status == 'cancelled' ||
              status == 'canceled' ||
              status == 'timeout' ||
              status == 'stopped')) {
        return 1;
      }
      if (data['ok'] == false) return 1;
      return 0;
    case 'stop':
      if (data['stopped'] == false) return 1;
      return 0;
    default:
      return 0;
  }
}

String renderCallText(CallAction action, Map<String, Object?> data) {
  switch (action.renderKind) {
    case 'places':
      return _renderPlaces(data);
    case 'ls':
      return _renderList(data);
    case 'find':
      return _renderFind(data);
    case 'stat':
      return _renderStat(data);
    case 'size':
      return _renderSize(data);
    case 'cat':
      return data['text'] is String ? data['text'] as String : '';
    case 'mkdir':
      return _renderMkdir(action, data);
    case 'copy':
      return _renderCopyMove(action, data, move: false);
    case 'move':
      return _renderCopyMove(action, data, move: true);
    case 'rename':
      return _renderRename(action, data);
    case 'delete':
      return _renderDelete(data);
    case 'taskList':
      return _renderTaskList(data);
    case 'taskRun':
      return _renderTaskRun(action, data);
    case 'transfers':
      return _renderTransfers(data);
    case 'stop':
      return _renderStop(action, data);
    default:
      return '';
  }
}

String _placeKindText(String kind, String type) {
  if (kind == 'cloud') {
    return type.isEmpty ? 'cloud' : 'cloud $type';
  }
  if (kind == 'localFolder' || kind == 'local' || kind == 'folder') {
    return 'folder';
  }
  if (kind == 'disk' || kind == 'drive') {
    return 'drive';
  }
  return type.isEmpty ? kind : '$kind $type';
}

String _renderPlaces(Map<String, Object?> data) {
  final places = data['places'];
  if (places is! List) return '';
  final lines = <String>[];
  for (final raw in places) {
    if (raw is! Map) continue;
    final p = raw.cast<String, Object?>();
    final name = p['name'] is String ? p['name'] as String : '';
    final display = displayName(name, shown: p['shown']);
    final kind = p['kind'] is String ? p['kind'] as String : '';
    final type = p['type'] is String ? p['type'] as String : '';
    final label = _placeKindText(kind, type);
    final id = p['id'] is String ? p['id'] as String : '';
    lines.add(label.isEmpty ? '$display  $id' : '$display  $label  $id');
  }
  return lines.join('\n');
}

String _renderList(Map<String, Object?> data) {
  final entries = data['entries'];
  if (entries is! List) return '';
  final lines = <String>[];
  for (final raw in entries) {
    if (raw is! Map) continue;
    final e = raw.cast<String, Object?>();
    final isDir = e['isDir'] == true;
    final name = e['name'] is String ? e['name'] as String : '';
    var display = displayName(name, shown: e['shown']);
    if (isDir && !display.endsWith('/')) display = '$display/';
    final date = displayName(formatDate(e['modTime']));
    final size = e['size'];
    final sizeText = size is num ? '${size.round()}' : '-';
    final flag = isDir ? 'd' : '-';
    lines.add('$flag  $date  $sizeText  $display');
  }
  return lines.join('\n');
}

String _renderFind(Map<String, Object?> data) {
  final hits = data['hits'];
  if (hits is! List) return '';
  final lines = <String>[];
  for (final raw in hits) {
    if (raw is! Map) continue;
    final h = raw.cast<String, Object?>();
    final path = h['path'] is String
        ? h['path'] as String
        : (h['name'] is String ? h['name'] as String : '');
    lines.add(displayName(path, shown: h['shown']));
  }
  return lines.join('\n');
}

String _renderStat(Map<String, Object?> data) {
  final isDir = data['isDir'] == true;
  final name = data['name'] is String ? data['name'] as String : '';
  final display = displayName(name, shown: data['shown']);
  final parts = <String>[
    isDir ? 'folder' : 'file',
    display,
    isDir && (data['size'] == null || data['size'] == 0)
        ? '-'
        : humanBytes(data['size'] is num ? data['size'] as num : null),
    displayName(formatDate(data['modTime'])),
  ];
  final mime = data['mime'];
  if (mime is String && mime.isNotEmpty) parts.add(displayName(mime));
  return parts.join('  ');
}

String _renderSize(Map<String, Object?> data) {
  final files = data['files'];
  final bytes = data['bytes'];
  final sizeless = data['sizeless'];
  final complete = data['complete'];
  final buffer = StringBuffer();
  buffer.write('${files is num ? files : 0} files, ');
  buffer.write(humanBytes(bytes is num ? bytes : null));
  if (sizeless is num && sizeless > 0) {
    buffer.write(' ($sizeless unknown)');
  }
  if (complete == false) {
    buffer.write(' (incomplete)');
  }
  return buffer.toString();
}

String _renderMkdir(CallAction action, Map<String, Object?> data) {
  final rawPath = data['path'] is String
      ? data['path'] as String
      : (action.context.pathArg ?? '');
  final path = displayName(rawPath, shown: data['shown']);
  if (data['created'] == false) return 'Nothing to do: $path';
  return 'Created $path';
}

String _renderCopyMove(
  CallAction action,
  Map<String, Object?> data, {
  required bool move,
}) {
  final src = displayName(action.context.srcLabel ?? '');
  final dst = displayName(action.context.dstLabel ?? '');
  final arrow = '$src → $dst';
  final planned = data['planned'];
  if (planned is Map) {
    return _renderPlannedChange(
      planned.cast<String, Object?>(),
      move ? 'move' : 'copy',
      fallback: arrow,
    );
  }
  final status = data['status'];
  final jobId = data['jobId'];
  if (status is String &&
      (status == 'failed' ||
          status == 'partial' ||
          status == 'stopped' ||
          status == 'cancelled' ||
          status == 'canceled' ||
          status == 'timeout')) {
    final cancelled = status == 'cancelled' || status == 'canceled';
    final verb = move ? 'Move' : 'Copy';
    final job = jobId == null ? '' : ' (job $jobId)';
    final state = jobId == null ? '' : ': ${displayName(status)}';
    final error = data['error'];
    final why = error is String && error.isNotEmpty
        ? ': ${displayName(error)}'
        : '';
    return '$verb ${cancelled ? 'cancelled' : 'failed'}: $arrow$job$state$why';
  }
  final done = status == 'done' || status == 'success';
  if (!done && ((status is String && status.isNotEmpty) || jobId != null)) {
    final job = jobId == null ? '' : ' (job $jobId)';
    final state = status is String && status.isNotEmpty
        ? ': ${displayName(status)}'
        : '';
    return 'Started ${move ? 'move' : 'copy'} $arrow$job$state';
  }
  final files = data['files'];
  final bytes = data['bytes'];
  final details = <String>[
    if (jobId != null) 'job $jobId',
    if (files is num) plural(files.toInt(), 'file'),
    if (!move && bytes is num) humanBytes(bytes),
  ];
  final suffix = details.isEmpty ? '' : ' (${details.join(', ')})';
  final outcome = status is String && status.isNotEmpty && status != 'done'
      ? ': ${displayName(status)}'
      : '';
  return (move
      ? 'Moved $arrow$suffix$outcome'
      : 'Copied $arrow$suffix$outcome');
}

/// What a dry run (`planned`) of copy, move, rename or delete says, in words.
/// Every field the app returned is named: path(s), kind and bytes, whether it
/// replaces, and whether it asks in a window.
String _renderPlannedChange(
  Map<String, Object?> planned,
  String verb, {
  String? fallback,
}) {
  final path = planned['path'];
  final newPath = planned['newPath'];
  final from = path is String ? displayName(path) : (fallback ?? '');
  final to = newPath is String ? displayName(newPath) : null;
  final shown = to == null ? from : '$from → $to';
  final details = <String>[];
  final isDir = planned['isDir'];
  if (isDir == true) {
    details.add('folder');
  } else if (isDir == false) {
    final bytes = planned['bytes'];
    details.add(bytes is num ? 'file, ${humanBytes(bytes)}' : 'file');
  }
  final replaces = planned['replaces'];
  if (replaces is bool) details.add('replaces: ${replaces ? 'yes' : 'no'}');
  final asks = planned['asks'];
  if (asks is bool) details.add('asks: ${asks ? 'yes' : 'no'}');
  final head = to == null && fallback == null
      ? 'Would $verb ${displayName(from)}'
      : 'Would $verb $shown';
  return details.isEmpty ? head : '$head\n  ${details.join('; ')}';
}

String _renderRename(CallAction action, Map<String, Object?> data) {
  final oldName = displayName(action.context.oldName ?? '');
  final newName = displayName(action.context.newName ?? '');
  final planned = data['planned'];
  if (planned is Map) {
    return _renderPlannedChange(
      planned.cast<String, Object?>(),
      'rename',
      fallback: '$oldName → $newName',
    );
  }
  if (data['ok'] == false) return 'Rename failed: $oldName';
  return 'Renamed $oldName → $newName';
}

String _renderDelete(Map<String, Object?> data) {
  final planned = data['planned'];
  if (planned is Map) {
    final p = planned.cast<String, Object?>();
    final items = p['items'] is num ? (p['items'] as num).toInt() : 0;
    final files = p['files'] is num ? (p['files'] as num).toInt() : 0;
    final bytes = p['bytes'] is num ? p['bytes'] as num : null;
    final complete = p['complete'] == true;
    final toTrash = p['toTrash'] == true;
    final asks = p['asks'] == true;
    final head = toTrash
        ? 'Would move ${plural(items, 'item')} to Trash: '
              '${plural(files, 'file')}, ${humanBytes(bytes)}'
        : 'Would delete ${plural(items, 'item')} for good: '
              '${plural(files, 'file')}, ${humanBytes(bytes)}';
    final details = <String>[
      'to Trash: ${toTrash ? 'yes' : 'no'}',
      'complete: ${complete ? 'yes' : 'no'}',
      'asks: ${asks ? 'yes' : 'no'}',
      if (!complete) 'some folders were not counted to the end',
    ];
    return '$head\n  ${details.join('; ')}';
  }
  final rawReport = data['report'];
  final report = rawReport is Map
      ? rawReport.cast<String, Object?>()
      : <String, Object?>{};
  int count(String key) {
    final value = report[key];
    return value is num ? value.toInt() : 0;
  }

  final deleted = count('deleted');
  final binned = count('binned');
  final failed = count('failed');
  final refused = count('refused');
  final stopped = report['stopped'] == true;
  final rawLeft = data['left'];
  final left = rawLeft is List
      ? [
          for (final item in rawLeft)
            if (item is String) displayName(item) else displayName('$item'),
        ]
      : const <String>[];
  final maybeInPart = data['maybeInPart'] == true || data['partly'] == true;
  if (deleted == 0 &&
      failed == 0 &&
      refused == 0 &&
      !stopped &&
      left.isEmpty &&
      !maybeInPart) {
    return 'Nothing was deleted';
  }
  String base;
  if (deleted == 0) {
    base = 'Nothing was deleted';
  } else if (binned == deleted) {
    base = 'Moved ${plural(deleted, 'item')} to Trash';
  } else if (binned > 0) {
    base = 'Deleted ${plural(deleted, 'item')} ($binned to Trash)';
  } else {
    base = 'Deleted ${plural(deleted, 'item')}';
  }
  final extras = <String>[];
  if (failed > 0) extras.add('$failed failed');
  if (refused > 0) extras.add('$refused refused');
  if (stopped) extras.add('stopped');
  final lines = <String>[
    extras.isEmpty ? base : '$base (${extras.join(', ')})',
  ];
  if (left.isNotEmpty || maybeInPart) {
    lines.add('Partly done.');
    if (left.isNotEmpty) lines.add('Left: ${left.join(', ')}');
    if (maybeInPart) {
      lines.add('Some of what is in a folder may be gone.');
    }
  }
  return lines.join('\n');
}

String _renderTaskList(Map<String, Object?> data) {
  final tasks = data['tasks'];
  if (tasks is! List) return '';
  final lines = <String>[];
  for (final raw in tasks) {
    if (raw is! Map) continue;
    final t = raw.cast<String, Object?>();
    final id = t['id'] is String ? t['id'] as String : '';
    final name = t['name'] is String ? t['name'] as String : '';
    final mode = t['mode'] is String ? t['mode'] as String : '';
    final schedule = t['schedule'] is String ? t['schedule'] as String : '';
    final lastRun = t['lastRun'];
    final last = lastRun is String && lastRun.isNotEmpty
        ? 'last ${displayName(formatDate(lastRun))}'
        : 'never';
    lines.add(
      [
        displayName(id),
        displayName(name),
        displayName(mode),
        displayName(schedule),
        last,
      ].join('  '),
    );
  }
  return lines.join('\n');
}

String _renderTaskRun(CallAction action, Map<String, Object?> data) {
  final id = displayName(action.context.taskId ?? '');
  final status = data['status'];
  final jobId = data['jobId'];
  if (status is String &&
      (status == 'failed' ||
          status == 'partial' ||
          status == 'stopped' ||
          status == 'cancelled' ||
          status == 'canceled' ||
          status == 'timeout')) {
    final job = jobId == null ? '' : ' (job $jobId)';
    final state = jobId == null ? '' : ': ${displayName(status)}';
    final error = data['error'];
    final why = error is String && error.isNotEmpty
        ? ': ${displayName(error)}'
        : '';
    return 'Task $id failed$job$state$why';
  }
  if (status == 'done' || status == 'success') {
    final job = jobId == null ? '' : ' (job $jobId)';
    final state = jobId == null || status == 'done'
        ? ''
        : ': ${displayName('$status')}';
    return 'Finished task $id$job$state';
  }
  final job = jobId == null ? '' : ' (job $jobId)';
  final state = status is String && status.isNotEmpty
      ? ': ${displayName(status)}'
      : '';
  return 'Started task $id$job$state';
}

String _renderTransfers(Map<String, Object?> data) {
  final transfers = data['transfers'];
  if (transfers is! List) return '';
  final lines = <String>[];
  for (final raw in transfers) {
    if (raw is! Map) continue;
    final t = raw.cast<String, Object?>();
    final jobId = t['jobId'];
    final type = t['type'] is String ? t['type'] as String : '';
    final state = t['state'] is String ? t['state'] as String : '';
    final bytes = t['bytes'];
    final total = t['total'];
    String percent = '-';
    if (bytes is num && total is num && total > 0) {
      percent = '${(bytes * 100 / total).round()}%';
    }
    final parts = <String>[
      jobId == null ? '-' : '$jobId',
      displayName(type),
      displayName(state),
      percent,
    ];
    final src = t['src'];
    final dst = t['dst'];
    if (src is String && dst is String) {
      parts.add('${displayName(src)} → ${displayName(dst)}');
    }
    final error = t['error'];
    final line = parts.join('  ');
    lines.add(
      error is String && error.isNotEmpty
          ? '$line  ${displayName(error)}'
          : line,
    );
  }
  return lines.join('\n');
}

String _renderStop(CallAction action, Map<String, Object?> data) {
  final id = action.context.jobId ?? '';
  if (data['stopped'] == true) return 'Stopped job $id';
  return 'Could not stop job $id';
}

String renderSettingsStatusText(
  SettingsAction action,
  Map<String, Object?> data,
) {
  final damaged = data['damaged'] == true || data['unknownVersion'] == true;
  if (action.kind == 'cliStatus') {
    final on = data['cli'] == true || data['cliEnabled'] == true;
    final lines = <String>[];
    if (damaged) {
      lines.add(
        'Assistant settings could not be read (damaged or unknown version), so the switches are off.',
      );
    }
    lines.add('Commands in a terminal: ${on && !damaged ? 'on' : 'off'}');
    final consoleOn = data['consoleEnabled'] == true;
    lines.add(
      'rclone commands in the terminal: '
      '${on && consoleOn && !damaged ? 'on' : 'off'}',
    );
    return lines.join('\n');
  }
  final enabled =
      (data['assistant'] == true || data['enabled'] == true) && !damaged;
  final lines = <String>[];
  if (damaged) {
    lines.add(
      'Assistant settings could not be read (damaged or unknown version), so the switches are off.',
    );
  }
  lines.add('Assistant access: ${enabled ? 'on' : 'off'}');
  final places = data['places'];
  if (places is List && places.isNotEmpty) {
    lines.add('Places:');
    for (final raw in places) {
      if (raw is! Map) continue;
      final p = raw.cast<String, Object?>();
      final name = p['name'] is String
          ? p['name'] as String
          : (p['label'] is String ? p['label'] as String : '');
      final display = displayName(name, shown: p['shown']);
      final id = p['id'];
      final idText = id is String && id.isNotEmpty ? ' ($id)' : '';
      final permsValue = p['permissions'] ?? p['allow'];
      String perms = '';
      if (permsValue is List) {
        perms = permsValue.join(', ');
      } else if (permsValue is String) {
        perms = permsValue;
      }
      final permText = perms.isEmpty ? 'no permissions' : perms;
      final dryOnly = p['dryRunOnly'] == true ? '  dry run only' : '';
      lines.add('  $display$idText  $permText$dryOnly');
      if (p['paused'] == true) {
        lines.add(
          '    This place changed since it was allowed: $display. It is paused until you tick it again.',
        );
      }
    }
  }
  return lines.join('\n');
}

String renderSettingsChangeText(
  SettingsAction action,
  Map<String, Object?> data,
) {
  final message = data['message'];
  if (message is String && message.isNotEmpty) return message;
  switch (action.kind) {
    case 'cliOn':
      return 'Commands in a terminal: on';
    case 'cliOff':
      return 'Commands in a terminal: off';
    case 'mcpOff':
      return 'Assistant access: off';
    case 'mcpAllow':
      final place = _changedPlaceLabel(action, data);
      final perms = (action.args['permissions'] as List?)?.join(', ') ?? '';
      return 'Allowed $place: $perms';
    case 'mcpDeny':
      final place = _changedPlaceLabel(action, data);
      final perms = (action.args['permissions'] as List?) ?? const [];
      return perms.isEmpty
          ? 'Removed $place'
          : 'Removed ${perms.join(', ')} from $place';
    default:
      return 'Updated';
  }
}

/// The place label as the app wrote it in the returned status, with the
/// request's `place` plus `path` as the fallback. An allowed folder comes back
/// from the app as one label (`Files:Docs`); saying only `Files` would hide
/// which folder was allowed. A denied place may be named by its id, so the
/// status label also gives the readable name back.
String _changedPlaceLabel(SettingsAction action, Map<String, Object?> data) {
  final rawPlace = action.args['place'] is String
      ? action.args['place'] as String
      : '';
  final rawPath = action.args['path'] is String
      ? action.args['path'] as String
      : '';
  final requested = rawPath.isEmpty ? rawPlace : '$rawPlace:$rawPath';
  final places = data['places'];
  if (places is List) {
    Map<String, Object?>? asPlace(Object? raw) {
      if (raw is! Map) return null;
      final p = raw.cast<String, Object?>();
      final name = p['name'] is String
          ? p['name'] as String
          : (p['label'] is String ? p['label'] as String : '');
      return name.isEmpty ? null : p;
    }

    String nameOf(Map<String, Object?> p) =>
        p['name'] is String ? p['name'] as String : p['label'] as String;

    for (final raw in places) {
      final p = asPlace(raw);
      if (p == null) continue;
      final name = nameOf(p);
      if (name == requested) return displayName(name, shown: p['shown']);
      if (rawPath.isEmpty && rawPlace.isNotEmpty && p['id'] == rawPlace) {
        return displayName(name, shown: p['shown']);
      }
    }
    // The app may write the path without a trailing slash or with its own
    // spelling. Only use a prefix match when there is a single candidate.
    if (rawPath.isNotEmpty) {
      final prefix = '$rawPlace:';
      final matches = <Map<String, Object?>>[];
      for (final raw in places) {
        final p = asPlace(raw);
        if (p != null && nameOf(p).startsWith(prefix)) matches.add(p);
      }
      if (matches.length == 1) {
        return displayName(
          nameOf(matches.single),
          shown: matches.single['shown'],
        );
      }
    }
  }
  return displayName(requested);
}

String jsonSuccess(Object? data) => encodeJsonSafe({'ok': true, 'data': data});

String jsonError(String code, String message, {String? approval}) {
  final error = <String, Object?>{'code': code, 'message': message};
  if (approval != null) error['approval'] = approval;
  return encodeJsonSafe({'ok': false, 'error': error});
}
