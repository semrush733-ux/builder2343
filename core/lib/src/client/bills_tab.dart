import 'package:flutter/material.dart';

import '../app/json.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../theme.dart';
import 'client_home.dart';
import 'invoice_screen.dart';
import '../app/ricons.dart';

/// Customer bills with a filter.
class BillsTab extends StatefulWidget {
  const BillsTab({super.key, required this.home, required this.session});

  final ClientHomeState home;
  final RoyalAppSession session;

  @override
  State<BillsTab> createState() => BillsTabState();
}

class BillsTabState extends State<BillsTab> {
  String _filter = '';
  final _loader = GlobalKey<LoaderState>();

  void reload() => _loader.currentState?.reload();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: 4),
        FilterChips(
          options: const [('', 'All'), ('unpaid', 'Unpaid'), ('paid', 'Paid')],
          value: _filter,
          onChanged: (v) {
            setState(() => _filter = v);
            reload();
          },
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Loader(
            key: _loader,
            cacheKey: 'bills',
            load: () => widget.session.get('me/invoices', query: {'filter': _filter}),
            builder: (ctx, d, reload) {
              final rows = d.list('invoices');
              return PageList(
                children: [
                  TileGrid(
                    ratio: 1.6,
                    children: [
                      StatTile(label: 'Amount due', value: d.money('due'), icon: RI.payments, color: RoyalColors.gold),
                      StatTile(label: 'Total paid', value: d.money('paid'), icon: RI.verified, color: RoyalColors.success),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (rows.isEmpty) const EmptyState(icon: RI.receiptLong, text: 'No bills here yet.'),
                  for (final inv in rows)
                    InvoiceTile(
                      invoice: inv,
                      onTap: () => openInvoice(context, widget.session, inv.n('id'), widget.home.refreshAll),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// One bill in a list.
class InvoiceTile extends StatelessWidget {
  const InvoiceTile({super.key, required this.invoice, this.onTap, this.showCustomer = false});

  final Json invoice;
  final VoidCallback? onTap;
  final bool showCustomer;

  @override
  Widget build(BuildContext context) {
    final period = invoice.o('period');
    final customer = invoice.o('customer');
    final sub = <String>[
      if (showCustomer && customer != null) '${customer.s('name')} · ${customer.s('phone')}',
      if (period != null) '${period.date('start')} – ${period.date('end')}' else 'Issued ${invoice.date('issue_date')}',
      'Due ${invoice.date('due_date')}',
    ].join('\n');
    return RoyalTile(
      leading: IconDisc(RI.receipt, color: StatusPill.colorOf(invoice.s('state'))),
      title: '${invoice.s('number')}  ·  ${invoice.money('amount')}',
      subtitle: sub,
      trailing: StatusPill(invoice.s('state'), invoice.s('state_label')),
      onTap: onTap,
    );
  }
}

/// Opens a bill; [changed] runs when something was paid or sent.
Future<void> openInvoice(BuildContext context, RoyalAppSession session, int id, VoidCallback changed) async {
  final r = await Navigator.of(context).push<bool>(
    MaterialPageRoute(builder: (_) => InvoiceScreen(session: session, invoiceId: id)),
  );
  if (r == true) changed();
}
