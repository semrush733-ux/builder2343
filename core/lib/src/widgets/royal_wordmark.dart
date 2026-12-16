import 'package:flutter/material.dart';

import '../config.dart';
import '../theme.dart';

/// "ROYAL NET" in extruded gold letters.
class RoyalWordmark extends StatelessWidget {
  const RoyalWordmark({super.key, this.size = 34, this.subtitle});

  final double size;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w900,
      letterSpacing: size * 0.16,
      height: 1,
    );
    final text = RoyalConfig.brand.toUpperCase();
    return Semantics(
      header: true,
      label: RoyalConfig.brand,
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              children: [
                // Extruded sides.
                for (var i = 6; i >= 1; i--)
                  Transform.translate(
                    offset: Offset(0, i * size * 0.035),
                    child: Text(
                      text,
                      style: style.copyWith(
                        color: Color.lerp(const Color(0xFF5B3A02), RoyalColors.goldDeep, 1 - i / 6),
                        shadows: i == 6
                            ? [Shadow(color: Colors.black.withValues(alpha: 0.6), blurRadius: size * 0.5, offset: Offset(0, size * 0.25))]
                            : null,
                      ),
                    ),
                  ),
                // Face.
                ShaderMask(
                  blendMode: BlendMode.srcIn,
                  shaderCallback: (r) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFFFFF7D6), RoyalColors.goldLight, RoyalColors.gold, Color(0xFFE19A0B)],
                    stops: [0, 0.3, 0.62, 1],
                  ).createShader(r),
                  child: Text(text, style: style.copyWith(color: Colors.white)),
                ),
              ],
            ),
            if (subtitle != null) ...[
              SizedBox(height: size * 0.5),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: RoyalColors.muted,
                  fontSize: size * 0.4,
                  letterSpacing: size * 0.06,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
