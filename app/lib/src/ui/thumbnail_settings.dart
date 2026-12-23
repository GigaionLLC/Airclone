import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/android_native.dart';
import '../state/cache_crypto.dart';
import '../state/device_form.dart';
import '../state/folder_preview.dart';
import '../state/host_platform.dart';
import '../state/thumbnail_disk.dart';
import '../state/thumbnail_prefs.dart';
import '../state/thumbnail_service.dart';
import 'format.dart';
import 'theme/tokens.dart';

/// Settings > Thumbnails and previews.
class ThumbnailSettingsSection extends ConsumerWidget {
  const ThumbnailSettingsSection({super.key, this.asksMobileData});

  /// Whether this device can be on mobile data and can tell. Decided by the
  /// platform unless given.
  final bool? asksMobileData;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(thumbnailPrefsProvider);
    final change = ref.read(thumbnailPrefsProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SwitchRow(
          title: 'Always show icons, never thumbnails',
          help:
              'For all places. To choose for one remote or for '
              '${ref.watch(deviceFormProvider).thisOne}, '
              '${HostPlatform.isMobile ? '' : 'right-click it, or '}'
              'use Thumbnails in the View menu.',
          value: prefs.never,
          onChanged: change.setNever,
        ),
        const SizedBox(height: Space.x3),
        _FolderPicturesRow(
          value: prefs.folders,
          onChanged: prefs.never ? null : change.setFolders,
        ),
        if (asksMobileData ??
            (HostPlatform.isAndroid && !androidIsTelevision)) ...[
          const SizedBox(height: Space.x3),
          _SwitchRow(
            title: 'Save mobile data',
            help: 'Only small pictures load. Stored ones always show.',
            value: prefs.saveMobileData,
            onChanged: prefs.never ? null : change.setSaveMobileData,
          ),
        ],
        // A browser gives the app no folder to keep them in.
        if (!HostPlatform.isWeb) ...[
          const SizedBox(height: Space.x3),
          const _StoredRow(),
          const SizedBox(height: Space.x3),
          _SwitchRow(
            title: 'Keep in memory only',
            help: 'Never write thumbnails to disk (highest privacy).',
            value: ref.watch(cacheMemoryOnlyProvider),
            onChanged: ref.read(cacheMemoryOnlyProvider.notifier).set,
          ),
        ],
      ],
    );
  }
}

class _Titles extends StatelessWidget {
  const _Titles({required this.title, required this.help});
  final String title;
  final String help;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: TextStyle(color: c.text, fontSize: 13)),
        Text(help, style: TextStyle(color: c.textFaint, fontSize: 11)),
      ],
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.help,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String help;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Row(
      children: [
        Expanded(
          child: _Titles(title: title, help: help),
        ),
        const SizedBox(width: Space.x3),
        Switch(value: value, onChanged: onChanged),
      ],
    ),
  );
}

class _FolderPicturesRow extends ConsumerWidget {
  const _FolderPicturesRow({required this.value, required this.onChanged});
  final FolderPictures value;
  final ValueChanged<FolderPictures>? onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final here = 'On ${ref.watch(deviceFormProvider).thisOne}';
    final change = onChanged;
    const titles = _Titles(
      title: 'Pictures on folders',
      help:
          'On a remote, this lists each folder and downloads a picture from it.',
    );
    // Large text leaves the words no room beside the choice.
    final large = MediaQuery.textScalerOf(context).scale(10) > 14;
    final choice = DropdownButton<FolderPictures>(
      value: value,
      isDense: true,
      isExpanded: large,
      style: TextStyle(color: AircloneTheme.of(context).text, fontSize: 13),
      items: [
        for (final v in FolderPictures.values)
          DropdownMenuItem(
            value: v,
            child: Text(v == FolderPictures.here ? here : v.label),
          ),
      ],
      onChanged: change == null ? null : (v) => change(v!),
    );
    if (large) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          titles,
          const SizedBox(height: Space.x2),
          choice,
        ],
      );
    }
    return Row(
      children: [
        const Expanded(child: titles),
        const SizedBox(width: Space.x3),
        choice,
      ],
    );
  }
}

/// "214 MB of 1.0 GB", and Clear.
class _StoredRow extends ConsumerStatefulWidget {
  const _StoredRow();

  @override
  ConsumerState<_StoredRow> createState() => _StoredRowState();
}

class _StoredRowState extends ConsumerState<_StoredRow> {
  int? _size;
  bool _clearing = false;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    final size = await thumbCacheSize();
    if (mounted) setState(() => _size = size);
  }

  Future<void> _clear() async {
    setState(() => _clearing = true);
    // Taken now: Settings may be closed before the files are deleted.
    final disk = ref.read(thumbDiskProvider);
    final files = ref.read(thumbnailServiceProvider);
    final folders = ref.read(folderPreviewServiceProvider);
    await clearThumbCache();
    disk.forget();
    // The ones in RAM too, or the thumbnails just deleted keep showing.
    files.clearMemoryCache();
    folders.clearMemoryCache();
    if (!mounted) return;
    setState(() => _clearing = false);
    await _measure();
  }

  @override
  Widget build(BuildContext context) {
    final size = _size;
    final limit = humanSize(ref.read(thumbDiskProvider).limit);
    return Row(
      children: [
        Expanded(
          child: _Titles(
            title: 'Stored thumbnails',
            help: size == null
                ? 'Calculating…'
                : '${humanSize(size)} of $limit. Encrypted, and the oldest go '
                      'first.',
          ),
        ),
        const SizedBox(width: Space.x3),
        TextButton(
          onPressed: _clearing ? null : _clear,
          child: Text(_clearing ? 'Clearing…' : 'Clear'),
        ),
      ],
    );
  }
}
