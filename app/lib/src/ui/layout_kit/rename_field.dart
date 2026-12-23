import 'dart:math' as math;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/tokens.dart';
import 'back.dart';
import 'touch.dart';

/// Edits the name of [file] in place. Enter or losing focus commits, Escape
/// or the Back of the system cancels. After Enter, a name that cannot be used keeps the editor open with
/// the reason below it. Centered fields wrap to two lines, as under an icon.
class KitRenameField extends StatefulWidget {
  const KitRenameField({
    super.key,
    required this.file,
    this.text,
    required this.problemWith,
    required this.onDone,
    required this.onRefused,
    this.textAlign = TextAlign.start,
    this.tall = false,
    this.fontSize = 12,
    this.lineHeight = 14.5,
    this.radius = 1,
    this.frame,
  });
  final RcloneFile file;

  /// What to edit, when the end of the name is not shown; see `shownName`. All
  /// that is said of a name is then said of this part.
  final String? text;

  /// Why a name cannot be used, or null.
  final String? Function(String name) problemWith;

  /// The new name, or null when nothing should change. Called once.
  final void Function(String? name) onDone;

  /// The editor was left with a name that cannot be used, and has closed.
  final void Function(String problem) onRefused;
  final TextAlign textAlign;

  /// High enough to put the cursor somewhere with a finger.
  final bool tall;

  /// Those of the name it stands in for.
  final double fontSize;
  final double lineHeight;
  final double radius;

  /// Around the box; null is the accent of the app.
  final Color? frame;

  @override
  State<KitRenameField> createState() => _RenameFieldState();
}

class _RenameFieldState extends State<KitRenameField> {
  late final TextEditingController _text;
  final _focus = FocusNode();
  final _balloon = OverlayPortalController();
  String? _message;
  bool _done = false;
  late final String _before = widget.text ?? widget.file.name;

  @override
  void initState() {
    super.initState();
    final name = _before;
    final dot = widget.file.isDir || widget.text != null
        ? -1
        : name.lastIndexOf('.');
    _text = TextEditingController.fromValue(
      TextEditingValue(
        text: name,
        selection: TextSelection(
          baseOffset: 0,
          extentOffset: dot > 0 ? dot : name.length,
        ),
      ),
    );
    _focus.addListener(_focusChanged);
    KitFloats.instance.add(_cancel);
  }

  @override
  void dispose() {
    KitFloats.instance.remove(_cancel);
    _focus.removeListener(_focusChanged);
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _focusChanged() {
    if (!_focus.hasFocus) _commit(left: true);
  }

  /// A refused name keeps the box open, unless the user has [left] it: then the
  /// old name stays, so the box never pulls the keyboard back.
  void _commit({bool left = false}) {
    if (_done) return;
    // Committing rebuilds the list, which can take the focus away and land here
    // again.
    _done = true;
    // Spaces around a name are cut off, but only from one that was typed.
    final name = _text.text == _before ? _before : _text.text.trim();
    final message = name.isEmpty ? null : widget.problemWith(name);
    if (message == null) return widget.onDone(name.isEmpty ? null : name);
    if (left || !mounted) {
      widget.onDone(null);
      return widget.onRefused(message);
    }
    _done = false;
    setState(() => _message = message);
    _balloon.show();
    _focus.requestFocus();
  }

  void _cancel() {
    if (_done) return;
    _done = true;
    widget.onDone(null);
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    final k = e.logicalKey;
    final enter =
        k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter;
    final commit = enter || k == LogicalKeyboardKey.tab;
    // While an input method is composing, Enter and Escape belong to it.
    if ((commit || k == LogicalKeyboardKey.escape) &&
        !_text.value.isComposingRangeValid) {
      if (e is KeyDownEvent) commit ? _commit() : _cancel();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final wraps = widget.textAlign == TextAlign.center;
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _balloon,
      overlayChildBuilder: (context, at) => _MessageBalloon(
        message: _message ?? '',
        near: MatrixUtils.transformRect(
          at.childPaintTransform,
          Offset.zero & at.childSize,
        ),
      ),
      child: Focus(
        // Typing must not reach the file view, where Delete and letters act on
        // files.
        onKeyEvent: (_, _) => KeyEventResult.skipRemainingHandlers,
        canRequestFocus: false,
        skipTraversal: true,
        // Nearer than the file view's own keys, so arrows edit the text.
        child: DefaultTextEditingShortcuts(
          child: Focus(
            onKeyEvent: _key,
            canRequestFocus: false,
            skipTraversal: true,
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                color: c.surfaceRaised,
                borderRadius: BorderRadius.circular(widget.radius),
                // Outside, so the text keeps the full height of the name.
                border: Border.all(
                  color: _message == null ? widget.frame ?? c.primary : c.error,
                  strokeAlign: BorderSide.strokeAlignOutside,
                ),
              ),
              child: TextField(
                controller: _text,
                focusNode: _focus,
                autofocus: true,
                selectAllOnFocus: false,
                minLines: 1,
                maxLines: wraps ? 2 : 1,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  FilteringTextInputFormatter.singleLineFormatter,
                ],
                textAlign: widget.textAlign,
                style: TextStyle(
                  fontSize: widget.fontSize,
                  letterSpacing: 0,
                  height: widget.lineHeight / widget.fontSize,
                  color: c.text,
                ),
                cursorColor: c.text,
                cursorWidth: 1,
                decoration:
                    InputDecoration.collapsed(
                      hintText: null,
                      hoverColor: Colors.transparent,
                    ).copyWith(
                      // Whole pixels: one line is 15 or 18 high.
                      contentPadding: wraps
                          ? const EdgeInsets.fromLTRB(3, 0, 3, .5)
                          : EdgeInsets.symmetric(
                              horizontal: 3,
                              vertical: widget.tall ? 11.75 : 1.75,
                            ),
                    ),
                onChanged: (_) {
                  if (_message == null) return;
                  setState(() => _message = null);
                  _balloon.hide();
                },
                onEditingComplete: () => _commit(),
                // A finger may only be about to scroll. The files see to it.
                onTapOutside: (e) =>
                    touchesScreen(e.kind) ? null : _focus.unfocus(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The reason a name was refused, under the editor or above it near the bottom
/// of the window.
class _MessageBalloon extends StatelessWidget {
  const _MessageBalloon({required this.message, required this.near});
  final String message;
  final Rect near;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return IgnorePointer(
      child: CustomSingleChildLayout(
        delegate: _BalloonLayout(near),
        child: Semantics(
          liveRegion: true,
          child: Material(
            color: c.surfaceRaised,
            elevation: 6,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.sm),
              side: BorderSide(color: c.border),
            ),
            child: Padding(
              padding: const EdgeInsets.all(Space.x2),
              child: Text(
                message,
                style: TextStyle(fontSize: 12, color: c.error),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BalloonLayout extends SingleChildLayoutDelegate {
  const _BalloonLayout(this.near);
  final Rect near;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints box) =>
      BoxConstraints(maxWidth: math.min(300, math.max(0, box.maxWidth - 16)));

  @override
  Offset getPositionForChild(Size size, Size child) {
    final below = near.bottom + 4;
    return Offset(
      near.left.clamp(8, math.max(8, size.width - child.width - 8)),
      below + child.height > size.height ? near.top - child.height - 4 : below,
    );
  }

  @override
  bool shouldRelayout(_BalloonLayout old) => old.near != near;
}
