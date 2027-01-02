import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'start.dart' show navigatorKey;
import 'window_mode.dart';

/// Windows only. The app is drawn for a TV (about 1280 x 720 units); on a computer screen the whole
/// picture is scaled to the window, so icons, texts and posters grow and shrink with it. On top
/// sit a Back button (whenever something is open on top of the first screen) and the window
/// buttons: minimise, window / full screen, close.

/// True while a screen or a dialog is open on top of the first screen.
final ValueNotifier<bool> desktopCanPop = ValueNotifier<bool>(false);

class DesktopNavObserver extends NavigatorObserver {
  void _sync() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      desktopCanPop.value = navigatorKey.currentState?.canPop() ?? false;
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _sync();
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _sync();
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _sync();
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) => _sync();
}

/// The size the app is designed for.
const double _designW = 1280, _designH = 720;

class DesktopFrame extends StatefulWidget {
  const DesktopFrame({super.key, required this.child});
  final Widget child;

  @override
  State<DesktopFrame> createState() => _DesktopFrameState();
}

class _DesktopFrameState extends State<DesktopFrame> {
  bool _show = true; // window buttons visible
  bool _overBar = false;
  Timer? _hide;

  void _wake() {
    if (!_show) setState(() => _show = true);
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && !_overBar) setState(() => _show = false);
    });
  }

  @override
  void initState() {
    super.initState();
    _wake();
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth, h = box.maxHeight;
      if (w <= 0 || h <= 0 || !w.isFinite || !h.isFinite) return widget.child;
      final scale = math.min(w / _designW, h / _designH).clamp(0.6, 4.0).toDouble();
      final vw = w / scale, vh = h / scale;
      final mq = MediaQuery.of(context);
      return Listener(
        behavior: HitTestBehavior.translucent,
        onPointerHover: (_) => _wake(),
        onPointerMove: (_) => _wake(),
        onPointerDown: (_) => _wake(),
        child: FittedBox(
          fit: BoxFit.fill,
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: vw,
            height: vh,
            child: MediaQuery(
              data: mq.copyWith(size: Size(vw, vh)),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  widget.child,
                  // Back: always there while something is open.
                  Positioned(
                    left: 12,
                    top: 12,
                    child: ValueListenableBuilder<bool>(
                      valueListenable: desktopCanPop,
                      builder: (_, can, __) => can
                          ? _RoundButton(icon: Icons.arrow_back_rounded, label: 'Back', onTap: () => navigatorKey.currentState?.maybePop())
                          : const SizedBox.shrink(),
                    ),
                  ),
                  // Window buttons: appear when the mouse moves, gone after a few seconds.
                  Positioned(
                    right: 0,
                    top: 0,
                    child: MouseRegion(
                      onEnter: (_) {
                        _overBar = true;
                        _wake();
                      },
                      onExit: (_) => _overBar = false,
                      child: AnimatedOpacity(
                        opacity: _show ? 1 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: IgnorePointer(
                          ignoring: !_show,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(24, 12, 12, 24),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              _RoundButton(icon: Icons.remove_rounded, label: 'Minimize', onTap: WindowMode.minimize),
                              const SizedBox(width: 8),
                              _RoundButton(icon: Icons.fullscreen_rounded, label: 'Window / full screen', onTap: WindowMode.toggle),
                              const SizedBox(width: 8),
                              _RoundButton(icon: Icons.close_rounded, label: 'Close', onTap: WindowMode.close, danger: true),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _RoundButton extends StatefulWidget {
  const _RoundButton({required this.icon, required this.label, required this.onTap, this.danger = false});
  final IconData icon;
  final String label;
  final FutureOr<void> Function() onTap;
  final bool danger;

  @override
  State<_RoundButton> createState() => _RoundButtonState();
}

class _RoundButtonState extends State<_RoundButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    // Mouse only: never takes the remote-style keyboard focus.
    return ExcludeFocus(
      child: Semantics(
        label: widget.label,
        button: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onTap(),
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _hover
                    ? (widget.danger ? const Color(0xFFE5383B) : Colors.white.withValues(alpha: 0.28))
                    : Colors.black.withValues(alpha: 0.55),
                border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
              ),
              child: Icon(widget.icon, color: Colors.white, size: 26),
            ),
          ),
        ),
      ),
    );
  }
}
