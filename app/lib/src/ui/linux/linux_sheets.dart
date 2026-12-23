/// The sheets of a narrow window that is used with a finger: menus, bubbles and
/// small windows come up from the bottom, within reach of a thumb.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import '../commands/command.dart' show CommandMark;
import '../layout_kit/menu.dart';
import '../overflow_name.dart';
import '../theme/motion.dart';
import 'linux_icons.dart';
import 'linux_style.dart';

/// Opens [builder] at the bottom of the window, above a keyboard on the screen.
/// It is a page: the system's Back, a pull down and a press above it close it.
/// Completes with what [closeLinuxSheet] was given.
Future<T?> showLinuxSheet<T>(
  BuildContext context, {
  required String label,
  required WidgetBuilder builder,
  LinuxInput input = LinuxInput.touch,
}) {
  final s = LinuxStyle.of(context);
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    barrierLabel: 'Close',
    barrierColor: s.color.shade.withValues(alpha: .5),
    backgroundColor: s.color.dialog,
    elevation: 0,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(LinuxSizes.dialogRadius),
      ),
      side: s.lines ? BorderSide(color: s.color.text) : BorderSide.none,
    ),
    constraints: const BoxConstraints(maxWidth: LinuxSizes.sheet),
    sheetAnimationStyle: AnimationStyle(
      duration: motionDuration(context, LinuxStyle.fade),
      reverseDuration: motionDuration(context, LinuxStyle.fade),
    ),
    builder: (context) => LinuxScope(
      input: input,
      narrow: true,
      sheets: true,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: LayoutBuilder(
          builder: (context, box) => ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: max(0, box.maxHeight - LinuxSizes.aboveSheet),
            ),
            child: SafeArea(
              top: false,
              child: Semantics(
                scopesRoute: true,
                namesRoute: true,
                explicitChildNodes: true,
                label: label,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _Handle(),
                    Flexible(child: Builder(builder: builder)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Closes the sheet [context] is in, once. On its way out it is still there, and
/// a second answer would close the window behind it.
void closeLinuxSheet<T>(BuildContext context, [T? answer]) {
  if (ModalRoute.of(context)?.isCurrent ?? false) {
    Navigator.of(context).pop(answer);
  }
}

class _Handle extends StatelessWidget {
  const _Handle();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: LinuxStyle.of(context).color.groupLine,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    ),
  );
}

/// Opens a menu as a sheet. What was chosen runs after it has closed.
Future<void> showLinuxMenuSheet(
  BuildContext context, {
  required String title,
  required List<KitMenuEntry> rows,
  List<KitMenuItem> strip = const [],
}) async {
  if (rows.isEmpty && strip.isEmpty) return;
  final chosen = await showLinuxSheet<KitMenuItem>(
    context,
    label: title,
    builder: (_) => LinuxMenuSheet(title: title, rows: rows, strip: strip),
  );
  chosen?.onSelected?.call();
}

/// The rows of a menu. A submenu takes their place, with a way back on top.
class LinuxMenuSheet extends StatefulWidget {
  const LinuxMenuSheet({
    super.key,
    required this.title,
    required this.rows,
    this.strip = const [],
  });
  final String title;
  final List<KitMenuEntry> rows;
  final List<KitMenuItem> strip;

  @override
  State<LinuxMenuSheet> createState() => _LinuxMenuSheetState();
}

class _LinuxMenuSheetState extends State<LinuxMenuSheet> {
  /// The submenus that are open, one in another.
  final _in = <(String, List<KitMenuEntry>)>[];

  void _choose(KitMenuItem item) {
    if (item.children case final children?) {
      return setState(() => _in.add((item.label, children())));
    }
    closeLinuxSheet(context, item);
  }

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final (title, rows) = _in.lastOrNull ?? (widget.title, widget.rows);
    final line = Divider(
      height: 13,
      thickness: 1,
      indent: LinuxSizes.menuText,
      endIndent: LinuxSizes.menuText,
      color: s.color.menuLine,
    );
    // Back goes out of a submenu first.
    return PopScope(
      canPop: _in.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && _in.isNotEmpty) setState(_in.removeLast);
      },
      child: Material(
        type: MaterialType.transparency,
        textStyle: DefaultTextStyle.of(context).style.merge(s.body),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_in.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  LinuxSizes.menuText,
                  0,
                  LinuxSizes.menuText,
                  8,
                ),
                child: Semantics(
                  header: true,
                  child: Center(
                    heightFactor: 1,
                    child: OverflowName(
                      title,
                      align: TextAlign.center,
                      style: s.title,
                    ),
                  ),
                ),
              )
            else
              _Row(
                KitMenuItem.back(title),
                onTap: () => setState(_in.removeLast),
              ),
            Flexible(
              child: ListView(
                // A submenu starts at its top.
                key: ValueKey(_in.length),
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 8),
                children: [
                  if (_in.isEmpty && widget.strip.isNotEmpty) ...[
                    Row(
                      children: [
                        for (final b in widget.strip)
                          Expanded(
                            child: LinuxWordButton(
                              art: b.art,
                              label: b.label,
                              blocked: b.blocked,
                              onPressed: () => _choose(b),
                            ),
                          ),
                      ],
                    ),
                    line,
                  ],
                  for (final r in rows)
                    switch (r) {
                      KitMenuSeparator() => line,
                      KitMenuItem() => _Row(r, onTap: () => _choose(r)),
                    },
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.item, {required this.onTap});
  final KitMenuItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final on = item.enabled;
    // Nothing hovers here, so the reason or the full path is a line of its own.
    final more = item.blocked ?? item.tooltip;
    final radio = item.mark == CommandMark.radio;
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: on,
        header: item.isBack,
        hint: item.isBack ? 'Back' : null,
        checked: item.mark == null ? null : item.on,
        inMutuallyExclusiveGroup: radio,
        child: InkWell(
          onTap: on ? onTap : null,
          splashFactory: NoSplash.splashFactory,
          hoverColor: s.color.menuHover,
          highlightColor: s.color.menuHover,
          focusColor: s.color.menuHover,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: s.size.menuRow),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: LinuxSizes.menuText,
                vertical: 6,
              ),
              child: Row(
                children: [
                  if (item.isBack) ...[
                    const LinuxIcon(Glyph.chevronLeft, size: 14),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.label,
                          style: item.isBack
                              ? s.title
                              : on
                              ? s.body
                              : s.second,
                        ),
                        if (more != null) Text(more, style: s.caption),
                      ],
                    ),
                  ),
                  if (item.mark != null && (item.on || radio)) ...[
                    const SizedBox(width: 12),
                    SizedBox.square(
                      dimension: LinuxSizes.menuRadio,
                      child: item.on
                          ? LinuxIcon(Glyph.check, color: s.color.text)
                          : null,
                    ),
                  ] else if (item.children != null) ...[
                    const SizedBox(width: 12),
                    LinuxIcon(
                      Glyph.chevronRight,
                      size: 14,
                      color: on ? s.color.text : s.color.offIcon,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An icon with a word under it, for a strip that has to be understood at once.
/// Pressed while it is [blocked] it says why.
class LinuxWordButton extends StatelessWidget {
  const LinuxWordButton({
    super.key,
    this.art,
    required this.label,
    this.name,
    this.blocked,
    required this.onPressed,
  });

  final Widget? art;
  final String label;

  /// For a screen reader, where [label] alone does not say it.
  final String? name;
  final String? blocked;
  final VoidCallback onPressed;

  /// As high as every one of them is, at the text size of the system.
  static double heightOf(BuildContext context) => max(
    LinuxStyle.of(context).size.strip,
    LinuxSizes.stripIcon +
        4 +
        _scaler(context).scale(LinuxStyle.smallSize) * 1.4 +
        14,
  );

  static TextScaler _scaler(BuildContext context) => MediaQuery.textScalerOf(
    context,
  ).clamp(maxScaleFactor: LinuxSizes.wordScale);

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final on = blocked == null;
    final color = on ? s.color.text : s.color.offIcon;
    return Semantics(
      button: true,
      enabled: on,
      label: name ?? label,
      hint: blocked,
      onTap: on ? onPressed : null,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(LinuxSizes.radius),
        splashFactory: NoSplash.splashFactory,
        hoverColor: s.color.menuHover,
        highlightColor: s.color.pressed,
        onTap: on
            ? onPressed
            : () => ScaffoldMessenger.maybeOf(context)
                ?..hideCurrentSnackBar()
                ..showSnackBar(SnackBar(content: Text(blocked!))),
        child: SizedBox(
          height: heightOf(context),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconTheme.merge(
                data: IconThemeData(size: LinuxSizes.stripIcon, color: color),
                child: SizedBox.square(
                  dimension: LinuxSizes.stripIcon,
                  child: art,
                ),
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                // Narrower rather than cut off.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    textScaler: _scaler(context),
                    style: s.text(
                      size: LinuxStyle.smallSize,
                      color: on ? s.color.text : s.color.second,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
