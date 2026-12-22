import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/title_bar.dart';
import 'explorer/explorer_form.dart';
import 'explorer/explorer_style.dart';

/// What is open over the home screen, for [WindowButtons], which is above the
/// Navigator and cannot ask it.
class OpenRoutes extends NavigatorObserver with ChangeNotifier {
  final _open = <Route<Object?>>[];

  Route<Object?>? get top => _open.lastOrNull;

  /// How dark the open dialogs make what is below them.
  Color over(Color color) => _open.fold(color, (under, route) {
    final scrim = route is ModalRoute ? route.barrierColor : null;
    return scrim == null ? under : Color.alphaBlend(scrim, under);
  });

  bool _gone = false;

  /// After the frame, because the Navigator reports its first route while it is
  /// being built.
  void _changed() => SchedulerBinding.instance.addPostFrameCallback((_) {
    if (!_gone) notifyListeners();
  });

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _open.add(route);
    _changed();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      didRemove(route, previousRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _open.remove(route);
    _changed();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final at = oldRoute == null ? -1 : _open.indexOf(oldRoute);
    if (at >= 0) _open.removeAt(at);
    if (newRoute != null) _open.insert(at < 0 ? _open.length : at, newRoute);
    _changed();
  }
}

/// Minimize, maximize and close, while the title bar is ours ([titleBarProvider]).
///
/// They are above the Navigator, [child], so that no dialog or page can cover
/// them: a window must always be able to get out of the way. Everything in
/// [child] sees the height of the bar as `MediaQuery` padding and keeps out of
/// it, except the tabs, which belong in it.
class WindowButtons extends ConsumerStatefulWidget {
  const WindowButtons({super.key, required this.routes, required this.child});
  final OpenRoutes routes;
  final Widget child;

  static const double buttonWidth = 46;
  static const double width = 3 * buttonWidth;

  /// As high as the tabs, which this layout only has at mouse size here.
  static double height(BuildContext context) =>
      explorerHeight(context, ExplorerSizing.mouse.tabStrip);

  /// Black or white, whichever is easier to read on [behind]: an open dialog can
  /// make the bar of the light theme anything from gray to black.
  @visibleForTesting
  static Color inkOn(Color behind) =>
      behind.computeLuminance() > .179 ? Colors.black : Colors.white;

  @override
  ConsumerState<WindowButtons> createState() => _WindowButtonsState();
}

class _WindowButtonsState extends ConsumerState<WindowButtons> {
  final _maximize = GlobalKey(debugLabel: 'maximize');
  late final TitleBar _bar = ref.read(titleBarProvider.notifier);

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback(_report);
  }

  /// Runs after every frame, because the rectangles can move without this being
  /// rebuilt. It asks for no frame itself.
  void _report(Duration _) {
    if (!mounted) return;
    if (ref.read(titleBarProvider).shown) {
      final drag = _box(_bar.dragArea);
      final free = drag != null && _isFree(drag);
      _bar.setRegions(
        drag: free ? _physical(drag) : Rect.zero,
        maximize: _physical(_box(_maximize)),
      );
    }
    SchedulerBinding.instance.addPostFrameCallback(_report);
  }

  static RenderBox? _box(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize && !box.size.isEmpty
        ? box
        : null;
  }

  RenderView get _view => RendererBinding.instance.renderViews.firstWhere(
    (v) => v.flutterView.viewId == View.of(context).viewId,
  );

  /// With the ratio the window was laid out with: the Interface size counts,
  /// not only the scaling of the monitor.
  Rect _physical(RenderBox? box) {
    if (box == null) return Rect.zero;
    final r = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    final ratio = _view.configuration.devicePixelRatio;
    return Rect.fromLTRB(
      r.left * ratio,
      r.top * ratio,
      r.right * ratio,
      r.bottom * ratio,
    );
  }

  /// Whether [area] may take the pointer away from Flutter: not when a menu or
  /// a page is over it, whose clicks would go to Windows. A window with a
  /// dialog can still be moved, so the shade around the dialog does not count.
  bool _isFree(RenderBox area) {
    final route = widget.routes.top;
    final dialog =
        route is ModalRoute<Object?> && (route.barrierColor?.a ?? 0) > 0
        ? route.subtreeContext?.findRenderObject()
        : null;
    final id = View.of(context).viewId;
    final size = area.size;
    return [
      Offset(1, size.height / 2),
      size.center(Offset.zero),
      Offset(size.width - 1, size.height / 2),
    ].every((at) {
      final hits = HitTestResult();
      RendererBinding.instance.hitTestInView(hits, area.localToGlobal(at), id);
      // The first is the topmost. Being hit at all is not enough: a menu lets a
      // click through to what is below it.
      RenderObject? o = hits.path
          .map((e) => e.target)
          .whereType<RenderObject>()
          .firstOrNull;
      for (; o != null; o = o.parent) {
        if (identical(o, area)) return true;
        if (identical(o, dialog)) return false;
      }
      return dialog != null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(titleBarSupportedProvider)) return widget.child;
    final bar = ref.watch(titleBarProvider);
    final height = WindowButtons.height(context);
    final data = MediaQuery.of(context);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        MediaQuery(
          data: bar.shown
              ? data.copyWith(
                  padding: data.padding.copyWith(top: height),
                  viewPadding: data.viewPadding.copyWith(top: height),
                )
              : data,
          child: widget.child,
        ),
        if (bar.shown)
          PositionedDirectional(
            top: 0,
            end: 0,
            height: height,
            child: ListenableBuilder(
              listenable: widget.routes,
              builder: (context, _) => _buttons(context, bar),
            ),
          ),
      ],
    );
  }

  Widget _buttons(BuildContext context, TitleBarState bar) {
    final behind = widget.routes.over(ExplorerStyle.of(context).strip);
    final ink = WindowButtons.inkOn(behind);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _WindowButton(
          glyph: '\uE921',
          label: 'Minimize',
          ink: ink,
          active: bar.active,
          onTap: _bar.minimize,
        ),
        _WindowButton(
          key: _maximize,
          glyph: bar.maximized ? '\uE923' : '\uE922',
          label: bar.maximized ? 'Restore' : 'Maximize',
          ink: ink,
          active: bar.active,
          press: bar.maximize,
          onTap: _bar.toggleMaximize,
        ),
        _WindowButton(
          glyph: '\uE8BB',
          label: 'Close',
          ink: ink,
          active: bar.active,
          closes: true,
          onTap: _bar.close,
        ),
      ],
    );
  }
}

class _WindowButton extends StatefulWidget {
  const _WindowButton({
    super.key,
    required this.glyph,
    required this.label,
    required this.ink,
    required this.active,
    required this.onTap,
    this.press,
    this.closes = false,
  });

  /// In Windows' own icon font, which this only ever runs beside.
  final String glyph;
  final String label;
  final Color ink;
  final bool active;
  final VoidCallback onTap;

  /// Set where Windows has the pointer. [onTap] is then for screen readers.
  final TitleBarPress? press;
  final bool closes;

  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> {
  bool _hover = false;
  bool _down = false;

  /// The red of Windows' own close button, the same in every theme.
  static const _red = Color(0xFFC42B1C);

  @override
  Widget build(BuildContext context) {
    final press =
        widget.press ??
        (_down
            ? TitleBarPress.pressed
            : _hover
            ? TitleBarPress.hover
            : TitleBarPress.none);
    final lit = press != TitleBarPress.none;
    final down = press == TitleBarPress.pressed;
    final red = widget.closes && lit;
    return Semantics(
      container: true,
      button: true,
      label: widget.label,
      onTap: widget.onTap,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = _down = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapDown: (_) => setState(() => _down = true),
          onTapUp: (_) => setState(() => _down = false),
          onTapCancel: () => setState(() => _down = false),
          onTap: widget.onTap,
          child: Container(
            width: WindowButtons.buttonWidth,
            alignment: Alignment.center,
            color: red
                ? _red.withValues(alpha: down ? .9 : 1)
                : widget.ink.withValues(
                    alpha: down
                        ? .06
                        : lit
                        ? .09
                        : 0,
                  ),
            child: ExcludeSemantics(
              child: Text(
                widget.glyph,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  inherit: false,
                  // Windows 11, then Windows 10.
                  fontFamily: 'Segoe Fluent Icons',
                  fontFamilyFallback: const ['Segoe MDL2 Assets'],
                  fontSize: 10,
                  color: red
                      ? Colors.white
                      : widget.ink.withValues(alpha: widget.active ? 1 : .45),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
