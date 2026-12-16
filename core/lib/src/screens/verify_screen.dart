import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../config.dart';
import '../theme.dart';
import '../widgets/glass_card.dart';
import '../widgets/royal_button.dart';
import '../widgets/royal_emblem.dart';
import 'auth_layout.dart';
import 'login_screen.dart';

/// "Check your email" after sign up, with a resend button.
class VerifyScreen extends StatefulWidget {
  const VerifyScreen({
    super.key,
    required this.config,
    required this.login,
    required this.email,
    this.justSignedUp = false,
  });

  final RoyalConfig config;

  /// Mobile number or email, used to resend the link.
  final String login;

  /// Masked email, like a****@gmail.com.
  final String email;
  final bool justSignedUp;

  @override
  State<VerifyScreen> createState() => _VerifyScreenState();
}

class _VerifyScreenState extends State<VerifyScreen> {
  late final RoyalApi _api = RoyalApi(widget.config);
  int _wait = 0;
  Timer? _timer;
  bool _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    if (widget.justSignedUp) _cooldown();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _cooldown() {
    _timer?.cancel();
    setState(() => _wait = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _wait--);
      if (_wait <= 0) t.cancel();
    });
  }

  Future<void> _resend() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final m = await _api.resend(widget.login);
      if (mounted) setState(() => _message = m);
      _cooldown();
    } on RoyalApiException catch (e) {
      if (mounted) setState(() => _message = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toLogin() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => LoginScreen(
          config: widget.config,
          notice: widget.justSignedUp ? 'After opening the email link, log in here.' : null,
        ),
      ),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final email = widget.email.isEmpty ? 'your email' : widget.email;
    return AuthLayout(
      onBack: Navigator.of(context).canPop() ? () => Navigator.of(context).pop() : null,
      children: [
        const Center(child: RoyalEmblem(size: 96)),
        const SizedBox(height: 10),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 64,
                height: 64,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RoyalColors.goldGradient,
                  boxShadow: [BoxShadow(color: RoyalColors.gold.withValues(alpha: 0.4), blurRadius: 24, offset: const Offset(0, 10))],
                ),
                child: const Icon(Icons.mark_email_unread_rounded, color: RoyalColors.navy, size: 32),
              ),
              const SizedBox(height: 18),
              AuthHeading(
                widget.justSignedUp ? 'Check your email' : 'Activate your account',
                'We sent an activation link to $email. Open it to activate your account and send your connection request to our team. The link works for 48 hours.',
              ),
              const SizedBox(height: 18),
              if (_message != null) ...[
                Text(_message!, style: const TextStyle(color: RoyalColors.success, height: 1.35)),
                const SizedBox(height: 14),
              ],
              RoyalButton(label: 'I have activated it – Log in', icon: Icons.login_rounded, onPressed: _toLogin),
              const SizedBox(height: 12),
              RoyalButton(
                secondary: true,
                label: _wait > 0 ? 'Send again in $_wait s' : 'Send the link again',
                icon: Icons.forward_to_inbox_rounded,
                loading: _busy,
                onPressed: _wait > 0 ? null : _resend,
              ),
              const SizedBox(height: 12),
              const Text(
                'Not in your inbox? Check the Spam or Promotions folder.',
                textAlign: TextAlign.center,
                style: TextStyle(color: RoyalColors.muted, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
