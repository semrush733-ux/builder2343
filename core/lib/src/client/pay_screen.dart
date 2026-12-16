import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../api.dart';
import '../app/json.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../screens/auth_layout.dart';
import '../theme.dart';
import '../widgets/royal_button.dart';
import '../widgets/royal_field.dart';

/// Send a payment for a bill: where, how much, when, and a screenshot.
class PayScreen extends StatefulWidget {
  const PayScreen({super.key, required this.session, required this.invoice, required this.accounts});

  final RoyalAppSession session;
  final Json invoice;
  final List<Json> accounts;

  @override
  State<PayScreen> createState() => _PayScreenState();
}

class _PayScreenState extends State<PayScreen> {
  late final _amount = TextEditingController(text: '${widget.invoice.amount('amount')}');
  final _paidTo = TextEditingController();
  final _ref = TextEditingController();
  final _note = TextEditingController();
  String? _account;
  String _date = today();
  XFile? _photo;
  bool _busy = false;
  String? _formError;
  Map<String, String> _errors = {};

  @override
  void initState() {
    super.initState();
    if (widget.accounts.isEmpty) _account = 'other';
  }

  @override
  void dispose() {
    _amount.dispose();
    _paidTo.dispose();
    _ref.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    try {
      final f = await ImagePicker().pickImage(source: source, imageQuality: 85, maxWidth: 2000);
      if (f != null) setState(() => _photo = f);
    } catch (_) {
      if (mounted) toast(context, 'Could not open the photos. Please allow access in phone settings.');
    }
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _formError = null;
      _errors = {};
    });
    try {
      await widget.session.upload(
        'me/invoices/${widget.invoice.n('id')}/pay',
        {
          'account_id': _account ?? '',
          'paid_to': _paidTo.text.trim(),
          'amount': _amount.text.trim(),
          'paid_on': _date,
          'reference': _ref.text.trim(),
          'note': _note.text.trim(),
        },
        'proof',
        _photo?.path,
      );
      if (!mounted) return;
      toast(context, 'Payment sent. We will check it and mark your bill as paid.');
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
    final options = <(String, String)>[
      for (final a in widget.accounts) ('${a.n('id')}', a.s('label')),
      ('other', 'Somewhere else'),
    ];
    return RoyalPage(
      title: 'Send payment',
      body: PageList(
        children: [
          Section(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Bill ${widget.invoice.s('number')} · ${widget.invoice.money('amount')}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                const SizedBox(height: 14),
                if (_formError != null) ...[FormAlert(_formError!), const SizedBox(height: 14)],
                RoyalPicker(
                  label: 'Paid to',
                  icon: Icons.account_balance_wallet_rounded,
                  options: options,
                  value: _account,
                  error: _errors['account_id'],
                  onChanged: (v) => setState(() => _account = v),
                ),
                if (_account == 'other') ...[
                  const SizedBox(height: 12),
                  RoyalField(
                    controller: _paidTo,
                    label: 'Where did you pay?',
                    hint: 'e.g. JazzCash 0300-1234567',
                    icon: Icons.edit_location_alt_rounded,
                    error: _errors['paid_to'],
                  ),
                ],
                const SizedBox(height: 12),
                RoyalField(
                  controller: _amount,
                  label: 'Amount paid',
                  icon: Icons.payments_rounded,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  error: _errors['amount'],
                ),
                const SizedBox(height: 12),
                RoyalDateField(label: 'Date paid', value: _date, error: _errors['paid_on'], onChanged: (v) => setState(() => _date = v)),
                const SizedBox(height: 12),
                RoyalField(controller: _ref, label: 'Transaction ID (optional)', icon: Icons.tag_rounded),
                const SizedBox(height: 12),
                RoyalField(
                  controller: _note,
                  label: 'Note (optional)',
                  icon: Icons.notes_rounded,
                  maxLines: 3,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline,
                ),
              ],
            ),
          ),
          Section(
            title: 'Payment screenshot',
            icon: Icons.image_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_photo != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Image.file(File(_photo!.path), height: 220, fit: BoxFit.cover),
                  )
                else
                  Container(
                    height: 120,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: _errors['proof'] != null ? RoyalColors.danger : Colors.white24,
                      ),
                    ),
                    child: const Text('Add a screenshot of your payment', style: TextStyle(color: RoyalColors.muted)),
                  ),
                if (_errors['proof'] != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(_errors['proof']!, style: const TextStyle(color: RoyalColors.danger)),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: QuickAction(icon: Icons.photo_library_rounded, label: 'Gallery', onTap: () => _pick(ImageSource.gallery)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: QuickAction(icon: Icons.photo_camera_rounded, label: 'Camera', onTap: () => _pick(ImageSource.camera)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          RoyalButton(label: 'Send payment', icon: Icons.send_rounded, loading: _busy, onPressed: _submit),
        ],
      ),
    );
  }
}
