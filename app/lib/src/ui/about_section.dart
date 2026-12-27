import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/rclone_version.dart';
import '../state/engine_controller.dart';
import '../state/website.dart';
import 'licenses.dart';
import 'theme/tokens.dart';

/// Settings → About: the user guide and the website, and what Airclone is made
/// of. A copy from a store shows only the licenses, see state/website.dart.
class AboutSection extends ConsumerStatefulWidget {
  const AboutSection({super.key});

  @override
  ConsumerState<AboutSection> createState() => _AboutSectionState();
}

class _AboutSectionState extends ConsumerState<AboutSection> {
  /// The address that no browser took, to type on another device.
  String? _notOpened;

  Future<void> _open(String url) async {
    final opened = await ref.read(openInBrowserProvider)(url);
    if (mounted) setState(() => _notOpened = opened ? null : url);
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final links = ref.watch(websiteLinksProvider);
    final engine = ref.watch(engineControllerProvider);
    final version = engine.version;
    final beta =
        version != null && (RcloneVersion.parse(version)?.isBeta ?? false);
    final built = beta ? ref.watch(engineBuiltProvider).valueOrNull : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          key: const ValueKey('about-engine-version'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.memory_outlined, size: 16, color: c.textMuted),
            const SizedBox(width: Space.x2),
            Expanded(
              child: Text(
                engineAboutLabel(
                  version,
                  built: built,
                  builtIn: engine.builtIn,
                ),
                style: TextStyle(color: c.textMuted, fontSize: 13),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.x4),
        Wrap(
          spacing: Space.x2,
          runSpacing: Space.x2,
          children: [
            if (links) ...[
              OutlinedButton.icon(
                onPressed: () => _open(kGuideUrl),
                icon: const Icon(Icons.menu_book_outlined, size: 16),
                label: const Text('User guide'),
              ),
              OutlinedButton.icon(
                onPressed: () => _open(kWebsiteUrl),
                icon: const Icon(Icons.public, size: 16),
                label: const Text('Website'),
              ),
            ],
            OutlinedButton.icon(
              onPressed: () => openLicenses(context, ref),
              icon: const Icon(Icons.description_outlined, size: 16),
              label: const Text('Licenses'),
            ),
          ],
        ),
        if (links && _notOpened != null) ...[
          const SizedBox(height: Space.x2),
          Text(
            'No browser opened. The address is $_notOpened',
            style: TextStyle(color: c.textMuted, fontSize: 13),
          ),
        ],
      ],
    );
  }
}
