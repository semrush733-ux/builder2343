import 'package:flutter/material.dart';

import '../api.dart';
import '../config.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/glass_card.dart';
import '../widgets/package_carousel.dart';
import '../widgets/royal_button.dart';
import '../widgets/royal_emblem.dart';
import '../widgets/royal_field.dart';
import '../widgets/royal_wordmark.dart';
import 'auth_layout.dart';
import 'portal_screen.dart';
import 'verify_screen.dart';

/// Sign up and request a connection, with the same rules as the website.
class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key, required this.config});

  final RoyalConfig config;

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  late final RoyalApi _api = RoyalApi(widget.config);
  late final RoyalStore _store = RoyalStore(widget.config.appParam);

  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _areaText = TextEditingController();
  final _address = TextEditingController();
  final _note = TextEditingController();

  RoyalSiteInfo? _info;
  String? _loadError;
  String? _area;
  int? _packageId;
  bool _busy = false;
  String? _formError;
  Map<String, String> _errors = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _password, _areaText, _address, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final info = await _api.siteInfo();
      if (mounted) setState(() => _info = info);
    } on RoyalApiException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final info = _info!;
    final area = info.areas.isEmpty ? _areaText.text.trim() : (_area ?? '');
    setState(() {
      _busy = true;
      _formError = null;
      _errors = {};
    });
    try {
      final s = await _api.signup({
        'name': _name.text.trim(),
        'phone': _phone.text.trim(),
        'email': _email.text.trim(),
        'password': _password.text,
        'area': area,
        'address': _address.text.trim(),
        'note': _note.text.trim(),
        'package_id': _packageId ?? 0,
      }, device: deviceLabel(context));
      if (!mounted) return;
      if (s.status == 'verify') {
        Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
          builder: (_) => VerifyScreen(config: widget.config, login: _phone.text.trim(), email: s.email, justSignedUp: true),
        ));
        return;
      }
      await _store.saveToken(s.token!);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => PortalScreen(config: widget.config, token: s.token!, openUrl: s.openUrl)),
        (_) => false,
      );
    } on RoyalApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errors = e.errors;
        _formError = e.errors.isEmpty || e.errors.containsKey('form')
            ? e.message
            : 'Please check the highlighted fields.';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _section(String title, IconData icon) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 12),
        child: Row(
          children: [
            Icon(icon, color: RoyalColors.gold, size: 20),
            const SizedBox(width: 8),
            Text(title,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16, letterSpacing: 0.3)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final info = _info;
    return AuthLayout(
      onBack: () => Navigator.of(context).maybePop(),
      children: [
        const Center(child: RoyalEmblem(size: 78)),
        const Center(child: RoyalWordmark(size: 26)),
        const SizedBox(height: 22),
        if (info == null)
          GlassCard(
            child: _loadError == null
                ? const Padding(
                    padding: EdgeInsets.all(30),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : Column(
                    children: [
                      FormAlert(_loadError!),
                      const SizedBox(height: 16),
                      RoyalButton(label: 'Try again', icon: Icons.refresh_rounded, onPressed: _load),
                    ],
                  ),
          )
        else ...[
          GlassCard(
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AuthHeading('Get a connection', 'Create your account. Our team will contact you to set up your internet.'),
                  const SizedBox(height: 18),
                  if (_formError != null) ...[FormAlert(_formError!), const SizedBox(height: 14)],
                  _section('Your details', Icons.person_rounded),
                  RoyalField(
                    controller: _name,
                    label: 'Full name',
                    icon: Icons.badge_rounded,
                    autofillHints: const [AutofillHints.name],
                    error: _errors['name'],
                  ),
                  const SizedBox(height: 12),
                  RoyalField(
                    controller: _phone,
                    label: 'Mobile number',
                    hint: '0300-1234567',
                    icon: Icons.phone_iphone_rounded,
                    keyboardType: TextInputType.phone,
                    autofillHints: const [AutofillHints.telephoneNumber],
                    error: _errors['phone'],
                  ),
                  const SizedBox(height: 12),
                  RoyalField(
                    controller: _email,
                    label: 'Email',
                    hint: 'name@gmail.com',
                    icon: Icons.alternate_email_rounded,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    error: _errors['email'],
                  ),
                  const SizedBox(height: 12),
                  RoyalField(
                    controller: _password,
                    label: 'Password (at least 6 characters)',
                    icon: Icons.lock_rounded,
                    password: true,
                    autofillHints: const [AutofillHints.newPassword],
                    error: _errors['password'],
                  ),
                  const SizedBox(height: 20),
                  _section('Installation address', Icons.home_rounded),
                  if (info.areas.isEmpty)
                    RoyalField(controller: _areaText, label: 'Area', icon: Icons.map_rounded, error: _errors['area'])
                  else
                    _AreaPicker(
                      areas: info.areas,
                      value: _area,
                      error: _errors['area'],
                      onChanged: (v) => setState(() => _area = v),
                    ),
                  const SizedBox(height: 12),
                  RoyalField(
                    controller: _address,
                    label: 'Full address',
                    hint: 'House, street, block',
                    icon: Icons.location_on_rounded,
                    maxLines: 3,
                    keyboardType: TextInputType.streetAddress,
                    autofillHints: const [AutofillHints.fullStreetAddress],
                    error: _errors['address'],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          _section('Choose your package', Icons.speed_rounded),
          if (info.packages.isEmpty)
            const Text('No packages are available right now. Please contact us.', style: TextStyle(color: RoyalColors.muted))
          else
            PackageCarousel(
              packages: info.packages,
              selectedId: _packageId,
              onSelected: (id) => setState(() => _packageId = id),
            ),
          if (_errors['package_id'] != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_errors['package_id']!, style: const TextStyle(color: RoyalColors.danger)),
            ),
          const SizedBox(height: 16),
          GlassCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RoyalField(
                  controller: _note,
                  label: 'Note for our team (optional)',
                  hint: 'Best time to visit, landmark…',
                  icon: Icons.edit_note_rounded,
                  maxLines: 3,
                  textInputAction: TextInputAction.newline,
                  keyboardType: TextInputType.multiline,
                ),
                const SizedBox(height: 18),
                RoyalButton(
                  label: 'Create account',
                  icon: Icons.workspace_premium_rounded,
                  loading: _busy,
                  onPressed: info.packages.isEmpty ? null : _submit,
                ),
                if (info.verifyEmail) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'We will email you a link to activate your account.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: RoyalColors.muted, fontSize: 13),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Area list as a royal bottom sheet picker.
class _AreaPicker extends StatelessWidget {
  const _AreaPicker({required this.areas, required this.value, required this.onChanged, this.error});

  final List<String> areas;
  final String? value;
  final String? error;
  final ValueChanged<String> onChanged;

  Future<void> _open(BuildContext context) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: RoyalColors.navy,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.6),
          child: ListView(
            shrinkWrap: true,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text('Choose your area', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
              ),
              for (final a in areas)
                ListTile(
                  leading: Icon(a == value ? Icons.check_circle_rounded : Icons.place_rounded,
                      color: a == value ? RoyalColors.gold : RoyalColors.muted),
                  title: Text(a, style: const TextStyle(color: RoyalColors.ink)),
                  onTap: () => Navigator.of(ctx).pop(a),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Area: ${value ?? 'not chosen'}',
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _open(context),
        child: InputDecorator(
          isEmpty: value == null,
          decoration: InputDecoration(
            labelText: 'Area',
            errorText: error,
            filled: true,
            fillColor: RoyalColors.night.withValues(alpha: 0.55),
            labelStyle: const TextStyle(color: RoyalColors.muted),
            floatingLabelStyle: const TextStyle(color: RoyalColors.gold, fontWeight: FontWeight.w600),
            prefixIcon: const Icon(Icons.map_rounded, color: RoyalColors.gold),
            suffixIcon: const Icon(Icons.expand_more_rounded, color: RoyalColors.muted),
            errorStyle: const TextStyle(color: RoyalColors.danger),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: RoyalColors.danger.withValues(alpha: 0.8)),
            ),
          ),
          child: Text(value ?? '', style: const TextStyle(color: RoyalColors.ink, fontSize: 16)),
        ),
      ),
    );
  }
}
