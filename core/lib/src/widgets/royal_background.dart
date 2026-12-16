import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Animated royal backdrop: deep navy, soft blue and indigo glows,
/// a 3D perspective grid floor and slow rising gold sparks.
class RoyalBackground extends StatefulWidget {
  const RoyalBackground({super.key, required this.child, this.showFloor = true});

  final Widget child;
  final bool showFloor;

  @override
  State<RoyalBackground> createState() => _RoyalBackgroundState();
}

class _RoyalBackgroundState extends State<RoyalBackground> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 24))..repeat();
  late final List<_Spark> _sparks = List.generate(34, (i) => _Spark(math.Random(i * 7919)));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) => CustomPaint(
              painter: _BackdropPainter(reduce ? 0.0 : _c.value, _sparks, widget.showFloor),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _Spark {
  _Spark(math.Random r)
      : x = r.nextDouble(),
        y = r.nextDouble(),
        size = 0.6 + r.nextDouble() * 1.8,
        speed = 0.3 + r.nextDouble() * 0.9,
        phase = r.nextDouble() * math.pi * 2;

  final double x, y, size, speed, phase;
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.t, this.sparks, this.floor);

  final double t;
  final List<_Spark> sparks;
  final bool floor;

  @override
  void paint(Canvas canvas, Size s) {
    final rect = Offset.zero & s;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF0B1A52), RoyalColors.navy, RoyalColors.night],
          stops: [0, 0.45, 1],
        ).createShader(rect),
    );

    final wave = math.sin(t * math.pi * 2);
    void glow(Offset c, double r, Color color) {
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)])
              .createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }

    glow(Offset(s.width * (0.15 + 0.05 * wave), s.height * 0.12), s.width * 0.75,
        RoyalColors.blue.withValues(alpha: 0.38));
    glow(Offset(s.width * (0.95 - 0.05 * wave), s.height * 0.55), s.width * 0.7,
        RoyalColors.indigo.withValues(alpha: 0.45));
    glow(Offset(s.width * 0.5, s.height * 0.32), s.width * 0.45, RoyalColors.gold.withValues(alpha: 0.07));

    if (floor) _floor(canvas, s);

    final p = Paint();
    for (final sp in sparks) {
      final y = (sp.y - t * sp.speed * 2) % 1.0;
      final twinkle = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t * math.pi * 16 * sp.speed + sp.phase));
      final c = Offset(sp.x * s.width + math.sin(t * math.pi * 4 + sp.phase) * 8, y * s.height);
      p.color = RoyalColors.gold.withValues(alpha: 0.55 * twinkle * (1 - y * 0.6));
      canvas.drawCircle(c, sp.size, p);
    }
  }

  /// Perspective grid that scrolls slowly toward the viewer.
  void _floor(Canvas canvas, Size s) {
    final horizon = s.height * 0.70;
    final vanish = Offset(s.width / 2, horizon - s.height * 0.10);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final floorRect = Rect.fromLTRB(0, horizon, s.width, s.height);
    canvas.save();
    canvas.clipRect(floorRect);
    for (var i = -10; i <= 10; i++) {
      final bottom = Offset(s.width / 2 + i * s.width * 0.16, s.height);
      line.color = RoyalColors.blue.withValues(alpha: 0.16);
      canvas.drawLine(Offset.lerp(vanish, bottom, 0.0)!, bottom, line);
    }
    for (var i = 0; i < 14; i++) {
      final f = ((i + (t * 14 * 6) % 1.0) / 14);
      final y = horizon + (s.height - horizon) * f * f;
      line.color = RoyalColors.gold.withValues(alpha: 0.05 + 0.18 * f);
      canvas.drawLine(Offset(0, y), Offset(s.width, y), line);
    }
    canvas.restore();
    canvas.drawRect(
      Rect.fromLTRB(0, horizon - 1, s.width, horizon + s.height * 0.12),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [RoyalColors.navy.withValues(alpha: 1), RoyalColors.navy.withValues(alpha: 0)],
        ).createShader(Rect.fromLTRB(0, horizon - 1, s.width, horizon + s.height * 0.12)),
    );
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => old.t != t;
}
