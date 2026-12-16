import 'package:flutter/material.dart';

import '../app/action_form.dart';
import '../app/json.dart';
import '../app/ui.dart';
import '../theme.dart';
import '../widgets/royal_button.dart';
import 'admin_home.dart';
import 'connection_screen.dart';
import 'payments_tab.dart';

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

  Future<void> _markPaid() async {
    final options = await widget.home.s.adminOptions();
    if (!mounted) return;
    final received = [for (final r in options.list('received')) (r.s('value'), r.s('label'))];
    final r = await showFormSheet<Json>(
      context,
      title: 'Record payment',
      builder: (ctx) => ActionForm(
        fields: [
          FieldSpec('received', 'Received in', kind: FieldKind.picker, icon: Icons.account_balance_wallet_rounded, options: received, initial: 'cash'),
          const FieldSpec('ref', 'Reference (optional)', icon: Icons.tag_rounded),
        ],
        submitLabel: 'Mark paid',
        onSubmit: (v) => widget.home.s.post('admin/invoices/${widget.id}/action', {'action': 'mark_paid', ...v}),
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
                      if (period != null) InfoRow('Period', '${period.date('start')} – ${period.date('end')}'),
                    ],
                  ),
                ),
                Section(
                  title: 'Details',
                  icon: Icons.list_alt_rounded,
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
                    icon: Icons.verified_rounded,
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
                  RoyalButton(label: 'Mark paid', icon: Icons.check_circle_rounded, onPressed: _markPaid),
                  const SizedBox(height: 10),
                  RoyalButton(
                    secondary: true,
                    label: 'Cancel bill',
                    icon: Icons.block_rounded,
                    onPressed: () => _simple('cancel', 'Cancel this bill?', 'The bill will no longer be due.', danger: true),
                  ),
                ],
                if (status == 'paid')
                  RoyalButton(
                    secondary: true,
                    label: 'Mark unpaid',
                    icon: Icons.undo_rounded,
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
