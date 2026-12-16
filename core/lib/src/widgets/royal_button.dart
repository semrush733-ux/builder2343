import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import '../app/ricons.dart';

/// Gold 3D button: it sits on a darker base and presses down into it.
class RoyalButton extends StatefulWidget {
  const RoyalButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.secondary = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final String? icon;
  final bool loading;

  /// Navy glass button instead of gold.
  final bool secondary;

  @override
  State<RoyalButton> createState() => _RoyalButtonState();
}

class _RoyalButtonState extends State<RoyalButton> {
  bool _down = false;
  static const _depth = 5.0;

  bool get _enabled => widget.onPressed != null && !widget.loading;

  @override
  Widget build(BuildContext context) {
    final fg = widget.secondary ? RoyalColors.ink : RoyalColors.navy;
    final offset = _down && _enabled ? _depth - 1 : 0.0;
    return Semantics(
      button: true,
      enabled: _enabled,
      label: widget.label,
      child: GestureDetector(
        onTapDown: _enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: () => setState(() => _down = false),
        onTapUp: _enabled
            ? (_) {
                setState(() => _down = false);
                HapticFeedback.lightImpact();
                widget.onPressed!();
              }
            : null,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 150),
          opacity: widget.onPressed == null ? 0.5 : 1,
          child: SizedBox(
            height: 58 + _depth,
            child: Stack(
              children: [
                // Base.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 58,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      color: widget.secondary ? const Color(0xFF060C2C) : const Color(0xFF8A5203),
                      boxShadow: [
                        BoxShadow(
                          color: (widget.secondary ? RoyalColors.blue : RoyalColors.gold).withValues(alpha: _down ? 0.15 : 0.35),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                  ),
                ),
                // Face.
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 70),
                  left: 0,
                  right: 0,
                  top: offset,
                  height: 58,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      gradient: widget.secondary
                          ? LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [const Color(0xFF22337A), RoyalColors.deep.withValues(alpha: 1)],
                            )
                          : const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xFFFFE89A), RoyalColors.gold, Color(0xFFF0A500)],
                            ),
                      border: Border.all(
                        color: widget.secondary ? Colors.white.withValues(alpha: 0.14) : const Color(0xFFFFF3C4),
                        width: 1,
                      ),
                    ),
                    child: Center(
                      child: widget.loading
                          ? SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(strokeWidth: 2.6, color: fg),
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (widget.icon != null) ...[
                                  RIcon(widget.icon!, color: fg, size: 22),
                                  const SizedBox(width: 10),
                                ],
                                Text(
                                  widget.label,
                                  style: TextStyle(
                                    color: fg,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                              ],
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
  }
}
