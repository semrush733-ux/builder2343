import 'package:flutter/material.dart';

import '../app/action_form.dart';
import '../app/json.dart';
import '../app/ui.dart';
import '../theme.dart';
import '../widgets/royal_button.dart';
import 'admin_home.dart';
import 'bill_whatsapp.dart';
import 'connection_screen.dart';
import 'payments_tab.dart';
import '../app/ricons.dart';

/// One bill for staff: mark paid, mark unpaid, cancel.
class AdminInvoiceScreen extends StatefulWidget {
  const AdminInvoiceScreen({super.key, required this.home, required this.id});

  final AdminHomeState home;
  final int id;

  @override
  State<AdminInvoiceScreen> createState() => _AdminInvoiceScreenState();
}

class _AdminInvoiceScreenState extends State<AdminInvoiceScreen> {
  final _loader = GlobalKey<LoaderState>();
  bool _changed = false;

  void _done() {
    _changed = true;
    _loader.currentState?.reload();
  }

  Future<void> _markPaid(int total) async {
    final options = await widget.home.s.adminOptions();
    if (!mounted) return;
    final received = [for (final r in options.list('received')) (r.s('value'), r.s('label'))];
    final r = await showFormSheet<Json>(
      context,
      title: 'Record payment',
      builder: (ctx) => ActionForm(
        intro: 'Customer paid less? Enter what you received. The rest becomes a new pending bill automatically.',
        fields: [
          FieldSpec('amount', 'Amount received', kind: FieldKind.number, icon: RI.payments, initial: '$total'),
          FieldSpec('received', 'Received in', kind: FieldKind.picker, icon: RI.accountBalanceWallet, options: received, initial: 'cash'),
          const FieldSpec('ref', 'Reference (optional)', icon: RI.tag),
        ],
        submitLabel: 'Save payment',
        onSubmit: (v) => widget.home.s.post('admin/invoices/${widget.id}/action', {'action': 'mark_paid', ...v}),
      ),
    );
    if (r != null) _done();
  }

  Future<void> _credit(String due) async {
    final r = await showFormSheet<Json>(
      context,
      title: 'Give credit',
      builder: (ctx) => ActionForm(
        intro: 'The connection stays on and is not suspended for this bill until the date you choose. The customer is told.',
        fields: [
          FieldSpec('until', 'Credit till', kind: FieldKind.date, initial: ymd(DateTime.now().add(const Duration(days: 7)))),
          const FieldSpec('note', 'Note for the customer (optional)', kind: FieldKind.multiline, icon: RI.message),
        ],
        submitLabel: 'Give credit',
        submitIcon: RI.handshake,
        onSubmit: (v) => widget.home.s.post('admin/invoices/${widget.id}/action', {'action': 'credit', ...v}),
      ),
    );
    if (r != null) _done();
  }

  Future<void> _simple(String action, String title, String message, {bool danger = false}) async {
    final ok = await confirmAsk(context, title: title, message: message, yes: 'Yes', danger: danger);
    if (!ok || !mounted) return;
    final r = await runAction(context, () => widget.home.s.post('admin/invoices/${widget.id}/action', {'action': action}));
    if (r != null) _done();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: RoyalPage(
        title: 'Bill',
        body: Loader(
          key: _loader,
          load: () => widget.home.s.get('admin/invoices/${widget.id}'),
          builder: (ctx, d, reload) {
            final inv = d.o('invoice')!;
            final customer = inv.o('customer');
            final period = inv.o('period');
            final paid = inv.o('paid');
            final payment = inv.o('payment');
            final status = inv.s('status');
            return PageList(
              children: [
                Section(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(inv.s('number'), style: const TextStyle(color: RoyalColors.muted, fontWeight: FontWeight.w800)),
                          const Spacer(),
                          StatusPill(inv.s('state'), inv.s('state_label')),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(inv.money('amount'), style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.w900)),
                      if (customer != null) Text('${customer.s('name')} · ${customer.s('phone')}', style: const TextStyle(color: RoyalColors.goldLight)),
                      const SizedBox(height: 8),
                      InfoRow('Issued', inv.date('issue_date')),
                      InfoRow('Due', inv.date('due_date'), strong: true),
                      if (inv.o('credit_until') != null) InfoRow('On credit till', inv.date('credit_until'), strong: true),
                      if (period != null) InfoRow('Period', '${period.date('start')} – ${period.date('end')}'),
                    ],
                  ),
                ),
                Section(
                  title: 'Details',
                  icon: RI.listAlt,
                  child: Column(
                    children: [
                      for (final it in inv.list('items')) InfoRow(it.s('label'), it.money('amount')),
                      const Divider(color: Colors.white24, height: 20),
                      InfoRow('Total', inv.money('amount'), strong: true),
                    ],
                  ),
                ),
                if (paid != null)
                  Section(
                    title: 'Paid',
                    icon: RI.verified,
                    child: Column(
                      children: [
                        InfoRow('Paid on', paid.s('at')),
                        InfoRow('Method', paid.s('method')),
                        InfoRow('Reference', paid.s('ref')),
                      ],
                    ),
                  ),
                if (payment != null) PaymentCard(session: widget.home.s, p: payment, onChanged: _done),
                if (status == 'unpaid') ...[
                  Row(
                    children: [
                      Expanded(child: RoyalButton(label: 'Mark paid', icon: RI.checkCircle, onPressed: () => _markPaid(inv.amount('amount')))),
                      if (inv.o('whatsapp') != null) ...[
                        const SizedBox(width: 10),
                        Tooltip(message: 'Bill reminder on WhatsApp', child: WhatsAppBillButton(invoice: inv)),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (inv.o('credit_until') == null)
                    RoyalButton(secondary: true, label: 'Give credit', icon: RI.handshake, onPressed: () => _credit(inv.dateValue('due_date')))
                  else
                    RoyalButton(
                      secondary: true,
                      label: 'End credit',
                      icon: RI.close,
                      onPressed: () => _simple('end_credit', 'End the credit?', 'The usual due date applies again.'),
                    ),
                  const SizedBox(height: 10),
                  RoyalButton(
                    secondary: true,
                    label: 'Cancel bill',
                    icon: RI.block,
                    onPressed: () => _simple('cancel', 'Cancel this bill?', 'The bill will no longer be due.', danger: true),
                  ),
                ],
                if (status == 'paid')
                  RoyalButton(
                    secondary: true,
                    label: 'Mark unpaid',
                    icon: RI.undo,
                    onPressed: () => _simple('mark_unpaid', 'Mark as unpaid?', 'Use this if the payment was recorded by mistake.'),
                  ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () => openConnection(context, widget.home, inv.n('subscription_id')),
                  child: const Text('Open connection', style: TextStyle(color: RoyalColors.goldLight)),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
