/// The things to choose from on "Choose how Airclone looks".
library;

import '../state/display_name.dart';
import 'dart:math';

import 'package:flutter/material.dart';

import '../state/android_native.dart' show androidIsTelevision;
import '../state/device_form.dart';
import '../state/look_intro.dart';
import 'look_intro_preview.dart';
import 'theme/tokens.dart';

/// One choice of a group: a box with a thick border and a check mark while it is
/// selected, and a second line around it while the keyboard is on it.
class LookChoice extends StatefulWidget {
  const LookChoice({
    super.key,
    required this.selected,
    required this.onTap,
    required this.child,
    this.autofocus = false,
  });

  final bool selected;
  final bool autofocus;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<LookChoice> createState() => _LookChoiceState();
}

class _LookChoiceState extends State<LookChoice> {
  final _node = FocusNode();
  bool _focused = false;

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  /// A click takes the keyboard along, or Enter would choose another one.
  void _tap() {
    _node.requestFocus();
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final radius = BorderRadius.circular(Radii.md);
    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: widget.selected,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              // On a television that color is the ring's, and two boxes would
              // look as if they had it. The check mark tells them apart.
              color: !widget.selected
                  ? c.border
                  : androidIsTelevision
                  ? c.borderStrong
                  : c.primary,
              width: widget.selected ? 2 : 1,
            ),
          ),
          child: Material(
            color: c.surfaceRaised,
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              focusNode: _node,
              autofocus: widget.autofocus,
              onTap: _tap,
              onFocusChange: (on) => setState(() => _focused = on),
              // The line below says it, and more clearly.
              focusColor: Colors.transparent,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Radii.md - 3),
                  border: Border.all(
                    // Only for someone using keys.
                    color:
                        _focused &&
                            FocusManager.instance.highlightMode ==
                                FocusHighlightMode.traditional
                        ? c.text
                        : Colors.transparent,
                    width: 1.5,
                    strokeAlign: -3,
                  ),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Widget _check(BuildContext context, bool selected) => Icon(
  selected ? Icons.check_circle : Icons.circle_outlined,
  size: 18,
  color: selected
      ? AircloneTheme.of(context).primary
      : AircloneTheme.of(context).borderStrong,
);

/// A look: its picture, names, labels and one sentence.
class LookLayoutCard extends StatelessWidget {
  const LookLayoutCard({
    super.key,
    required this.row,
    required this.form,
    required this.selected,
    required this.onTap,
    this.labels = const [],
    this.autofocus = false,
    this.large = false,
  });

  final LookRow row;
  final DeviceForm form;
  final bool selected;
  final bool autofocus;
  final bool large;
  final List<(IconData, String)> labels;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final (:stacked, :width) = _CardRoom.of(context);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                displayName(row.name),
                style: TextStyle(
                  color: c.text,
                  fontSize: large ? 18 : 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            _check(context, selected),
          ],
        ),
        // Beside other cards an empty line keeps the sentences level.
        if (row.modelledOn != null || !stacked)
          Text(
            row.modelledOn == null ? '' : 'Like ${row.modelledOn}',
            style: TextStyle(color: c.text, fontSize: large ? 14 : 12),
          ),
        const SizedBox(height: Space.x1),
        Text(
          row.sentenceOn(form),
          style: TextStyle(color: c.textMuted, fontSize: large ? 14 : 12),
        ),
        if (labels.isNotEmpty) ...[
          const SizedBox(height: Space.x2),
          Wrap(
            spacing: Space.x1,
            runSpacing: Space.x1,
            children: [
              for (final (icon, text) in labels)
                _Label(icon, text, large: large),
            ],
          ),
        ],
      ],
    );
    final picture = lookSketchSize(form);
    final room = width - Space.x3 * 2;
    // Beside the words a third of the card, above them all of it.
    final height = stacked
        ? min(picture.aspectRatio < 1 ? 76.0 : 150.0, room * 0.36) /
              picture.aspectRatio
        : min(large ? 120.0 : 190.0, room / picture.aspectRatio);
    final drawn = ExcludeSemantics(
      child: LookPreviewPicture(
        drawing: row.drawing,
        form: form,
        skin: row.skin,
        height: height,
      ),
    );
    return LookChoice(
      selected: selected,
      autofocus: autofocus,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(Space.x3),
        child: stacked
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  drawn,
                  const SizedBox(width: Space.x3),
                  Expanded(child: words),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: drawn),
                  const SizedBox(height: Space.x3),
                  words,
                ],
              ),
      ),
    );
  }
}

/// The cards beside each other where there is room, else below each other with
/// the picture at the side.
class LookCardGrid extends StatelessWidget {
  const LookCardGrid({super.key, required this.form, required this.cards});
  final DeviceForm form;
  final List<Widget> cards;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = Space.x3;
      // Larger text needs wider cards.
      final text = MediaQuery.textScalerOf(context).scale(13) / 13;
      final least = 196 * text.clamp(1.0, 1.6);
      final fit = max(1, (box.maxWidth + gap) ~/ (least + gap));
      // Upright phones and very narrow windows: a picture above its words would
      // push the next card off the screen.
      var columns = box.maxWidth < 480 ? 1 : min(fit, cards.length);
      // Two and two rather than three and one.
      if (columns > 2 && cards.length % columns == 1) columns--;
      final width = columns == 1
          ? box.maxWidth
          : min(420.0, (box.maxWidth - gap * (columns - 1)) / columns);
      return _CardRoom(
        // A phone's picture is tall, so the words go beside it at any width.
        stacked: columns == 1 || form == DeviceForm.phone,
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: gap,
          children: [
            for (var i = 0; i < cards.length; i += columns)
              IntrinsicHeight(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: gap,
                  children: [
                    for (final card in cards.skip(i).take(columns))
                      SizedBox(width: width, child: card),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// How a card in a [LookCardGrid] is arranged, and how wide it is.
class _CardRoom extends InheritedWidget {
  const _CardRoom({
    required this.stacked,
    required this.width,
    required super.child,
  });

  /// The picture beside the words instead of above them.
  final bool stacked;
  final double width;

  static ({bool stacked, double width}) of(BuildContext context) {
    final room = context.dependOnInheritedWidgetOfExactType<_CardRoom>()!;
    return (stacked: room.stacked, width: room.width);
  }

  @override
  bool updateShouldNotify(_CardRoom old) =>
      stacked != old.stacked || width != old.width;
}

class _Label extends StatelessWidget {
  const _Label(this.icon, this.text, {required this.large});
  final IconData icon;
  final String text;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.x2, vertical: 3),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        // In the dark its fill alone hardly shows.
        border: Border.all(color: c.borderStrong),
        borderRadius: BorderRadius.circular(Radii.lg),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: c.textMuted),
          const SizedBox(width: Space.x1),
          Flexible(
            child: Text(
              text,
              style: TextStyle(color: c.text, fontSize: large ? 13 : 11),
            ),
          ),
        ],
      ),
    );
  }
}
