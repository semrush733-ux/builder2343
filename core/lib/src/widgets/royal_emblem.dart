import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// The Royal Net crown-and-signal badge as a 3D object.
/// It sways gently, and the user can tilt it with a finger.
class RoyalEmblem extends StatefulWidget {
  const RoyalEmblem({super.key, this.size = 120, this.admin = false, this.interactive = true});

  final double size;

  /// Admin app: gold badge with a navy crown.
  final bool admin;
  final bool interactive;

  @override
  State<RoyalEmblem> createState() => _RoyalEmblemState();
}

class _RoyalEmblemState extends State<RoyalEmblem> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 7))..repeat();
  Offset _drag = Offset.zero;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final s = widget.size;
    Widget body = AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final a = reduce ? 0.0 : _c.value * math.pi * 2;
        final rx = 0.22 * math.sin(a) + _drag.dy;
        final ry = 0.45 * math.sin(a * 0.5 + 0.6) + _drag.dx;
        final lift = reduce ? 0.0 : 6 * math.sin(a);
        return SizedBox(
          width: s * 1.5,
          height: s * 1.5,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Floor shadow.
              Positioned(
                bottom: s * 0.04,
                child: Container(
                  width: s * (0.95 - lift / 120),
                  height: s * 0.16,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.all(Radius.elliptical(s, s * 0.16)),
                    gradient: RadialGradient(colors: [
                      (widget.admin ? RoyalColors.gold : RoyalColors.blue).withValues(alpha: 0.45),
                      Colors.transparent,
                    ]),
                  ),
                ),
              ),
              Transform.translate(
                offset: Offset(0, -lift - s * 0.06),
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0016)
                    ..rotateX(rx)
                    ..rotateY(ry),
                  child: CustomPaint(
                    size: Size.square(s),
                    painter: _EmblemPainter(admin: widget.admin, tiltX: ry, tiltY: rx),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
    if (widget.interactive) {
      body = GestureDetector(
        onPanUpdate: (d) => setState(() {
          _drag = Offset(
            (_drag.dx + d.delta.dx / 120).clamp(-0.7, 0.7).toDouble(),
            (_drag.dy - d.delta.dy / 120).clamp(-0.5, 0.5).toDouble(),
          );
        }),
        onPanEnd: (_) => setState(() => _drag = Offset.zero),
        child: body,
      );
    }
    return Semantics(label: 'Royal Net', image: true, child: body);
  }
}

/// Draws the badge in the 48×48 design grid of the website logo,
/// with extruded sides so it reads as a solid object.
class _EmblemPainter extends CustomPainter {
  _EmblemPainter({required this.admin, required this.tiltX, required this.tiltY});

  final bool admin;
  final double tiltX, tiltY;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 48;
    canvas.scale(k);
    final badge = RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 48, 48), const Radius.circular(14));

    // Extrusion: stacked layers behind the face, shifted against the tilt.
    final dir = Offset(-tiltX * 5, tiltY * 5 + 2.4);
    const depth = 7;
    for (var i = depth; i >= 1; i--) {
      final f = i / depth;
      canvas.drawRRect(
        badge.shift(dir * f),
        Paint()
          ..color = Color.lerp(
            admin ? const Color(0xFF7C4A03) : const Color(0xFF1E1B6B),
            admin ? RoyalColors.goldDeep : const Color(0xFF2A2894),
            1 - f,
          )!,
      );
    }

    // Face.
    canvas.drawRRect(
      badge,
      Paint()
        ..shader = (admin
                ? const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [RoyalColors.goldLight, RoyalColors.gold, RoyalColors.goldDeep],
                  )
                : RoyalColors.badgeGradient)
            .createShader(const Rect.fromLTWH(0, 0, 48, 48)),
    );

    // Moving sheen.
    final sheenX = 24 + tiltX * 30;
    canvas.save();
    canvas.clipRRect(badge);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 48, 48),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(-1 + sheenX / 48, -1),
          end: Alignment(sheenX / 48, 1),
          colors: [Colors.white.withValues(alpha: 0.0), Colors.white.withValues(alpha: 0.28), Colors.white.withValues(alpha: 0.0)],
        ).createShader(const Rect.fromLTWH(0, 0, 48, 48)),
    );
    canvas.restore();

    // Rim light.
    canvas.drawRRect(
      badge.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: 0.35),
    );

    final crownColor = admin ? RoyalColors.navy : RoyalColors.gold;
    final signalColor = admin ? RoyalColors.navy : Colors.white;

    // Crown with a small raised edge.
    final crown = Path()
      ..moveTo(15.5, 13.5)
      ..lineTo(19.1, 16.6)
      ..lineTo(24, 11)
      ..lineTo(28.9, 16.6)
      ..lineTo(32.5, 13.5)
      ..lineTo(30.8, 22.5)
      ..lineTo(17.2, 22.5)
      ..close();
    canvas.drawPath(crown.shift(const Offset(0, 1.1)), Paint()..color = Colors.black.withValues(alpha: 0.28));
    canvas.drawPath(
      crown,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: admin
              ? const [Color(0xFF1B2A6B), RoyalColors.navy]
              : const [RoyalColors.goldLight, RoyalColors.gold, RoyalColors.goldDeep],
        ).createShader(const Rect.fromLTWH(15, 11, 18, 12)),
    );
    for (final p in const [Offset(15.5, 13.5), Offset(24, 11), Offset(32.5, 13.5)]) {
      canvas.drawCircle(p, 1.3, Paint()..color = crownColor);
    }

    // Signal arcs.
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    final big = Path()
      ..moveTo(13.5, 31)
      ..arcToPoint(const Offset(34.5, 31), radius: const Radius.circular(14.5));
    final small = Path()
      ..moveTo(18.2, 35.2)
      ..arcToPoint(const Offset(29.8, 35.2), radius: const Radius.circular(8));
    for (final path in [big, small]) {
      canvas.drawPath(path.shift(const Offset(0, 1)), stroke..color = Colors.black.withValues(alpha: 0.25));
      canvas.drawPath(path, stroke..color = signalColor);
    }
    canvas.drawCircle(const Offset(24, 40.6), 2.3, Paint()..color = Colors.black.withValues(alpha: 0.25));
    canvas.drawCircle(const Offset(24, 39.6), 2.3, Paint()..color = signalColor);
  }

  @override
  bool shouldRepaint(_EmblemPainter old) => old.tiltX != tiltX || old.tiltY != tiltY || old.admin != admin;
}
