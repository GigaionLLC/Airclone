import 'dart:async';

import '../state/display_name.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/engine_controller.dart';
import '../state/leftovers.dart';
import '../state/look_intro.dart';
import 'escape_cancels.dart';
import 'theme/tokens.dart';

/// Asks once after the start, as soon as the engine runs and no other question
/// is open, what to do with files that a transfer has left when the app or the
/// computer stopped in the middle of it. Nothing happens to them otherwise.
class LeftoversGate extends ConsumerStatefulWidget {
  const LeftoversGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<LeftoversGate> createState() => _LeftoversGateState();
}

class _LeftoversGateState extends ConsumerState<LeftoversGate> {
  List<Leftover>? _found;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Also again whenever the last dialog over the home screen closes.
    if (ModalRoute.isCurrentOf(context) ?? true) _askSoon();
  }

  void _askSoon() {
    if (_found?.isEmpty ?? false) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _ask());
  }

  Future<void> _ask() async {
    if (_busy || !mounted) return;
    if (ref.read(engineControllerProvider).client == null) return;
    if (ref.read(lookIntroProvider)) return;
    _busy = true;
    try {
      final found = _found ??= await ref.read(leftoversProvider).find();
      if (found.isEmpty || !mounted) return;
      if (ModalRoute.of(context)?.isCurrent == false) return;
      _found = const [];
      await showLeftovers(context, found);
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(engineControllerProvider, (_, now) {
        if (now.client != null) _askSoon();
      })
      ..listen(lookIntroProvider, (_, due) {
        if (!due) _askSoon();
      });
    return widget.child;
  }
}

Future<void> showLeftovers(BuildContext context, List<Leftover> found) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => EscapeCancels(child: LeftoversDialog(found)),
    );

class LeftoversDialog extends ConsumerStatefulWidget {
  const LeftoversDialog(this.found, {super.key});
  final List<Leftover> found;

  @override
  ConsumerState<LeftoversDialog> createState() => _LeftoversDialogState();
}

class _Item {
  _Item(this.left);

  /// Null when nothing is left of it.
  Leftover? left;
  bool wasPutBack = false;
  bool busy = false;
  String? said;
  bool failed = false;
}

class _LeftoversDialogState extends ConsumerState<LeftoversDialog> {
  late final _items = [for (final l in widget.found) _Item(l)];

  Future<void> _do(_Item item, {required bool putBack}) async {
    final left = item.left;
    if (left == null) return;
    setState(() => item.busy = true);
    String said;
    var failed = false;
    try {
      final service = ref.read(leftoversProvider);
      item.left = putBack
          ? await service.putBack(left)
          : await service.remove(left);
      item.wasPutBack |= putBack;
      said = item.left == null
          ? putBack
                ? 'Done. The old files are back.'
                : 'Done. The leftovers are deleted.'
          : putBack
          ? 'Every old file that was missing is back. The others have a new '
                'version in their place and are still in '
                '"${_name(item.left!)}".'
          : 'Not everything could be deleted.';
      failed = !putBack && item.left != null;
    } catch (e) {
      failed = true;
      said = switch (e) {
        RcloneException() => e.message,
        _ => '$e',
      };
    }
    if (!mounted) return;
    setState(() {
      item
        ..busy = false
        ..failed = failed
        ..said = said;
    });
  }

  static String _name(Leftover l) => (l.old ?? l.unpacked)!.split('/').last;

  static String _what(Leftover l) => switch (l.kind) {
    LeftoverKind.file => 'A file was being replaced',
    LeftoverKind.folder => 'Files were being moved over old ones',
    LeftoverKind.archive =>
      'An archive was being written over an old one, and may not be complete',
    LeftoverKind.extract => 'An archive was being extracted over files',
  };

  /// What removing takes away for good.
  static String _loses(Leftover l) => switch (l.kind) {
    LeftoverKind.extract when l.old == null =>
      'Only extracted files are left over. The archive still has them.',
    LeftoverKind.archive =>
      'Putting it back deletes the archive that is there now. Removing deletes '
          'the old archive for good.',
    _ =>
      'Putting them back replaces nothing that is there now. Removing deletes '
          'the old files for good.',
  };

  @override
  Widget build(BuildContext context) {
    final busy = _items.any((i) => i.busy);
    final done = _items.every((i) => i.left == null);
    return AlertDialog(
      title: const Text('A transfer was cut off'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Airclone or the computer stopped in the middle of it. What it '
                'had set aside is still there. Nothing happens to it until you '
                'choose.',
              ),
              for (final item in _items) ..._item(context, item, busy: busy),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: busy ? null : () => Navigator.pop(context),
          child: Text(done ? 'Close' : 'Ask again at the next start'),
        ),
      ],
    );
  }

  List<Widget> _item(BuildContext context, _Item item, {required bool busy}) {
    final theme = Theme.of(context);
    final first = widget.found[_items.indexOf(item)];
    final words = MaterialLocalizations.of(context);
    final at = first.at;
    final left = item.left;
    final hasOld = left?.old != null;
    return [
      const SizedBox(height: Space.x4),
      Text(displayName(first.place), style: theme.textTheme.titleSmall),
      const SizedBox(height: Space.x1),
      Text(
        '${_what(first)} on ${words.formatMediumDate(at)}, '
        '${words.formatTimeOfDay(TimeOfDay.fromDateTime(at))}.'
        '${left == null || item.wasPutBack ? '' : ' ${_loses(left)}'}',
      ),
      if (item.said case final said?) ...[
        const SizedBox(height: Space.x2),
        Text(
          said,
          style: item.failed
              ? TextStyle(color: theme.colorScheme.error)
              : theme.textTheme.bodyMedium,
        ),
      ],
      if (left != null) ...[
        const SizedBox(height: Space.x2),
        Wrap(
          spacing: Space.x2,
          runSpacing: Space.x2,
          children: [
            if (hasOld && !item.wasPutBack)
              FilledButton(
                onPressed: busy ? null : () => _do(item, putBack: true),
                child: const Text('Put the old files back'),
              ),
            OutlinedButton(
              onPressed: busy ? null : () => _do(item, putBack: false),
              child: const Text('Remove the leftovers'),
            ),
          ],
        ),
      ],
    ];
  }
}
