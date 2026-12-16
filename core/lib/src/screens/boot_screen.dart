import 'package:flutter/material.dart';

import '../api.dart';
import '../config.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/royal_background.dart';
import '../widgets/royal_button.dart';
import '../widgets/royal_emblem.dart';
import '../widgets/royal_wordmark.dart';
import 'login_screen.dart';
import '../app/home_router.dart';
import '../app/ricons.dart';

/// First screen: opens the saved session, or shows the login screen.
class BootScreen extends StatefulWidget {
  const BootScreen({super.key, required this.config});

  final RoyalConfig config;

  @override
  State<BootScreen> createState() => _BootScreenState();
}

class _BootScreenState extends State<BootScreen> with SingleTickerProviderStateMixin {
  /// Opening animation: badge pops in, name rises, credit fades in.
  late final AnimationController _intro =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))..forward();

  late final RoyalApi _api = RoyalApi(widget.config);
  late final RoyalStore _store = RoyalStore(widget.config.appParam);
  String? _error;

  @override
  void dispose() {
    _intro.dispose();
    super.dispose();
  }

  Animation<double> _step(double from, double to, [Curve curve = Curves.easeOutCubic]) =>
      CurvedAnimation(parent: _intro, curve: Interval(from, to, curve: curve));

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    setState(() => _error = null);
    final started = DateTime.now();
    await RoyalSiteMove.load();
    await RoyalSiteMove.follow(widget.config);
    final token = await _store.readToken();
    Widget next;
    if (token == null) {
      next = LoginScreen(config: widget.config);
    } else {
      try {
        final s = await _api.session(token);
        next = royalHome(widget.config, token, name: s.name);
      } on RoyalApiException catch (e) {
        if (e.isOffline || e.code == 'server') {
          if (mounted) setState(() => _error = e.message);
          return;
        }
        await _store.clear();
        next = LoginScreen(config: widget.config);
      }
    }
    // Let the intro animation be seen for a moment.
    final wait = const Duration(milliseconds: 2600) - DateTime.now().difference(started);
    if (wait > Duration.zero) await Future<void>.delayed(wait);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 600),
        pageBuilder: (_, __, ___) => next,
        transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: RoyalBackground(
        child: SafeArea(
          child: Stack(
           children: [
            Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedBuilder(
                    animation: _intro,
                    builder: (_, child) {
                      final t = _step(0, .45, Curves.elasticOut).value;
                      final spin = (1 - _step(0, .4).value) * -0.6;
                      return Opacity(
                        opacity: _step(0, .2).value,
                        child: Transform.rotate(angle: spin, child: Transform.scale(scale: 0.3 + 0.7 * t, child: child)),
                      );
                    },
                    child: RoyalEmblem(size: 130, admin: widget.config.isAdmin),
                  ),
                  const SizedBox(height: 18),
                  AnimatedBuilder(
                    animation: _intro,
                    builder: (_, child) {
                      final t = _step(.3, .6).value;
                      return Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 24 * (1 - t)), child: child));
                    },
                    child: RoyalWordmark(size: 36, subtitle: widget.config.isAdmin ? 'ADMIN PANEL' : 'FAST · STABLE · ROYAL'),
                  ),
                  const SizedBox(height: 40),
                  if (_error == null)
                    const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.4))
                  else ...[
                    Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: RoyalColors.ink, height: 1.4)),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: 220,
                      child: RoyalButton(label: 'Try again', icon: RI.refresh, onPressed: _start),
                    ),
                  ],
                ],
              ),
            ),
          ),
            Positioned(
              left: 24,
              right: 24,
              bottom: 22,
              child: AnimatedBuilder(
                animation: _intro,
                builder: (_, child) {
                  final t = _step(.55, .9).value;
                  return Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child));
                },
                child: const _Credit(),
              ),
            ),
           ],
          ),
        ),
      ),
    );
  }
}

/// "Developed by BWP Experts Limited" at the bottom of the opening screen.
class _Credit extends StatelessWidget {
  const _Credit();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 46,
          height: 2,
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(2),
            gradient: const LinearGradient(colors: [Colors.transparent, RoyalColors.goldLight, Colors.transparent]),
          ),
        ),
        const Text(
          'DEVELOPED BY',
          style: TextStyle(color: RoyalColors.muted, fontSize: 10.5, letterSpacing: 2.4, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        ShaderMask(
          shaderCallback: (r) => const LinearGradient(
            colors: [RoyalColors.goldLight, Color(0xFFFFF1C1), RoyalColors.goldLight],
          ).createShader(r),
          child: const Text(
            'BWP Experts Limited',
            style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: .4),
          ),
        ),
      ],
    );
  }
}
