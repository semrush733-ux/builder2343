import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../api.dart';
import '../app/json.dart';
import '../app/ricons.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../theme.dart';
import '../widgets/royal_button.dart';

/// The upstream internet companies (Wateen, Zong and others) with their logos.
class NetCompaniesScreen extends StatefulWidget {
  const NetCompaniesScreen({super.key, required this.session});

  final RoyalAppSession session;

  @override
  State<NetCompaniesScreen> createState() => _NetCompaniesScreenState();
}

class _NetCompaniesScreenState extends State<NetCompaniesScreen> {
  final _loader = GlobalKey<LoaderState>();

  Future<void> _edit(Json? company) async {
    final saved = await showFormSheet<bool>(
      context,
      title: company == null ? 'New net company' : 'Edit ${company.s('name')}',
      builder: (ctx) => _CompanyForm(session: widget.session, company: company),
    );
    if (saved == true) {
      widget.session.clearOptions();
      _loader.currentState?.reload();
    }
  }

  Future<void> _delete(Json company) async {
    final ok = await confirmAsk(
      context,
      title: 'Delete ${company.s('name')}?',
      message: 'Customers linked to it will show no company.',
      yes: 'Delete',
      danger: true,
    );
    if (!ok || !mounted) return;
    final r = await runAction(context, () => widget.session.post('admin/net-companies/${company.s('id')}/delete'));
    if (r != null) {
      widget.session.clearOptions();
      _loader.currentState?.reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    return RoyalPage(
      title: 'Net companies',
      body: Loader(
        key: _loader,
        load: () => widget.session.get('admin/net-companies'),
        builder: (ctx, d, reload) {
          final list = d.list('companies');
          return PageList(
            children: [
              Section(
                child: const Text(
                  'Add the internet companies your connections come from, like Wateen or Zong, and upload each one\'s logo. '
                  'Then open a customer and choose their company in "Price & company".',
                  style: TextStyle(color: RoyalColors.muted, height: 1.45),
                ),
              ),
              if (list.isEmpty)
                const Section(child: Text('No companies yet.', style: TextStyle(color: RoyalColors.ink)))
              else
                Section(
                  child: Column(
                    children: [
                      for (final co in list)
                        RoyalTile(
                          leading: CompanyLogo(co, size: 44),
                          title: co.s('name'),
                          subtitle: co.s('logo').isEmpty ? 'No logo yet — tap to add one' : 'Logo added',
                          trailing: IconButton(
                            tooltip: 'Delete ${co.s('name')}',
                            icon: const RIcon(RI.delete, color: RoyalColors.danger, size: 20),
                            onPressed: () => _delete(co),
                          ),
                          onTap: () => _edit(co),
                        ),
                    ],
                  ),
                ),
              RoyalButton(label: 'Add company', icon: RI.add, onPressed: () => _edit(null)),
            ],
          );
        },
      ),
    );
  }
}

class _CompanyForm extends StatefulWidget {
  const _CompanyForm({required this.session, this.company});

  final RoyalAppSession session;
  final Json? company;

  @override
  State<_CompanyForm> createState() => _CompanyFormState();
}

class _CompanyFormState extends State<_CompanyForm> {
  late final _name = TextEditingController(text: widget.company?.s('name') ?? '');
  XFile? _logo;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 90, maxWidth: 800);
    if (f != null) setState(() => _logo = f);
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.session.upload(
        'admin/net-companies',
        {'name': _name.text.trim(), if (widget.company != null) 'id': widget.company!.s('id')},
        'logo',
        _logo?.path,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on RoyalApiException catch (e) {
      if (mounted) setState(() => _error = e.errors['name'] ?? e.errors['logo'] ?? e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.company;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          style: const TextStyle(color: Colors.white),
          decoration: royalInputDecoration('Company name', RI.locationCity, error: _error),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            if (_logo != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(File(_logo!.path), width: 56, height: 56, fit: BoxFit.contain),
              )
            else if (current != null)
              CompanyLogo(current, size: 56)
            else
              const IconDisc(RI.image, color: RoyalColors.slate, size: 56),
            const SizedBox(width: 14),
            Expanded(
              child: RoyalButton(
                secondary: true,
                label: _logo == null && (current?.s('logo') ?? '').isEmpty ? 'Upload logo' : 'Change logo',
                icon: RI.upload,
                onPressed: _busy ? null : _pick,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        RoyalButton(label: 'Save', icon: RI.check, loading: _busy, onPressed: _save),
      ],
    );
  }
}
