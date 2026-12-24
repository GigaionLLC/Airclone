import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
