import 'package:flutter/material.dart';

import '../api.dart';
import '../app/json.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../screens/auth_layout.dart';
import '../theme.dart';
import '../widgets/package_carousel.dart';
import '../widgets/royal_button.dart';
import '../widgets/royal_field.dart';

/// New connection request for a customer who has none (or was cancelled).
class RequestScreen extends StatefulWidget {
  const RequestScreen({super.key, required this.session, required this.me});

  final RoyalAppSession session;
  final Json me;

  @override
  State<RequestScreen> createState() => _RequestScreenState();
}

class _RequestScreenState extends State<RequestScreen> {
  final _areaText = TextEditingController();
  final _address = TextEditingController();
  final _note = TextEditingController();
  String? _area;
  int? _packageId;
  bool _busy = false;
  String? _formError;
  Map<String, String> _errors = {};

  @override
  void dispose() {
    _areaText.dispose();
    _address.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final areas = widget.me.texts('areas');
    setState(() {
      _busy = true;
      _errors = {};
      _formError = null;
    });
    try {
      final r = await widget.session.post('me/connection-request', {
        'package_id': _packageId ?? 0,
        'area': areas.isEmpty ? _areaText.text.trim() : (_area ?? ''),
        'address': _address.text.trim(),
        'note': _note.text.trim(),
      });
      if (!mounted) return;
      toast(context, r.s('message'));
      Navigator.of(context).pop(true);
    } on RoyalApiException catch (e) {
      if (mounted) {
        setState(() {
          _errors = e.errors;
          _formError = e.message;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final areas = widget.me.texts('areas');
    final packages = [for (final p in widget.me.list('packages')) RoyalPackage.fromApp(p)];
    return RoyalPage(
      title: 'New connection',
      body: PageList(
        children: [
          const Text('Choose your package', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          if (packages.isNotEmpty)
            PackageCarousel(packages: packages, selectedId: _packageId, onSelected: (id) => setState(() => _packageId = id)),
          if (_errors['package_id'] != null) Text(_errors['package_id']!, style: const TextStyle(color: RoyalColors.danger)),
          const SizedBox(height: 12),
          Section(
            title: 'Installation address',
            icon: Icons.home_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_formError != null) ...[FormAlert(_formError!), const SizedBox(height: 12)],
                if (areas.isEmpty)
                  RoyalField(controller: _areaText, label: 'Area', icon: Icons.map_rounded, error: _errors['area'])
                else
                  RoyalPicker(
                    label: 'Area',
                    icon: Icons.map_rounded,
                    options: [for (final a in areas) (a, a)],
                    value: _area,
                    error: _errors['area'],
                    onChanged: (v) => setState(() => _area = v),
                  ),
                const SizedBox(height: 12),
                RoyalField(controller: _address, label: 'Full address', icon: Icons.location_on_rounded, maxLines: 3, error: _errors['address']),
                const SizedBox(height: 12),
                RoyalField(
                  controller: _note,
                  label: 'Note for our team (optional)',
                  icon: Icons.edit_note_rounded,
                  maxLines: 3,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline,
                ),
              ],
            ),
          ),
          RoyalButton(label: 'Send request', icon: Icons.send_rounded, loading: _busy, onPressed: _send),
        ],
      ),
    );
  }
}
