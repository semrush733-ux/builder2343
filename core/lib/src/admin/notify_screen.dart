import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../app/json.dart';
import '../app/ricons.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../client/notices_screen.dart';
import '../screens/auth_layout.dart';
import '../theme.dart';
import '../widgets/royal_button.dart';
import '../widgets/royal_field.dart';

/// Send a notification to every customer or to one customer, and see what was sent.
class NotifyScreen extends StatefulWidget {
  const NotifyScreen({super.key, required this.session, this.customer});

  final RoyalAppSession session;

  /// Start with this connection chosen ({id, name, phone}).
  final Json? customer;

  @override
  State<NotifyScreen> createState() => _NotifyScreenState();
}

class _NotifyScreenState extends State<NotifyScreen> {
  final _title = TextEditingController();
  final _message = TextEditingController();
  final _history = GlobalKey<LoaderState>();
  late String _target = widget.customer == null ? 'all' : 'one';
  Json? _customer;
  bool _email = false;
  bool _busy = false;
  String? _formError;
  Map<String, String> _errors = {};

  static const _templates = [
    ('Maintenance', 'Internet maintenance', 'Internet service may be slow or off today from 2 pm to 4 pm for maintenance. Sorry for the trouble.'),
    ('Holiday', 'Office holiday', 'Our office is closed on the holiday. For urgent help, message us on WhatsApp.'),
    ('Pay bills', 'Please pay your bill', 'Please pay your internet bill on time and send the payment screenshot in the app.'),
    ('New offer', 'New package offer', 'Get faster internet at a special price this month. Open the app and choose Package to upgrade.'),
  ];

  @override
  void initState() {
    super.initState();
    _customer = widget.customer;
  }

  @override
  void dispose() {
    _title.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _pickCustomer() async {
    final picked = await showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      backgroundColor: RoyalColors.navy,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => _CustomerPicker(session: widget.session),
    );
    if (picked != null) setState(() => _customer = picked);
  }

  Future<void> _send() async {
    FocusScope.of(context).unfocus();
    if (_target == 'all') {
      final ok = await confirmAsk(
        context,
        title: 'Send to all customers?',
        message: 'Every customer gets "${_title.text.trim()}" in their app.',
        yes: 'Send to all',
      );
      if (!ok) return;
    }
    setState(() {
      _busy = true;
      _errors = {};
      _formError = null;
    });
    try {
      final r = await widget.session.post('admin/notify', {
        'target': _target,
        'subscription_id': _customer?.n('id') ?? 0,
        'title': _title.text.trim(),
        'message': _message.text.trim(),
        'email': _target == 'one' && _email ? 1 : 0,
      });
      if (!mounted) return;
      toast(context, r.s('message'));
      _title.clear();
      _message.clear();
      _history.currentState?.reload();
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
    return RoyalPage(
      title: 'Send notification',
      body: Loader(
        key: _history,
        load: () => widget.session.get('admin/notices'),
        builder: (ctx, d, reload) => PageList(
          children: [
            Section(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<String>(
                    style: SegmentedButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.05),
                      selectedBackgroundColor: RoyalColors.gold,
                      selectedForegroundColor: RoyalColors.navy,
                      foregroundColor: RoyalColors.ink,
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
                    ),
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 'all', label: Text('All customers'), icon: RIcon(RI.users, size: 18)),
                      ButtonSegment(value: 'one', label: Text('One customer'), icon: RIcon(RI.person, size: 18)),
                    ],
                    selected: {_target},
                    onSelectionChanged: (v) => setState(() => _target = v.first),
                  ),
                  const SizedBox(height: 14),
                  if (_formError != null) ...[FormAlert(_formError!), const SizedBox(height: 12)],
                  if (_target == 'one') ...[
                    InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: _pickCustomer,
                      child: InputDecorator(
                        isEmpty: _customer == null,
                        decoration: royalInputDecoration('Customer', RI.person, error: _errors['subscription_id']),
                        child: Text(
                          _customer == null ? '' : '${_customer!.s('name')} · ${_customer!.s('phone')}',
                          style: const TextStyle(color: RoyalColors.ink, fontSize: 16),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final t in _templates)
                        ActionChip(
                          label: Text(t.$1),
                          backgroundColor: Colors.white.withValues(alpha: 0.06),
                          side: BorderSide(color: RoyalColors.gold.withValues(alpha: 0.4)),
                          labelStyle: const TextStyle(color: RoyalColors.goldLight, fontWeight: FontWeight.w700),
                          onPressed: () => setState(() {
                            _title.text = t.$2;
                            _message.text = t.$3;
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  RoyalField(controller: _title, label: 'Title', icon: RI.label, error: _errors['title']),
                  const SizedBox(height: 12),
                  RoyalField(
                    controller: _message,
                    label: 'Message',
                    icon: RI.message,
                    maxLines: 5,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    error: _errors['message'],
                  ),
                  if (_target == 'one')
                    RoyalSwitch(label: 'Also send by email', value: _email, onChanged: (v) => setState(() => _email = v)),
                  const SizedBox(height: 12),
                  RoyalButton(label: 'Send', icon: RI.send, loading: _busy, onPressed: _send),
                ],
              ),
            ),
            Section(
              title: 'Sent recently',
              icon: RI.history,
              child: Column(
                children: [
                  if (d.list('notices').isEmpty) const EmptyState(icon: RI.bell, text: 'Nothing sent yet.'),
                  for (final n in d.list('notices'))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          IconDisc(NoticesScreen.look(n.s('type')).$1, color: NoticesScreen.look(n.s('type')).$2, size: 36),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(n.s('title'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                                Text(n.s('body'), maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: RoyalColors.ink, fontSize: 13)),
                                Text('${n.s('to')} · ${n.s('at')}', style: const TextStyle(color: RoyalColors.muted, fontSize: 12)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomerPicker extends StatefulWidget {
  const _CustomerPicker({required this.session});

  final RoyalAppSession session;

  @override
  State<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends State<_CustomerPicker> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<Json> _rows = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _q.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() => _busy = true);
    try {
      final d = await widget.session.get('admin/connections', query: {'search': _q.text.trim()});
      if (mounted) setState(() => _rows = d.list('rows'));
    } catch (_) {
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                controller: _q,
                autofocus: true,
                style: const TextStyle(color: RoyalColors.ink),
                onChanged: (_) {
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 400), _search);
                },
                decoration: royalInputDecoration('Search name, mobile, area', RI.search),
              ),
            ),
            if (_busy) const LinearProgressIndicator(minHeight: 2, backgroundColor: Colors.transparent),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final c in _rows)
                    RoyalTile(
                      leading: IconDisc(RI.person, color: StatusPill.colorOf(c.s('status')), size: 36),
                      title: c.s('name'),
                      subtitle: '${c.s('phone')} · ${c.n('speed')} Mbps',
                      onTap: () => Navigator.of(context).pop(c),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
