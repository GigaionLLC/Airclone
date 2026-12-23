import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/engine_use.dart';
import 'escape_cancels.dart';
import 'quit_dialog.dart';

/// What restarting the engine does to [use], a paragraph for each kind.
String engineRestartWarning(EngineUse use) {
  final EngineUse(:cost, :serves) = use;
  final one = cost.running + cost.waiting == 1;
  final many = cost.mounts.length > 1;
  return [
    if (cost.stopsTransfers)
      '${quitTransfersLine(cost)} The restart stops ${one ? 'it' : 'them'}, '
          'and ${one ? 'it does' : 'they do'} not carry on by '
          '${one ? 'itself' : 'themselves'}.',
    if (cost.writing > 0) kUnfinishedWarning,
    if (cost.mounts.isNotEmpty)
      '${cost.mounts.join(', ')} ${many ? 'are' : 'is'} mounted through '
          'Airclone and will be disconnected. An app that still uses '
          '${many ? 'those drives' : 'that drive'} may lose unsaved work.',
    if (serves > 0)
      '${serves == 1 ? 'What is served on the network stops' : '$serves things that are served on the network stop'} '
          'until you start ${serves == 1 ? 'it' : 'them'} again.',
  ].join('\n\n');
}

/// Whether the engine may be restarted now. Asks only when that cuts something
/// off, and says no when there is something and nobody to ask. [context] may be
/// gone by now, which is why the [container] comes with it.
Future<bool> confirmEngineRestart(
  BuildContext context,
  ProviderContainer container,
) async {
  final use = await engineUseNow(container);
  if (use.isFree) return true;
  if (!context.mounted) return false;
  final answer = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dctx) => EscapeCancels(
      child: AlertDialog(
        title: const Text('Restart the engine now?'),
        scrollable: true,
        content: Text(engineRestartWarning(use)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dctx, true),
            child: const Text('Restart anyway'),
          ),
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.pop(dctx, false),
            child: const Text('Not now'),
          ),
        ],
      ),
    ),
  );
  return answer ?? false;
}
