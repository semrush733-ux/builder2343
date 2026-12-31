import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';

/// The start animation, drawn entirely in code: a fire glow grows, the flame mark ignites
/// and flickers while embers rise, "HOT" lights up and "LITE PLAYER" settles under it.
/// About two seconds, once per app start. Any key or tap skips it.
class IntroGate extends StatefulWidget {
  const IntroGate({super.key, required this.next});
  final Widget next;

  static bool _shown = false;

  @override
  State<IntroGate> createState() => _IntroGateState();
}

class _IntroGateState extends State<IntroGate> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  bool _done = IntroGate._shown;
  final FocusNode _focus = FocusNode(debugLabel: 'intro');

  @override
  void initState() {
    super.initState();
    IntroGate._shown = true;
    if (_done) return;
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) _finish();
    });
    _c.forward();
  }

  void _finish() {
    if (_done || !mounted) return;
    setState(() => _done = true);
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return widget.next;
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: (_, e) {
        if (e is KeyDownEvent) _finish();
        return KeyEventResult.handled;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _finish,
        child: Scaffold(
          backgroundColor: const Color(0xFF0C0604),
          body: AnimatedBuilder(
            animation: _c,
            builder: (_, __) {
              final t = _c.value;
              double seg(double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);
              final glow = Curves.easeOut.transform(seg(0.0, 0.5));
              final mark = Curves.easeOutBack.transform(seg(0.12, 0.55));
              final word = Curves.easeOutCubic.transform(seg(0.45, 0.80));
              final tag = Curves.easeOut.transform(seg(0.68, 1.0));
              final out = 1 - Curves.easeIn.transform(seg(0.93, 1.0));
              final flick = math.sin(t * 2 * math.pi * 5) * 0.6 + math.sin(t * 2 * math.pi * 8.3) * 0.4;
              return Opacity(
                opacity: out,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(painter: _FirePainter(glow, t)),
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Transform.scale(
                            scale: 0.35 + 0.65 * mark,
                            alignment: Alignment.bottomCenter,
                            child: Opacity(
                              opacity: mark.clamp(0.0, 1.0),
                              child: SizedBox(width: 150, height: 150, child: CustomPaint(painter: FlamePainter(flick * mark))),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Opacity(
                            opacity: word,
                            child: Transform.translate(
                              offset: Offset(0, 24 * (1 - word)),
                              child: ShaderMask(
                                blendMode: BlendMode.srcIn,
                                shaderCallback: (r) => C.fire.createShader(Rect.fromLTWH(0, 0, r.width, r.height)),
                                child: const Text('HOT',
                                    style: TextStyle(fontSize: 76, fontWeight: FontWeight.w900, letterSpacing: 6, color: Colors.white)),
                              ),
                            ),
                          ),
                          Opacity(
                            opacity: tag,
                            child: Padding(
                              padding: EdgeInsets.only(top: 4 + 10 * (1 - tag)),
                              child: const Text('LITE PLAYER',
                                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: 9, color: Color(0xFFD9A58A))),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Warm glow from the bottom and rising embers (deterministic, nothing random per frame).
class _FirePainter extends CustomPainter {
  _FirePainter(this.glow, this.t);
  final double glow;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * 0.52);
    final r = size.shortestSide * (0.55 + 0.12 * math.sin(t * 14));
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(colors: [
          C.fireMid.withValues(alpha: 0.38 * glow),
          C.fireTop.withValues(alpha: 0.16 * glow),
          C.fireTop.withValues(alpha: 0),
        ], stops: const [0.0, 0.5, 1.0]).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    // Embers: 26 sparks, each with its own column, speed and size.
    final p = Paint();
    for (var i = 0; i < 26; i++) {
      final k = (i * 0.6180339) % 1.0;
      final speed = 0.55 + 0.9 * ((i * 0.37) % 1.0);
      final life = (t * speed + k) % 1.0;
      final x = size.width * (0.5 + (k - 0.5) * 0.7) + math.sin(life * 6 + i) * 14;
      final y = size.height * (0.78 - life * 0.62);
      final a = (1 - life) * glow * 0.9;
      p.color = Color.lerp(C.fireLow, C.fireTop, life)!.withValues(alpha: a.clamp(0.0, 1.0));
      canvas.drawCircle(Offset(x, y), 1.4 + 2.4 * ((i * 0.53) % 1.0) * (1 - life), p);
    }
  }

  @override
  bool shouldRepaint(_FirePainter old) => old.t != t || old.glow != glow;
}
