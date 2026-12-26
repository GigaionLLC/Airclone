/// The small windows of the Linux Style layout, which lie over the window and
/// darken it: properties, the choice of columns and captions, a pattern. Also
/// what stands in them: cards with rows, and switches.
library;

import '../../state/display_name.dart';
import 'package:flutter/material.dart';

import '../../state/device_form.dart';
import '../commands/command.dart';
import '../layout_kit/text_size.dart';
import '../theme/motion.dart';
import 'linux_button.dart' show linuxFrame;
import 'linux_fit.dart';
import 'linux_icons.dart';
import 'linux_sheets.dart';
import 'linux_style.dart';

/// Opens [builder] in the middle of the window [s] is in. Escape, the system's
/// Back and a press beside it close it. On a phone it comes up from the bottom.
///
/// What it is used with is worked out here: commands come from outside of every
/// [LinuxScope].
Future<T?> showLinuxDialog<T>(
  CommandScope s, {
  required String label,
  required WidgetBuilder builder,
}) {
  final fit = LinuxFit.of(
    MediaQuery.sizeOf(s.context),
    s.ref.read(deviceFormProvider),
  );
  final input = fit.input;
  if (fit.sheets) {
    return showLinuxSheet<T>(s.context, label: label, builder: builder);
  }
  return showGeneralDialog<T>(
    context: s.context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: LinuxStyle.of(s.context).color.shade,
    transitionDuration: motionDuration(s.context, LinuxStyle.fade),
    transitionBuilder: (_, shown, _, child) =>
        FadeTransition(opacity: shown, child: child),
    pageBuilder: (context, _, _) => LinuxScope(
      input: input,
      // Below a title bar that the app draws itself, and above a keyboard on the
      // screen.
      child: SafeArea(
        child: Padding(
          padding:
              MediaQuery.viewInsetsOf(context) +
              EdgeInsets.all(
                input == LinuxInput.tv
                    ? LinuxSizes.tvInset
                    : LinuxSizes.dialogMargin,
              ),
          child: Center(
            child: Semantics(
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              label: label,
              // Nothing above a page of its own gives it the font of the app.
              child: DefaultTextStyle(
                style: Theme.of(context).textTheme.bodyMedium!,
                child: Builder(builder: builder),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The card of a small window. It grows with the text, never beyond the window.
class LinuxDialogCard extends StatelessWidget {
  const LinuxDialogCard({
    super.key,
    required this.width,
    this.height,
    required this.child,
  });

  final double width;

  /// Null is as high as [child].
  final double? height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final sheet = LinuxScope.of(context).sheets;
    return Container(
      width: sheet ? double.infinity : width * textScaleOf(context),
      height: height,
      // The sheet it is in has the ground and the corners.
      decoration: sheet
          ? null
          : BoxDecoration(
              color: s.color.dialog,
              borderRadius: BorderRadius.circular(LinuxSizes.dialogRadius),
              border: s.lines ? Border.all(color: s.color.text) : null,
              boxShadow: s.shadow,
            ),
      clipBehavior: sheet ? Clip.none : Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        textStyle: DefaultTextStyle.of(context).style.merge(s.body),
        child: child,
      ),
    );
  }
}

/// The strip on top of a small window: its [title] in the middle, whatever stands
/// at its sides.
class LinuxDialogStrip extends StatelessWidget {
  const LinuxDialogStrip({
    super.key,
    this.title,
    this.start = const [],
    this.end = const [LinuxCloseButton()],
  });

  final Widget? title;
  final List<Widget> start;
  final List<Widget> end;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: s.size.strip),
      child: Padding(
        padding: const EdgeInsets.all(LinuxSizes.stripInset),
        child: Row(
          children: [
            ...start,
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: LinuxSizes.stripInset,
                ),
                child: title,
              ),
            ),
            ...end,
          ],
        ),
      ),
    );
  }
}

/// The round button that closes a small window.
class LinuxCloseButton extends StatelessWidget {
  const LinuxCloseButton({super.key, this.label = 'Close', this.onPressed});
  final String label;

  /// Null closes the window it stands in.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final room = s.size.button;
    final round = s.size.input == LinuxInput.mouse
        ? LinuxSizes.closeButton
        : LinuxSizes.closeButton * 1.5;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: SizedBox.square(
        dimension: room,
        child: IconButton(
          onPressed: onPressed ?? () => Navigator.maybePop(context),
          padding: EdgeInsets.zero,
          style: ButtonStyle(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            minimumSize: WidgetStatePropertyAll(Size.square(room)),
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            splashFactory: NoSplash.splashFactory,
            side: WidgetStateProperty.resolveWith(
              (on) => on.contains(WidgetState.focused)
                  ? BorderSide(color: s.color.frame, width: LinuxSizes.frame)
                  : BorderSide.none,
            ),
          ),
          icon: Container(
            width: round,
            height: round,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: s.color.button,
              shape: BoxShape.circle,
              border: s.lines ? Border.all(color: s.color.text) : null,
            ),
            child: LinuxIcon(
              Glyph.close,
              size: round / 2,
              color: s.color.text,
              label: label,
            ),
          ),
        ),
      ),
    );
  }
}

/// Rows that belong together, with a line between them.
class LinuxCard extends StatelessWidget {
  const LinuxCard({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final corners = BorderRadius.circular(LinuxSizes.cardRadius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: corners,
        boxShadow: s.isDark ? null : s.cardShadow,
      ),
      child: Material(
        color: s.color.card,
        shape: RoundedRectangleBorder(
          borderRadius: corners,
          side: s.lines ? BorderSide(color: s.color.text) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        textStyle: DefaultTextStyle.of(context).style.merge(s.body),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, row) in children.indexed) ...[
              if (i > 0) Container(height: 1, color: s.color.cardLine),
              row,
            ],
          ],
        ),
      ),
    );
  }
}

/// A row of a [LinuxCard]. With [onTap] it is a button.
class LinuxCardRow extends StatefulWidget {
  const LinuxCardRow({
    super.key,
    required this.child,
    this.end,
    this.toggled,
    this.onTap,
  });

  final Widget child;
  final Widget? end;

  /// For a row that is a switch.
  final bool? toggled;
  final VoidCallback? onTap;

  @override
  State<LinuxCardRow> createState() => _LinuxCardRowState();
}

class _LinuxCardRowState extends State<LinuxCardRow> {
  bool _keys = false;

  @override
  Widget build(BuildContext context) {
    final LinuxCardRow(:child, :end, :toggled, :onTap) = widget;
    final s = LinuxStyle.of(context);
    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: s.size.cardRow),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: LinuxSizes.cardPadding,
          vertical: LinuxSizes.stripInset,
        ),
        child: Row(
          children: [
            Expanded(child: child),
            if (end != null) ...[
              const SizedBox(width: LinuxSizes.cardRadius),
              end,
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return MergeSemantics(child: row);
    return MergeSemantics(
      child: Semantics(
        button: toggled == null,
        toggled: toggled,
        child: InkWell(
          onTap: onTap,
          onFocusChange: (has) => setState(
            () => _keys =
                has &&
                FocusManager.instance.highlightMode ==
                    FocusHighlightMode.traditional,
          ),
          hoverColor: s.color.hover,
          highlightColor: s.color.selected,
          focusColor: Colors.transparent,
          splashFactory: NoSplash.splashFactory,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration:
                linuxFrame(s, _keys, radius: LinuxSizes.cardRadius) ??
                const BoxDecoration(),
            child: row,
          ),
        ),
      ),
    );
  }
}

/// A row that is on or off.
class LinuxSwitchRow extends StatelessWidget {
  const LinuxSwitchRow({
    super.key,
    required this.label,
    required this.on,
    required this.onChanged,
  });

  final String label;
  final bool on;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => LinuxCardRow(
    toggled: on,
    onTap: () => onChanged(!on),
    end: _Switch(on: on),
    child: Text(label),
  );
}

class _Switch extends StatelessWidget {
  const _Switch({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    const high = LinuxSizes.switchHeight;
    return ExcludeSemantics(
      child: AnimatedContainer(
        duration: motionDuration(context, LinuxStyle.fade),
        width: LinuxSizes.switchWidth,
        height: high,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: on ? s.color.accentButton : s.color.pressed,
          borderRadius: BorderRadius.circular(high / 2),
          border: s.lines ? Border.all(color: s.color.text) : null,
        ),
        child: AnimatedAlign(
          duration: motionDuration(context, LinuxStyle.fade),
          alignment: on
              ? AlignmentDirectional.centerEnd
              : AlignmentDirectional.centerStart,
          child: const AspectRatio(
            aspectRatio: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 2)],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small window with a title, a line about it and a card of switches.
class LinuxChoices extends StatelessWidget {
  const LinuxChoices({
    super.key,
    required this.title,
    required this.text,
    required this.children,
  });

  final String title;
  final String text;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    return LinuxDialogCard(
      width: LinuxSizes.choices,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LinuxDialogStrip(
            // As wide as the button at the other side, so that the title is in
            // the middle.
            start: [SizedBox(width: s.size.button)],
            title: Semantics(
              header: true,
              child: Text(title, textAlign: TextAlign.center, style: s.title),
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                LinuxSizes.dialogInset,
                LinuxSizes.stripInset,
                LinuxSizes.dialogInset,
                LinuxSizes.dialogInset,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(displayText(text), style: s.second),
                  const SizedBox(height: LinuxSizes.cardPadding),
                  LinuxCard(children: children),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
