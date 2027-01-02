/// The notice line in the file area for big-folder listings.
///
/// Step 1: a listing runs as a job with a live count and Stop; S3 folders over
/// 1,000 rows show upload dates and say so (their exact dates would need one
/// request per file). Step 2: a partial S3 folder says how many rows are shown,
/// offers Stop, Load more and "Name starts with" (asked of S3 itself).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/big_folder_paging.dart';
import '../state/browse_listing.dart';
import '../state/browser_controller.dart';
import 'column_header.dart' show SortKey;
import 'theme/tokens.dart';

class BigFolderNotice extends ConsumerStatefulWidget {
  const BigFolderNotice({super.key, required this.pane});

  final int pane;

  @override
  ConsumerState<BigFolderNotice> createState() => _BigFolderNoticeState();
}

class _BigFolderNoticeState extends ConsumerState<BigFolderNotice> {
  final _starts = TextEditingController();
  final _focus = FocusNode();
  String? _folder;

  @override
  void dispose() {
    _starts.dispose();
    _focus.dispose();
    super.dispose();
  }

  static String _fmt(int n) {
    final s = n.toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }

  static String _sortLabel(SortKey k) => switch (k) {
    SortKey.name => 'name',
    SortKey.size => 'size',
    SortKey.modified => 'date',
    SortKey.type => 'type',
  };

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(paneProvider(widget.pane));
    final remote = s.remote;
    if (remote == null) return const SizedBox.shrink();
    final c = AircloneTheme.of(context);
    final platform = Theme.of(context).platform;
    final touch =
        platform == TargetPlatform.android || platform == TargetPlatform.iOS;
    final bf = s.bigFolder;

    Widget action(String label, VoidCallback onPressed) => TextButton(
      style: touch
          ? TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              visualDensity: VisualDensity.standard,
              tapTargetSize: MaterialTapTargetSize.padded,
            )
          : null,
      onPressed: onPressed,
      child: Text(label),
    );

    if (bf == null) {
      if (s.loading && s.listingCount != null) {
        return _bar(
          c,
          icon: Icons.hourglass_top_rounded,
          color: c.info,
          text: 'Loading folder… at least ${s.listingCount} items listed.',
          action: action(
            'Stop',
            ref.read(paneProvider(widget.pane).notifier).stop,
          ),
        );
      }
      if (!s.loading &&
          usesServerDates(remote) &&
          s.entries.length > kRealDateFolderLimit) {
        return _bar(
          c,
          icon: Icons.info_outline,
          color: c.info,
          text:
              'Showing upload dates. Exact file dates are not loaded in folders '
              'with more than 1,000 items.',
        );
      }
      return const SizedBox.shrink();
    }

    final wanted = bf.filterError ? bf.filterText : bf.startsWith;
    if (_folder != s.path) {
      _folder = s.path;
      _starts.text = wanted;
    } else if (_starts.text != wanted && !_focus.hasFocus) {
      _starts.text = wanted;
    }
    final n = _fmt(s.entries.length);
    var text = switch (bf) {
      BigFolderState(unsupportedName: true) =>
        'Very large folder. Showing $n files.',
      BigFolderState(loadError: true, startsWith: final st)
          when st.isNotEmpty =>
        'Very large folder. Showing the first $n files starting with “$st”.',
      BigFolderState(loadError: true) =>
        'Very large folder. Showing the first $n files.',
      BigFolderState(loading: true) when s.entries.isEmpty =>
        'Very large folder. Loading the first files…',
      BigFolderState(loading: true) =>
        'Very large folder. Showing the first $n files; '
            'more load as you scroll.',
      BigFolderState(capped: true) =>
        'Very large folder. Showing the first $n files. '
            'Use Name starts with to narrow the list.',
      BigFolderState(stopped: true) =>
        'Very large folder. Showing $n files. Loading stopped.',
      BigFolderState(startsWith: final st, more: true) when st.isNotEmpty =>
        'Very large folder. Showing the first $n files starting with '
            '“$st”; more load as you scroll.',
      BigFolderState(more: true) =>
        'Very large folder. Showing the first $n files; '
            'more load as you scroll.',
      BigFolderState(startsWith: final st) when st.isNotEmpty =>
        'Very large folder. Showing all $n files starting with “$st”.',
      _ => 'Very large folder. Showing $n files.',
    };
    if (bf.incomplete && !(s.sortKey == SortKey.name && s.ascending)) {
      text +=
          ' Sorted by ${_sortLabel(s.sortKey)}'
          '${s.ascending ? '' : ' descending'} — only the loaded files are '
          'sorted.';
    }
    if (bf.incomplete && s.filter.trim().isNotEmpty) {
      text += ' Search only checks the loaded files.';
    }
    final selectionText = s.allOnScreenSelected
        ? '${_fmt(s.selectionCount)} loaded files selected, not the whole folder'
        : null;

    final actions = <Widget>[
      if (bf.refreshError && !bf.loading)
        action(
          'Try again',
          () => ref.read(paneProvider(widget.pane).notifier).refresh(),
        )
      else if (bf.filterError && !bf.loading)
        action(
          'Try again',
          () => ref
              .read(paneProvider(widget.pane).notifier)
              .setBigFolderStartsWith(bf.filterText),
        )
      else if (bf.loadError &&
          !bf.loading &&
          !bf.stopped &&
          !bf.capped &&
          !bf.unsupportedName)
        action(
          'Try again',
          () =>
              ref.read(paneProvider(widget.pane).notifier).loadMoreBigFolder(),
        )
      else if (bf.more &&
          !bf.loading &&
          !bf.stopped &&
          !bf.capped &&
          !bf.unsupportedName &&
          !bf.refreshError &&
          !bf.filterError)
        action(
          'Load more',
          () =>
              ref.read(paneProvider(widget.pane).notifier).loadMoreBigFolder(),
        ),
      if (!bf.stopped &&
          !bf.capped &&
          !bf.unsupportedName &&
          !bf.refreshError &&
          !bf.filterError &&
          (bf.more || bf.loading))
        action(
          'Stop',
          () => ref.read(paneProvider(widget.pane).notifier).stopBigFolder(),
        ),
      SizedBox(
        width: 180,
        child: MergeSemantics(
          child: Semantics(
            label: 'Name starts with',
            child: TextField(
              key: const ValueKey('big-folder-starts-with'),
              controller: _starts,
              focusNode: _focus,
              decoration: InputDecoration(
                isDense: true,
                hint: ExcludeSemantics(
                  child: Text(
                    'Name starts with',
                    style: TextStyle(color: c.textMuted),
                  ),
                ),
                border: const OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(
                  horizontal: Space.x2,
                  vertical: touch ? 12 : Space.x1,
                ),
                constraints: BoxConstraints(minHeight: touch ? 48 : 0),
              ),
              onSubmitted: (v) => ref
                  .read(paneProvider(widget.pane).notifier)
                  .setBigFolderStartsWith(v),
            ),
          ),
        ),
      ),
    ];

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        color: c.info.withValues(alpha: 0.12),
        padding: const EdgeInsets.symmetric(
          horizontal: Space.x3,
          vertical: Space.x1,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.folder_open_rounded, size: 16, color: c.info),
                const SizedBox(width: Space.x2),
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(color: c.text, fontSize: 12),
                  ),
                ),
              ],
            ),
            if (bf.loadError)
              Padding(
                padding: const EdgeInsets.only(top: Space.x1),
                child: Text(
                  'Could not load more files.',
                  style: TextStyle(
                    color: c.warning,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (bf.refreshError)
              Padding(
                padding: const EdgeInsets.only(top: Space.x1),
                child: Text(
                  'Could not refresh.',
                  style: TextStyle(
                    color: c.warning,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (bf.filterError)
              Padding(
                padding: const EdgeInsets.only(top: Space.x1),
                child: Text(
                  'Could not load files for that name.',
                  style: TextStyle(
                    color: c.warning,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (bf.unsupportedName)
              Padding(
                padding: const EdgeInsets.only(top: Space.x1),
                child: Text(
                  'Airclone cannot show more of this folder here, because a file '
                  'name in it needs special handling.',
                  style: TextStyle(
                    color: c.warning,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (bf.nameError case final message?)
              Padding(
                padding: const EdgeInsets.only(top: Space.x1),
                child: Text(
                  message,
                  style: TextStyle(
                    color: c.warning,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (selectionText != null)
              Padding(
                padding: const EdgeInsets.only(top: Space.x1),
                child: Text(
                  selectionText,
                  style: TextStyle(
                    color: c.warning,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: Space.x1,
              children: actions,
            ),
          ],
        ),
      ),
    );
  }

  Widget _bar(
    AircloneColors c, {
    required IconData icon,
    required Color color,
    required String text,
    Widget? action,
  }) => Container(
    color: color.withValues(alpha: 0.12),
    padding: const EdgeInsets.symmetric(
      horizontal: Space.x3,
      vertical: Space.x1,
    ),
    child: Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: Space.x2),
        Expanded(
          child: Text(text, style: TextStyle(color: c.text, fontSize: 12)),
        ),
        ?action,
      ],
    ),
  );
}
