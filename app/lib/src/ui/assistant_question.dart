import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../assistant/approval.dart';
import '../assistant/host.dart';
import 'theme/tokens.dart';

/// Shows the question of a program outside over everything, open dialogs too.
///
/// It is not a dialog itself: whatever closes the topmost dialog, or opens one
/// more, must not reach it.
class QuestionLayer extends ConsumerStatefulWidget {
  const QuestionLayer({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<QuestionLayer> createState() => _QuestionLayerState();
}

class _QuestionLayerState extends ConsumerState<QuestionLayer> {
  late final Approvals _approvals = ref.read(approvalsProvider);
  late OpenQuestion? _open = _approvals.open;

  /// What had the keyboard before.
  FocusNode? _before;

  @override
  void initState() {
    super.initState();
    _approvals.addListener(_changed);
  }

  @override
  void dispose() {
    _approvals.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final now = _approvals.open;
    if (_open == null && now != null) {
      _before = FocusManager.instance.primaryFocus;
    }
    setState(() => _open = now);
    if (now != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_open == null && (_before?.context?.mounted ?? false)) {
        _before!.requestFocus();
      }
      _before = null;
    });
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      // Nothing behind the question may take the keyboard.
      ExcludeFocus(excluding: _open != null, child: widget.child),
      if (_open case final open?)
        Positioned.fill(
          child: BlockSemantics(
            child: _QuestionCard(
              key: ObjectKey(open),
              open: open,
              onScreen: open.onScreen,
              answer: (allow) => _approvals.answer(open, allow: allow),
            ),
          ),
        ),
    ],
  );
}

class _QuestionCard extends StatefulWidget {
  const _QuestionCard({
    super.key,
    required this.open,
    required this.onScreen,
    required this.answer,
  });
  final OpenQuestion open;
  final bool onScreen;
  final ValueChanged<bool> answer;

  @override
  State<_QuestionCard> createState() => _QuestionCardState();
}

class _QuestionCardState extends State<_QuestionCard> {
  static const _shownPaths = 10;

  final _decline = FocusNode(debugLabel: 'decline');
  final _scroll = ScrollController();

  /// Allow does nothing for a second, so that a click or a key that was on its
  /// way to something else is not taken for an answer.
  var _ready = false;
  Timer? _soon;

  @override
  void initState() {
    super.initState();
    _wait();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _decline.requestFocus();
    });
  }

  @override
  void didUpdateWidget(_QuestionCard old) {
    super.didUpdateWidget(old);
    _wait();
  }

  void _wait() {
    if (!widget.onScreen) return;
    _soon ??= Timer(
      const Duration(seconds: 1),
      () => setState(() => _ready = true),
    );
  }

  @override
  void dispose() {
    _soon?.cancel();
    _decline.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String get _who {
    final by = widget.open.question.caller;
    final name = by.name.isEmpty
        ? 'gives no name'
        : 'calls itself “${by.name}”';
    return by.cli
        ? 'A command in a terminal asks. It $name.'
        : 'An assistant asks. It $name.';
  }

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final asks = widget.open.question;
    final more = asks.paths.length - _shownPaths;
    final body = DefaultTextStyle.merge(
      style: TextStyle(color: c.text, fontSize: 13),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Airclone needs your answer',
            style: TextStyle(
              color: c.text,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: Space.x2),
          Flexible(
            child: Scrollbar(
              controller: _scroll,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: _scroll,
                padding: const EdgeInsetsDirectional.only(end: Space.x3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(_who, style: TextStyle(color: c.textMuted)),
                    const SizedBox(height: Space.x3),
                    Text(
                      _plain(asks.title),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (asks.warning.isNotEmpty) ...[
                      const SizedBox(height: Space.x1),
                      Text(
                        _plain(asks.warning),
                        style: TextStyle(color: c.error),
                      ),
                    ],
                    const SizedBox(height: Space.x3),
                    if (asks.from.isNotEmpty) ...[
                      Text('From ${_plain(asks.from)}'),
                      const SizedBox(height: Space.x1),
                    ],
                    // Before the list, whose end can be out of sight.
                    Text(
                      asks.paths.length == 1
                          ? 'In ${_plain(asks.place)}:'
                          : 'In ${_plain(asks.place)}, '
                                '${asks.paths.length} items:',
                    ),
                    if (asks.total.isNotEmpty)
                      Text(asks.total, style: TextStyle(color: c.textMuted)),
                    for (final (i, path)
                        in asks.paths.take(_shownPaths).indexed)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          start: Space.x3,
                          top: Space.x1,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(_plain(path)),
                            if (asks.about.elementAtOrNull(i) case final about?
                                when about.isNotEmpty)
                              Text(about, style: TextStyle(color: c.textMuted)),
                          ],
                        ),
                      ),
                    if (more > 0)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          start: Space.x3,
                          top: Space.x1,
                        ),
                        child: Text(
                          'and $more more',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    const SizedBox(height: Space.x3),
                    Text(
                      'Without an answer within 2 minutes nothing is done.',
                      style: TextStyle(color: c.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: Space.x3),
          OverflowBar(
            alignment: MainAxisAlignment.end,
            overflowAlignment: OverflowBarAlignment.end,
            spacing: Space.x2,
            overflowSpacing: Space.x2,
            children: [
              TextButton(
                onPressed: _ready ? () => widget.answer(true) : null,
                child: const Text('Allow once'),
              ),
              FilledButton(
                focusNode: _decline,
                onPressed: () => widget.answer(false),
                child: const Text('Decline'),
              ),
            ],
          ),
        ],
      ),
    );

    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: 'Airclone needs your answer',
      child: FocusScope(
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                widget.answer(false),
          },
          child: LayoutBuilder(
            builder: (context, room) {
              // The hidden app comes up small, with nothing but the question.
              final alone = room.maxWidth < 600;
              final inside = SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(Space.x4),
                  child: body,
                ),
              );
              if (alone) return Material(color: c.surface, child: inside);
              return ColoredBox(
                color: Colors.black54,
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 480,
                      maxHeight: room.maxHeight * .85,
                    ),
                    child: Material(
                      color: c.surfaceRaised,
                      elevation: 12,
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(Radii.md),
                        side: BorderSide(color: c.border),
                      ),
                      child: inside,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// With each sign that hides, or turns around what comes after it, as its number;
/// also the letters that are only empty.
String _plain(String text) => text.replaceAllMapped(
  RegExp(
    r'[\p{Cc}\p{Cf}\p{Zl}\p{Zp}\u034F\u115F\u1160\u17B4\u17B5\u2800\u3164\uFFA0]',
    unicode: true,
  ),
  (m) =>
      '\u27E6U+${m[0]!.runes.first.toRadixString(16).toUpperCase().padLeft(4, '0')}\u27E7',
);
