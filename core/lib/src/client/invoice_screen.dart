import 'package:flutter/material.dart';

import '../app/json.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../theme.dart';
import '../widgets/royal_button.dart';
import 'pay_screen.dart';
import '../app/ricons.dart';

/// One bill: amount, items, how to pay, and the payment sent for it.
class InvoiceScreen extends StatefulWidget {
  const InvoiceScreen({super.key, required this.session, required this.invoiceId});

  final RoyalAppSession session;
  final int invoiceId;

  @override
  State<InvoiceScreen> createState() => _InvoiceScreenState();
}

class _InvoiceScreenState extends State<InvoiceScreen> {
  final _loader = GlobalKey<LoaderState>();
  bool _changed = false;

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
          load: () => widget.session.get('me/invoices/${widget.invoiceId}'),
          builder: (ctx, d, reload) => _body(context, d),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, Json d) {
    final inv = d.o('invoice')!;
    final period = inv.o('period');
    final payment = inv.o('payment');
    final paid = inv.o('paid');
    final accounts = d.list('accounts');
    return PageList(
      children: [
        Section(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(inv.s('number'), style: const TextStyle(color: RoyalColors.muted, fontWeight: FontWeight.w800, letterSpacing: 1)),
                  const Spacer(),
                  StatusPill(inv.s('state'), inv.s('state_label')),
                ],
              ),
              const SizedBox(height: 10),
              ShaderMask(
                blendMode: BlendMode.srcIn,
                shaderCallback: (r) => RoyalColors.goldGradient.createShader(r),
                child: Text(inv.money('amount'),
                    style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w900, color: Colors.white)),
              ),
              const SizedBox(height: 8),
              InfoRow('Issued', inv.date('issue_date')),
              InfoRow('Due date', inv.date('due_date'), strong: true),
              if (inv.o('credit_until') != null) InfoRow('On credit till', inv.date('credit_until'), strong: true),
              if (period != null) InfoRow('Period', '${period.date('start')} – ${period.date('end')}'),
              if (inv.n('months') > 1) InfoRow('Months', '${inv.n('months')}'),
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
              if (inv.s('note').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(inv.s('note'), style: const TextStyle(color: RoyalColors.goldLight, height: 1.4)),
                ),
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
        if (payment != null && paid == null) _PaymentStatus(payment: payment, remaining: inv.o('remaining_after_payment')),
        if (inv.b('can_pay')) ...[
          if (accounts.isNotEmpty || d.texts('payment_info').isNotEmpty)
            Section(
              title: 'How to pay',
              icon: RI.accountBalanceWallet,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final a in accounts) _AccountCard(a),
                  for (final line in d.texts('payment_info'))
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(line, style: const TextStyle(color: RoyalColors.ink, height: 1.35)),
                    ),
                ],
              ),
            ),
          RoyalButton(
            label: 'I have paid – send details',
            icon: RI.upload,
            onPressed: () async {
              final sent = await Navigator.of(context).push<bool>(
                MaterialPageRoute(builder: (_) => PayScreen(session: widget.session, invoice: inv, accounts: accounts)),
              );
              if (sent == true) {
                _changed = true;
                _loader.currentState?.reload();
              }
            },
          ),
          const SizedBox(height: 10),
          const Text('Pay first, then send the amount, date and a screenshot here. We confirm it and mark the bill as paid.',
              textAlign: TextAlign.center, style: TextStyle(color: RoyalColors.muted, fontSize: 13)),
        ],
        if (d.s('invoice_note').isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(d.s('invoice_note'), textAlign: TextAlign.center, style: const TextStyle(color: RoyalColors.muted, fontStyle: FontStyle.italic)),
        ],
      ],
    );
  }
}

class _PaymentStatus extends StatelessWidget {
  const _PaymentStatus({required this.payment, this.remaining});

  final Json payment;
  final Json? remaining;

  @override
  Widget build(BuildContext context) {
    final rejected = payment.s('status') == 'rejected';
    return Section(
      title: rejected ? 'We could not confirm your payment' : 'Your payment',
      icon: rejected ? RI.error : RI.hourglassTop,
      trailing: StatusPill(payment.s('status') == 'pending' ? 'review' : payment.s('status'), payment.s('status_label')),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InfoRow('Amount', payment.money('amount')),
          if (remaining != null && !rejected) InfoRow('Still to pay', remaining!.s('label'), strong: true),
          InfoRow('Paid on', payment.date('paid_on')),
          InfoRow('Paid to', payment.s('paid_to')),
          InfoRow('Reference', payment.s('reference')),
          InfoRow('Sent', payment.s('sent_at')),
          if (payment.s('admin_note').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(payment.s('admin_note'), style: const TextStyle(color: Color(0xFFFFC9A3))),
            ),
          if (remaining != null && !rejected)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'You paid part of this bill. When we confirm it, the remaining ${remaining!.s('label')} becomes a new bill so you can see what is left.',
                style: const TextStyle(color: RoyalColors.goldLight, height: 1.4),
              ),
            ),
          if (rejected)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Please check and send the payment details again.', style: TextStyle(color: RoyalColors.muted)),
            ),
        ],
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard(this.a);

  final Json a;

  @override
  Widget build(BuildContext context) {
    String icon;
    switch (a.s('type')) {
      case 'bank':
        icon = RI.accountBalance;
        break;
      case 'raast':
        icon = RI.send;
        break;
      default:
        icon = RI.smartphone;
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: Colors.white.withValues(alpha: 0.06),
        border: Border.all(color: RoyalColors.gold.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (a.s('logo').isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.network(a.s('logo'), width: 40, height: 40, fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => IconDisc(icon)),
            )
          else
            IconDisc(icon),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(a.s('name').isEmpty ? a.s('type_label') : a.s('name'),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                if (a.s('title').isNotEmpty) Text(a.s('title'), style: const TextStyle(color: RoyalColors.muted, fontSize: 13)),
                InfoRow(a.s('number_label').isEmpty ? 'Number' : a.s('number_label'), a.s('number'), copy: true, strong: true),
                if (a.s('iban').isNotEmpty) InfoRow('IBAN', a.s('iban'), copy: true),
                if (a.s('note').isNotEmpty) Text(a.s('note'), style: const TextStyle(color: RoyalColors.muted, fontSize: 12.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
