import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../config.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/glass_card.dart';
import '../widgets/royal_button.dart';
import '../widgets/royal_emblem.dart';
import '../widgets/royal_field.dart';
import '../widgets/royal_wordmark.dart';
import 'auth_layout.dart';
import 'portal_screen.dart';
import 'signup_screen.dart';
import 'verify_screen.dart';

/// Royal login for customers (mobile number or email) and admins (username or email).
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.config, this.notice});

  final RoyalConfig config;

  /// Message shown above the form, e.g. after logging out.
  final String? notice;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final RoyalApi _api = RoyalApi(widget.config);
  late final RoyalStore _store = RoyalStore(widget.config.appParam);
  final _login = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _loginError;
  String? _passwordError;

  bool get _admin => widget.config.isAdmin;

  @override
  void dispose() {
    _login.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final login = _login.text.trim();
    final password = _password.text;
    setState(() {
      _error = null;
      _loginError = login.isEmpty ? (_admin ? 'Enter your username or email.' : 'Enter your mobile number or email.') : null;
      _passwordError = password.isEmpty ? 'Enter your password.' : null;
    });
    if (_loginError != null || _passwordError != null) return;

    setState(() => _busy = true);
    try {
      final s = await _api.login(login, password, device: deviceLabel(context));
      await _store.saveToken(s.token!);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => PortalScreen(config: widget.config, token: s.token!, openUrl: s.openUrl)),
        (_) => false,
      );
    } on RoyalApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'unverified') {
        Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => VerifyScreen(config: widget.config, login: login, email: '${e.extra['email'] ?? ''}'),
        ));
      } else {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgot() async {
    final url = widget.config.siteUri.resolve('wp-login.php?action=lostpassword');
    await launchUrl(url, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    return AuthLayout(
      children: [
        Center(child: RoyalEmblem(size: 104, admin: _admin)),
        const SizedBox(height: 6),
        Center(child: RoyalWordmark(size: 32, subtitle: _admin ? 'ADMIN PANEL' : 'FAST · STABLE · ROYAL')),
        const SizedBox(height: 28),
        GlassCard(
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AuthHeading(
                  _admin ? 'Admin login' : 'Welcome back',
                  _admin ? 'Manage connections, bills and payments.' : 'Log in to see your package, bills and payments.',
                ),
                const SizedBox(height: 20),
                if (widget.notice != null && _error == null) ...[
                  Text(widget.notice!, style: const TextStyle(color: RoyalColors.success)),
                  const SizedBox(height: 14),
                ],
                if (_error != null) ...[FormAlert(_error!), const SizedBox(height: 14)],
                RoyalField(
                  controller: _login,
                  label: _admin ? 'Username or email' : 'Mobile number or email',
                  hint: _admin ? null : '0300-1234567',
                  icon: _admin ? Icons.admin_panel_settings_rounded : Icons.phone_iphone_rounded,
                  keyboardType: _admin ? TextInputType.emailAddress : TextInputType.text,
                  autofillHints: const [AutofillHints.username],
                  error: _loginError,
                ),
                const SizedBox(height: 14),
                RoyalField(
                  controller: _password,
                  label: 'Password',
                  icon: Icons.lock_rounded,
                  password: true,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.password],
                  error: _passwordError,
                  onSubmitted: (_) => _submit(),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _forgot,
                    child: const Text('Forgot password?', style: TextStyle(color: RoyalColors.goldLight)),
                  ),
                ),
                const SizedBox(height: 4),
                RoyalButton(label: 'Log in', icon: Icons.login_rounded, loading: _busy, onPressed: _submit),
              ],
            ),
          ),
        ),
        if (!_admin) ...[
          const SizedBox(height: 22),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('New to Royal Net?', style: TextStyle(color: RoyalColors.muted)),
              TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => SignupScreen(config: widget.config)),
                ),
                child: const Text('Get a connection',
                    style: TextStyle(color: RoyalColors.gold, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
