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

class _BootScreenState extends State<BootScreen> {
  late final RoyalApi _api = RoyalApi(widget.config);
  late final RoyalStore _store = RoyalStore(widget.config.appParam);
  String? _error;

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
    final wait = const Duration(milliseconds: 1100) - DateTime.now().difference(started);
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
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RoyalEmblem(size: 130, admin: widget.config.isAdmin),
                  const SizedBox(height: 18),
                  RoyalWordmark(size: 36, subtitle: widget.config.isAdmin ? 'ADMIN PANEL' : 'FAST · STABLE · ROYAL'),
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
        ),
      ),
    );
  }
}
