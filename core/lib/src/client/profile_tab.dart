import 'package:flutter/material.dart';

import '../api.dart';
import '../app/json.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../theme.dart';
import '../widgets/royal_button.dart';
import '../widgets/royal_emblem.dart';
import '../widgets/royal_field.dart';
import 'client_home.dart';
import '../app/ricons.dart';

/// Name, email, password, help and log out.
class ProfileTab extends StatelessWidget {
  const ProfileTab({super.key, required this.home, required this.session, required this.me, required this.reload});

  final ClientHomeState home;
  final RoyalAppSession session;
  final Json me;
  final Future<void> Function() reload;

  @override
  Widget build(BuildContext context) {
    final user = me.o('user') ?? const <String, dynamic>{};
    final support = me.o('support') ?? const <String, dynamic>{};
    return PageList(
      children: [
        Center(child: RoyalEmblem(size: 72, interactive: false)),
        const SizedBox(height: 4),
        Text(user.s('name'), textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
        Text(user.s('phone'), textAlign: TextAlign.center, style: const TextStyle(color: RoyalColors.muted)),
        const SizedBox(height: 18),
        Section(
          title: 'Your details',
          icon: RI.person,
          trailing: TextButton(
            onPressed: () => _editProfile(context, user),
            child: const Text('Edit', style: TextStyle(color: RoyalColors.goldLight, fontWeight: FontWeight.w800)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InfoRow('Name', user.s('name')),
              InfoRow('Mobile (login)', user.s('phone')),
              InfoRow('Email', user.s('email')),
              if (!user.b('email_verified') && user.s('email').isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Expanded(
                      child: Text('Your email is not confirmed yet.', style: TextStyle(color: Color(0xFFFFC9A3))),
                    ),
                    TextButton(
                      onPressed: () => runAction(context, () => session.post('me/resend-verification')),
                      child: const Text('Send link', style: TextStyle(color: RoyalColors.goldLight)),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        Section(
          title: 'Security',
          icon: RI.lock,
          child: RoyalButton(
            secondary: true,
            label: 'Change password',
            icon: RI.password,
            onPressed: () => _changePassword(context),
          ),
        ),
        Section(
          title: 'Help',
          icon: RI.supportAgent,
          child: Column(
            children: [
              if (support.s('whatsapp').isNotEmpty)
                RoyalTile(
                  leading: const IconDisc(RI.chat, color: Color(0xFF25D366)),
                  title: 'WhatsApp us',
                  onTap: () => openLink(context, support.s('whatsapp')),
                ),
              if (support.s('phone').isNotEmpty)
                RoyalTile(
                  leading: const IconDisc(RI.call, color: RoyalColors.blue),
                  title: 'Call ${support.s('phone')}',
                  onTap: () => openLink(context, 'tel:${support.s('phone')}'),
                ),
              if (support.s('email').isNotEmpty)
                RoyalTile(
                  leading: const IconDisc(RI.mail),
                  title: support.s('email'),
                  onTap: () => openLink(context, 'mailto:${support.s('email')}'),
                ),
              RoyalTile(
                leading: const IconDisc(RI.networkCheck),
                title: 'Speed test',
                onTap: () => openLink(context, me.s('speedtest_url'), inApp: true),
              ),
            ],
          ),
        ),
        Section(
          title: 'Privacy',
          icon: RI.shieldCheck,
          child: Column(
            children: [
              RoyalTile(
                leading: const IconDisc(RI.description, color: RoyalColors.teal),
                title: 'Privacy Policy',
                onTap: () => openLink(context, session.config.siteUri.resolve('account/privacy/').toString(), inApp: true),
              ),
              RoyalTile(
                leading: const IconDisc(RI.cancel, color: RoyalColors.danger),
                title: 'Delete account',
                onTap: () => _deleteAccount(context),
              ),
            ],
          ),
        ),
        RoyalButton(label: 'Log out', icon: RI.logout, secondary: true, onPressed: home.logout),
        const SizedBox(height: 14),
        Text('Royal Net app ${session.config.appVersion} · Developed by BWP Experts Limited', textAlign: TextAlign.center,
            style: const TextStyle(color: RoyalColors.muted, fontSize: 12)),
      ],
    );
  }

  Future<void> _editProfile(BuildContext context, Json user) async {
    final saved = await showFormSheet<bool>(
      context,
      title: 'Edit your details',
      builder: (ctx) => _ProfileForm(session: session, name: user.s('name'), email: user.s('email')),
    );
    if (saved == true) await reload();
  }

  Future<void> _deleteAccount(BuildContext context) async {
    final yes = await confirmAsk(
      context,
      title: 'Delete your account?',
      message: 'Your connection will be stopped and your name, mobile number, email and address will be erased. Bill records are kept without your details. This cannot be undone.',
      yes: 'Continue',
      danger: true,
    );
    if (!yes || !context.mounted) return;
    final done = await showFormSheet<bool>(context, title: 'Delete account', builder: (ctx) => _DeleteForm(session: session));
    if (done == true) await home.accountDeleted();
  }

  Future<void> _changePassword(BuildContext context) async {
    await showFormSheet<bool>(context, title: 'Change password', builder: (ctx) => _PasswordForm(session: session));
  }
}

class _ProfileForm extends StatefulWidget {
  const _ProfileForm({required this.session, required this.name, required this.email});

  final RoyalAppSession session;
  final String name;
  final String email;

  @override
  State<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends State<_ProfileForm> {
  late final _name = TextEditingController(text: widget.name);
  late final _email = TextEditingController(text: widget.email);
  Map<String, String> _errors = {};
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _errors = {};
    });
    try {
      final r = await widget.session.post('me/profile', {'name': _name.text.trim(), 'email': _email.text.trim()});
      if (!mounted) return;
      toast(context, r.s('message'));
      Navigator.of(context).pop(true);
    } on RoyalApiException catch (e) {
      if (mounted) setState(() => _errors = e.errors.isEmpty ? {'name': e.message} : e.errors);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RoyalField(controller: _name, label: 'Full name', icon: RI.badge, error: _errors['name']),
        const SizedBox(height: 12),
        RoyalField(
          controller: _email,
          label: 'Email',
          icon: RI.alternateEmail,
          keyboardType: TextInputType.emailAddress,
          error: _errors['email'],
        ),
        const SizedBox(height: 18),
        RoyalButton(label: 'Save', icon: RI.check, loading: _busy, onPressed: _save),
      ],
    );
  }
}

class _PasswordForm extends StatefulWidget {
  const _PasswordForm({required this.session});

  final RoyalAppSession session;

  @override
  State<_PasswordForm> createState() => _PasswordFormState();
}

class _PasswordFormState extends State<_PasswordForm> {
  final _current = TextEditingController();
  final _new = TextEditingController();
  Map<String, String> _errors = {};
  bool _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _errors = {};
    });
    try {
      final r = await widget.session.post('me/password', {'current_password': _current.text, 'new_password': _new.text});
      if (!mounted) return;
      toast(context, r.s('message'));
      Navigator.of(context).pop(true);
    } on RoyalApiException catch (e) {
      if (mounted) setState(() => _errors = e.errors.isEmpty ? {'new_password': e.message} : e.errors);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RoyalField(controller: _current, label: 'Current password', icon: RI.lockOpen, password: true, error: _errors['current_password']),
        const SizedBox(height: 12),
        RoyalField(
          controller: _new,
          label: 'New password (at least 6 characters)',
          icon: RI.lock,
          password: true,
          textInputAction: TextInputAction.done,
          error: _errors['new_password'],
        ),
        const SizedBox(height: 18),
        RoyalButton(label: 'Change password', icon: RI.check, loading: _busy, onPressed: _save),
      ],
    );
  }
}

class _DeleteForm extends StatefulWidget {
  const _DeleteForm({required this.session});

  final RoyalAppSession session;

  @override
  State<_DeleteForm> createState() => _DeleteFormState();
}

class _DeleteFormState extends State<_DeleteForm> {
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.session.post('me/delete-account', {'password': _password.text});
      if (mounted) Navigator.of(context).pop(true);
    } on RoyalApiException catch (e) {
      if (mounted) setState(() => _error = e.errors['password'] ?? e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Enter your password to delete your account.',
          style: TextStyle(color: RoyalColors.muted, fontSize: 14),
        ),
        const SizedBox(height: 12),
        RoyalField(
          controller: _password,
          label: 'Password',
          icon: RI.lock,
          password: true,
          textInputAction: TextInputAction.done,
          error: _error,
        ),
        const SizedBox(height: 18),
        RoyalButton(label: 'Delete my account', icon: RI.cancel, loading: _busy, onPressed: _delete),
      ],
    );
  }
}
