/// Enter does something else here than on Windows and Linux: it is said once,
/// and can be changed.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../commands/primary_key.dart';
import '../theme/tokens.dart';
import 'mac_button.dart';
import 'mac_icons.dart';
import 'mac_keys.dart';
import 'mac_options.dart';
import 'mac_region.dart';
import 'mac_style.dart';

/// Above the files the first time this layout is used, until it is answered.
/// Never on an Apple keyboard, whose users know it.
class MacEnterHint extends ConsumerWidget {
  const MacEnterHint({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (isAppleKeys ||
        ref.watch(macEnterHintSeenProvider) ||
        ref.watch(macEnterOpensProvider)) {
      return const SizedBox.shrink();
    }
    final s = MacStyle.of(context);
    final opens = macKeys.wordsOf('openItem').firstOrNull;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      liveRegion: true,
      child: Container(
        color: s.stripe,
        padding: const EdgeInsets.symmetric(
          horizontal: Space.x3,
          vertical: Space.x1,
        ),
        child: Row(
          children: [
            MacIcon(Glyph.keyboard, size: 16, color: s.detail),
            const SizedBox(width: Space.x2),
            Expanded(
              child: Text(
                'In macOS Style, Enter renames.'
                '${opens == null ? '' : ' $opens opens.'}',
                style: s.text(12),
              ),
            ),
            const SizedBox(width: Space.x2),
            MacPressable(
              label: 'OK',
              onPressed: () {
                ref.read(macEnterHintSeenProvider.notifier).set(true);
                macFocusFiles(ref);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.x3,
                  vertical: Space.x1,
                ),
                child: Text(
                  'OK',
                  style: s.text(12, color: s.accent, weight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Enter opens", in Settings.
class MacEnterSettingsRow extends ConsumerWidget {
  const MacEnterSettingsRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x4),
      child: MergeSemantics(
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Enter opens',
                    style: TextStyle(color: c.text, fontSize: 13),
                  ),
                  Text(
                    'When off, Enter renames what is selected.',
                    style: TextStyle(color: c.textFaint, fontSize: 11),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.x2),
            Switch(
              value: ref.watch(macEnterOpensProvider),
              onChanged: ref.read(macEnterOpensProvider.notifier).set,
            ),
          ],
        ),
      ),
    );
  }
}
