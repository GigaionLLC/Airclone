import 'package:flutter/widgets.dart';

/// Around everything on the home screen: while a dialog or a page is on top of
/// it, nothing in here has the keyboard.
///
/// What is behind a dialog goes on living, and may ask for the focus: a layout
/// that replaces another one, a field that appears, a list that came in. The
/// next key would then act on files nobody can see. So the focus goes straight
/// back to what is on top. The home screen remembers what asked for it, and
/// that has it as soon as nothing is on top any more.
class KeysOnTop extends StatefulWidget {
  const KeysOnTop({super.key, required this.child});
  final Widget child;

  @override
  State<KeysOnTop> createState() => _KeysOnTopState();
}

class _KeysOnTopState extends State<KeysOnTop> {
  ModalRoute<Object?>? _route;
  FocusScopeNode? _scope;

  @override
  void initState() {
    super.initState();
    FocusManager.instance
      ..addListener(_giveBack)
      ..addEarlyKeyEventHandler(_key);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    _scope = FocusScope.of(context);
  }

  @override
  void dispose() {
    FocusManager.instance
      ..removeListener(_giveBack)
      ..removeEarlyKeyEventHandler(_key);
    super.dispose();
  }

  /// The keyboard is in here, and something is on top.
  bool get _behind => _route?.isCurrent == false && (_scope?.hasFocus ?? false);

  void _giveBack() {
    if (mounted && _behind) _onTop()?.requestFocus();
  }

  /// A page that was asked for but is not on screen yet has no focus to give,
  /// and keys pressed until then are not for the files either.
  KeyEventResult _key(KeyEvent _) {
    if (!mounted || !_behind) return KeyEventResult.ignored;
    _giveBack();
    return KeyEventResult.handled;
  }

  /// The focus scope of the page on top, which knows what in it had the focus.
  FocusScopeNode? _onTop() {
    final all = _route?.navigator?.focusNode.enclosingScope?.descendants;
    // Scopes inside a page come before the one of the page itself.
    return all?.whereType<FocusScopeNode>().where((n) {
      final at = n.context;
      return at != null &&
          at.mounted &&
          (ModalRoute.of(at)?.isCurrent ?? false);
    }).lastOrNull;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
