import 'package:flutter/material.dart';

import '../api.dart';
import '../app/action_form.dart';
import '../app/json.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../theme.dart';
import '../widgets/royal_button.dart';
import 'admin_home.dart';
import 'connection_screen.dart';
import '../app/ricons.dart';

/// Payments customers sent from their account, to approve or reject.
class PaymentsTab extends StatefulWidget {
  const PaymentsTab({super.key, required this.home});

  final AdminHomeState home;

  @override
  State<PaymentsTab> createState() => PaymentsTabState();
}

class PaymentsTabState extends State<PaymentsTab> {
  String _status = 'pending';
  final List<Json> _rows = [];
  int _page = 1;
  int _pages = 1;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() => _load(1);

  Future<void> _load(int page) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final d = await widget.home.s.get('admin/payments', query: {'status': _status, 'page': '$page'});
      if (!mounted) return;
      widget.home.setPaymentsToCheck(d.n('pending'));
      setState(() {
        if (page == 1) _rows.clear();
        _rows.addAll(d.list('rows'));
        _page = d.n('page');
        _pages = d.n('pages');
      });
    } on RoyalApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: 4),
        FilterChips(
          options: const [('pending', 'To check'), ('approved', 'Approved'), ('rejected', 'Rejected'), ('all', 'All')],
          value: _status,
          onChanged: (v) {
            setState(() => _status = v);
            reload();
          },
        ),
        if (_busy) const LinearProgressIndicator(minHeight: 2, backgroundColor: Colors.transparent),
        Expanded(
          child: _error != null && _rows.isEmpty
              ? ErrorRetry(message: _error!, onRetry: reload)
              : RefreshIndicator(
                  color: RoyalColors.navy,
                  backgroundColor: RoyalColors.gold,
                  onRefresh: reload,
                  child: PageList(
                    children: [
                      if (!_busy && _rows.isEmpty)
                        EmptyState(
                          icon: RI.factCheck,
                          text: _status == 'pending' ? 'No payments waiting. All checked!' : 'Nothing here yet.',
                        ),
                      for (final p in _rows)
                        PaymentCard(
                          session: widget.home.s,
                          p: p,
                          onChanged: widget.home.refreshAll,
                          onOpenConnection: p.n('subscription_id') > 0
                              ? () => openConnection(context, widget.home, p.n('subscription_id'))
                              : null,
                        ),
                      if (_page < _pages)
                        TextButton(
                          onPressed: _busy ? null : () => _load(_page + 1),
                          child: const Text('Load more', style: TextStyle(color: RoyalColors.goldLight)),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// One payment with its screenshot and approve / reject buttons.
class PaymentCard extends StatelessWidget {
  const PaymentCard({super.key, required this.session, required this.p, required this.onChanged, this.onOpenConnection});

  final RoyalAppSession session;
  final Json p;
  final VoidCallback onChanged;
  final VoidCallback? onOpenConnection;

  Future<void> _approve(BuildContext context) async {
    final r = await showFormSheet<Json>(
      context,
      title: 'Approve payment',
      builder: (ctx) => ActionForm(
        intro: 'Check the screenshot. If the customer paid less than the bill, enter what you received: the rest becomes a new pending bill.',
        fields: [
          FieldSpec('amount', 'Amount received', kind: FieldKind.number, icon: RI.payments, initial: '${p.amount('amount')}'),
        ],
        submitLabel: 'Approve',
        submitIcon: RI.check,
        onSubmit: (v) => session.post('admin/payments/${p.n('id')}/approve', v),
      ),
    );
    if (r != null) onChanged();
  }

  Future<void> _reject(BuildContext context) async {
    final r = await showFormSheet<Json>(
      context,
      title: 'Reject payment',
      builder: (ctx) => ActionForm(
        fields: const [FieldSpec('reason', 'Reason (the customer sees it)', kind: FieldKind.multiline, icon: RI.info)],
        submitLabel: 'Reject',
        submitIcon: RI.close,
        onSubmit: (v) => session.post('admin/payments/${p.n('id')}/reject', v),
      ),
    );
    if (r != null) onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final customer = p.o('customer');
    final pending = p.s('status') == 'pending';
    return Section(
      title: customer == null ? 'Payment to check' : customer.s('name'),
      icon: RI.payments,
      trailing: StatusPill(pending ? 'review' : p.s('status'), p.s('status_label')),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (customer != null) Text(customer.s('phone'), style: const TextStyle(color: RoyalColors.muted)),
          const SizedBox(height: 6),
          InfoRow('Paid', p.money('amount'), strong: true),
          if (p.s('invoice_number').isNotEmpty) InfoRow('Bill', '${p.s('invoice_number')} · ${p.money('invoice_amount')}'),
          InfoRow('Paid on', p.date('paid_on')),
          InfoRow('Paid to', p.s('paid_to')),
          InfoRow('Reference', p.s('reference'), copy: true),
          InfoRow('Customer note', p.s('note')),
          InfoRow('Sent', p.s('sent_at')),
          if (p.s('admin_note').isNotEmpty) InfoRow('Reason', p.s('admin_note')),
          if (p.b('has_proof')) ...[
            const SizedBox(height: 8),
            if (p.b('proof_is_image'))
              GestureDetector(
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => ProofViewer(url: session.proofUrl(p.n('id')), headers: session.headers),
                )),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.network(
                    session.proofUrl(p.n('id')),
                    headers: session.headers,
                    height: 200,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox(
                      height: 60,
                      child: Center(child: Text('Could not load the screenshot', style: TextStyle(color: RoyalColors.muted))),
                    ),
                  ),
                ),
              )
            else
              const Text('The proof is a PDF. Open it on the website to see it.', style: TextStyle(color: RoyalColors.muted)),
          ],
          if (pending) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: RoyalButton(secondary: true, label: 'Reject', icon: RI.close, onPressed: () => _reject(context))),
                const SizedBox(width: 10),
                Expanded(child: RoyalButton(label: 'Approve', icon: RI.check, onPressed: () => _approve(context))),
              ],
            ),
          ],
          if (onOpenConnection != null)
            TextButton(
              onPressed: onOpenConnection,
              child: const Text('Open connection', style: TextStyle(color: RoyalColors.goldLight)),
            ),
        ],
      ),
    );
  }
}

/// Full-screen screenshot with pinch to zoom.
class ProofViewer extends StatelessWidget {
  const ProofViewer({super.key, required this.url, required this.headers});

  final String url;
  final Map<String, String> headers;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: const Text('Payment screenshot')),
      body: InteractiveViewer(
        maxScale: 5,
        child: Center(child: Image.network(url, headers: headers)),
      ),
    );
  }
}
