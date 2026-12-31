import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Hot Lite Player colours: deep space background, electric mint as the main accent,
/// violet and pink as the glow colours.
class C {
  static const bg = Color(0xFF06070F);
  static const panel = Color(0xFF0D0F1F);
  static const card = Color(0xFF161934);
  static const accent = Color(0xFF2FE6D0);
  static const violet = Color(0xFF7B5CFF);
  static const pink = Color(0xFFFF4FA3);
  static const text = Color(0xFFF3F5FF);
  static const dim = Color(0xFF8F94B8);
  static const danger = Color(0xFFFF6B8B);

  /// Fire colours of the logo and the start animation.
  static const fireTop = Color(0xFFFF3B1F);
  static const fireMid = Color(0xFFFF7A1A);
  static const fireLow = Color(0xFFFFC83D);
  static const fire = LinearGradient(
    begin: Alignment.bottomLeft,
    end: Alignment.topRight,
    colors: [fireLow, fireMid, fireTop],
  );

  /// The signature gradient (logo, buttons, highlights).
  static const brand = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [accent, violet, pink],
  );
}

ThemeData buildTheme() {
  final base = ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: C.accent, brightness: Brightness.dark),
  );
  return base.copyWith(
    scaffoldBackgroundColor: C.bg,
    splashFactory: NoSplash.splashFactory,
    // Soft fade between screens (cheap on weak devices, nicer than an instant cut).
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: _FadeTransitions(),
      TargetPlatform.iOS: _FadeTransitions(),
    }),
    textTheme: base.textTheme.apply(bodyColor: C.text, displayColor: C.text),
  );
}

class _FadeTransitions extends PageTransitionsBuilder {
  const _FadeTransitions();

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    return FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
      child: child,
    );
  }
}

void log(String message) => debugPrint('TELE $message');

/// Flame outline as cubic curves in a 0..1 box (start 0.5, 0.98). The icon script
/// (tools/make_icons.py) uses the same numbers, so the app and the launcher icon match.
const List<List<double>> kFlame = [
  [0.22, 0.98, 0.08, 0.76, 0.20, 0.52],
  [0.28, 0.38, 0.46, 0.30, 0.44, 0.03],
  [0.62, 0.14, 0.68, 0.30, 0.62, 0.44],
  [0.70, 0.40, 0.76, 0.34, 0.78, 0.26],
  [0.97, 0.50, 0.92, 0.84, 0.70, 0.94],
  [0.64, 0.97, 0.57, 0.98, 0.50, 0.98],
];

Path flamePath(Rect r) {
  double x(double v) => r.left + v * r.width;
  double y(double v) => r.top + v * r.height;
  final p = Path()..moveTo(x(0.5), y(0.98));
  for (final s in kFlame) {
    p.cubicTo(x(s[0]), y(s[1]), x(s[2]), y(s[3]), x(s[4]), y(s[5]));
  }
  return p..close();
}

/// A flame with a play triangle cut out of it: Hot Lite Player's mark.
class LogoMark extends StatelessWidget {
  const LogoMark({super.key, this.size = 40, this.flicker = 0});
  final double size;
  final double flicker;

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: size, height: size, child: CustomPaint(painter: FlamePainter(flicker)));
}

class FlamePainter extends CustomPainter {
  FlamePainter(this.flicker);
  final double flicker; // -1..1, small sway of the tip

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.saveLayer(rect, Paint());
    canvas.save();
    // Sway from the bottom centre.
    canvas.translate(size.width / 2, size.height);
    canvas.scale(1 - 0.02 * flicker.abs(), 1 + 0.035 * flicker);
    canvas.skew(0.04 * flicker, 0);
    canvas.translate(-size.width / 2, -size.height);
    final body = flamePath(rect);
    canvas.drawPath(
      body,
      Paint()..shader = const LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [C.fireLow, C.fireMid, C.fireTop], stops: [0.0, 0.5, 1.0]).createShader(rect),
    );
    // Hotter core.
    final core = Rect.fromLTWH(size.width * 0.27, size.height * 0.46, size.width * 0.46, size.height * 0.52);
    canvas.drawPath(flamePath(core), Paint()..color = const Color(0x55FFF3C4));
    canvas.restore();
    // The play triangle is cut out.
    final tri = Path()
      ..moveTo(size.width * 0.41, size.height * 0.52)
      ..lineTo(size.width * 0.65, size.height * 0.67)
      ..lineTo(size.width * 0.41, size.height * 0.82)
      ..close();
    canvas.drawPath(tri, Paint()..blendMode = BlendMode.clear);
    canvas.restore();
  }

  @override
  bool shouldRepaint(FlamePainter old) => old.flicker != flicker;
}

/// "HOT" in the brand gradient with "LITE PLAYER" under it.
class Logo extends StatelessWidget {
  const Logo({super.key, this.size = 34});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        LogoMark(size: size * 1.25),
        SizedBox(width: size * 0.32),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (r) => C.fire.createShader(Rect.fromLTWH(0, 0, r.width, r.height)),
              child: Text(
                'HOT',
                style: TextStyle(
                  fontSize: size,
                  height: 1.0,
                  fontWeight: FontWeight.w900,
                  letterSpacing: size * 0.04,
                  color: Colors.white,
                ),
              ),
            ),
            SizedBox(height: size * 0.08),
            Text(
              'LITE PLAYER',
              style: TextStyle(
                fontSize: size * 0.30,
                height: 1.0,
                fontWeight: FontWeight.w700,
                letterSpacing: size * 0.16,
                color: C.dim,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Look-and-feel switches read by many widgets (set from Store at start and in Settings).
class Ui {
  static bool clock24 = true;

  /// Colour themes: three glow colours each (names shown in Settings).
  static const themeNames = ['Mint', 'Gold', 'Rose', 'Ocean', 'Emerald'];
  static const _themes = <List<Color>>[
    [Color(0xFF2FE6D0), Color(0xFF7B5CFF), Color(0xFFFF4FA3)],
    [Color(0xFFFFB84F), Color(0xFFFF7A3D), Color(0xFFFF4F6D)],
    [Color(0xFFFF6FA8), Color(0xFFB05CFF), Color(0xFF5CC8FF)],
    [Color(0xFF3DA9FF), Color(0xFF2FE6D0), Color(0xFF7B5CFF)],
    [Color(0xFF3DDC84), Color(0xFF2FE6D0), Color(0xFF9BE15D)],
  ];
  static int theme = 0;
  static Color get c1 => _themes[theme][0];
  static Color get c2 => _themes[theme][1];
  static Color get c3 => _themes[theme][2];
  static void setTheme(int i) => theme = i.clamp(0, _themes.length - 1);

  /// Lite mode: fewer moving effects, for weak TV boxes.
  static bool lite = false;

  static String hm(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    if (clock24) return '${two(t.hour)}:${two(t.minute)}';
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return '$h:${two(t.minute)} ${t.hour < 12 ? 'AM' : 'PM'}';
  }
}

/// Slow drifting colour clouds behind a screen (aurora). Cheap: three blurred circles,
/// painted once per frame without any shader work.
class Aurora extends StatefulWidget {
  const Aurora({super.key, this.strength = 1.0});
  final double strength;

  @override
  State<Aurora> createState() => _AuroraState();
}

class _AuroraState extends State<Aurora> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 28), value: 0.3);

  @override
  void initState() {
    super.initState();
    if (!Ui.lite) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, __) => CustomPaint(painter: _AuroraPainter(_c.value, widget.strength), size: Size.infinite),
        ),
      ),
    );
  }
}

class _AuroraPainter extends CustomPainter {
  _AuroraPainter(this.t, this.k);
  final double t;
  final double k;

  @override
  void paint(Canvas canvas, Size s) {
    canvas.drawRect(Offset.zero & s, Paint()..color = C.bg);
    void blob(Color color, double px, double py, double rx, double ry, double phase) {
      final a = (t + phase) * 2 * math.pi;
      final c = Offset(s.width * (px + 0.08 * math.cos(a)), s.height * (py + 0.10 * math.sin(a * 1.3)));
      final r = s.shortestSide * rx;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(colors: [color.withValues(alpha: 0.34 * k), color.withValues(alpha: 0)])
              .createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }

    // Thin flowing light lines (gold and violet) across the screen.
    for (var k = 0; k < 3; k++) {
      final path = Path();
      for (var i = 0; i <= 48; i++) {
        final x = s.width * i / 48;
        final y = s.height * (0.78 + 0.07 * k) +
            math.sin(i / 48 * 2 * math.pi * (1.0 + 0.4 * k) + t * 2 * math.pi + k) * s.height * (0.05 + 0.015 * k);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = (k == 0 ? const Color(0xFFFFB84F) : Ui.c2).withValues(alpha: 0.20 * this.k),
      );
    }

    blob(Ui.c2, 0.15, 0.20, 0.85, 0, 0.0);
    blob(Ui.c1, 0.88, 0.85, 0.75, 0, 0.35);
    blob(Ui.c3, 0.78, 0.10, 0.55, 0, 0.7);
  }

  @override
  bool shouldRepaint(_AuroraPainter old) => old.t != t;
}
