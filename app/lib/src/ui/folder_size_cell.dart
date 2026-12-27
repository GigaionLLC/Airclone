import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/browser_controller.dart';
import 'pane_drag.dart' show joinPath;
import '../state/device_form.dart';
import '../state/folder_sizes.dart';
import 'format.dart';
import 'theme/tokens.dart';

/// A quiet size cell. With a mouse or keyboard it also asks for the size.
class FolderSizeCell extends ConsumerStatefulWidget {
  const FolderSizeCell({
    super.key,
    required this.at,
    required this.style,
    this.menuOnly = false,
  });

  final FolderSizeAddress at;
  final TextStyle style;
  final bool menuOnly;

  @override
  ConsumerState<FolderSizeCell> createState() => _FolderSizeCellState();
}

class _FolderSizeCellState extends ConsumerState<FolderSizeCell> {
  FolderSizes? _sizes;
  bool _hover = false;
  bool _focus = false;

  @override
  void didUpdateWidget(FolderSizeCell old) {
    super.didUpdateWidget(old);
    if (old.at != widget.at) _sizes?.hidden(this);
  }

  @override
  void dispose() {
    _sizes?.hidden(this);
    super.dispose();
  }

  bool _inView() {
    if (!mounted) return false;
    final object = context.findRenderObject();
    final position = Scrollable.maybeOf(context)?.position;
    if (object == null || position == null || !position.hasViewportDimension) {
      return true;
    }
    final top = RenderAbstractViewport.maybeOf(
      object,
    )?.getOffsetToReveal(object, 0).offset;
    return top == null ||
        top >= position.pixels - Space.x8 &&
            top <= position.pixels + position.viewportDimension;
  }

  @override
  Widget build(BuildContext context) {
    final at = widget.at;
    final form = ref.watch(deviceFormProvider);
    final size = ref.watch(folderSizesProvider.select((rows) => rows[at]));
    final running = ref.watch(
      folderSizeBusyProvider.select((rows) => rows.contains(at)),
    );
    final sizes = ref.read(folderSizesProvider.notifier);
    _sizes = sizes;
    if (at.remote.isDisk &&
        form == DeviceForm.desktop &&
        ref.watch(automaticFolderSizesProvider) == true &&
        !running &&
        size == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || at != widget.at) return;
        sizes.visible(this, at, inView: _inView);
      });
    }
    final label = size == null
        ? 'Calculate'
        : size.entries < 0
        ? 'Size unavailable'
        : size.incomplete
        // In front, so that a narrow column cannot cut the mark off.
        ? '≥ ${humanSize(size.bytes)}'
        : humanSize(size.bytes);
    final text = Text(
      label,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.end,
      style: widget.style,
    );
    final progress = Align(
      alignment: AlignmentDirectional.centerEnd,
      child: SizedBox.square(
        dimension: Space.x3,
        child: CircularProgressIndicator(
          strokeWidth: 1.5,
          color: widget.style.color,
        ),
      ),
    );
    // A finger has no room for a second button in a row, and a remote walks the
    // rows: there the folder's menu asks, and the cell shows the answer.
    final pointer = form == DeviceForm.desktop || form == DeviceForm.web;
    if (widget.menuOnly || !pointer) {
      return running
          ? progress
          : size == null
          ? const SizedBox.shrink()
          : text;
    }
    if (size != null && !running && !size.incomplete) return text;
    void press() => sizes.calculate(at);
    return FocusableActionDetector(
      onShowFocusHighlight: (value) => setState(() => _focus = value),
      onShowHoverHighlight: (value) => setState(() => _hover = value),
      mouseCursor: SystemMouseCursors.click,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => press(),
        ),
      },
      child: Semantics(
        button: true,
        label: running
            ? 'Stop calculating folder size'
            : 'Calculate folder size',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: press,
          child: running
              ? progress
              : Opacity(
                  opacity: size != null || _hover || _focus ? 1 : 0,
                  child: text,
                ),
        ),
      ),
    );
  }
}

List<FolderSizeAddress> shownFolders(BrowserState state) {
  final remote = state.remote;
  if (remote == null) return const [];
  final parent = state.openFolder;
  final files = parent == state.path
      ? state.visibleEntries
      : state.shownIn(parent, state.openEntries);
  return [
    for (final f in files)
      if (f.isDir) (remote: remote, path: joinPath(parent, f.name)),
  ];
}
