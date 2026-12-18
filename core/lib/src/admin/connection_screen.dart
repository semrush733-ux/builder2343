import 'package:flutter/material.dart';

import '../app/action_form.dart';
import '../app/json.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../client/bills_tab.dart';
import '../theme.dart';
import '../widgets/royal_button.dart';
import 'admin_home.dart';
import 'admin_invoice_screen.dart';
import 'notify_screen.dart';
import 'payments_tab.dart';
import '../app/ricons.dart';

/// Open one connection; refreshes the lists when something changed.
Future<void> openConnection(BuildContext context, AdminHomeState home, int id) async {
  final changed = await Navigator.of(context).push<bool>(
    MaterialPageRoute(builder: (_) => ConnectionScreen(home: home, id: id)),
  );
  if (changed == true) home.refreshAll();
}

/// One customer's connection with every action from the admin panel.
class ConnectionScreen extends StatefulWidget {
  const ConnectionScreen({super.key, required this.home, required this.id});

  final AdminHomeState home;
  final int id;

  @override
  State<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends State<ConnectionScreen> {
  final _loader = GlobalKey<LoaderState>();
  bool _changed = false;

  RoyalAppSession get s => widget.home.s;

  void _done() {
    _changed = true;
    _loader.currentState?.reload();
  }

  /// Opens a form for one action; [fields] are sent with action=[action].
  Future<void> _form(String title, String action, List<FieldSpec> fields,
      {String? intro, String submit = 'Save', Map<String, dynamic> extra = const {}}) async {
    final r = await showFormSheet<Json>(
      context,
      title: title,
      builder: (ctx) => ActionForm(
        intro: intro,
        fields: fields,
        submitLabel: submit,
        onSubmit: (v) => s.post('admin/connections/${widget.id}/action', {'action': action, ...extra, ...v}),
      ),
    );
    if (r != null) {
      final made = r.n('invoice_id');
      if (made > 0 && mounted) {
        _done();
        await Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => AdminInvoiceScreen(home: widget.home, id: made)));
        return;
      }
      if (r.b('deleted')) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Customer deleted.')));
          Navigator.of(context).pop(true);
        }
        return;
      }
      _done();
      final creds = r.o('credentials');
      if (creds != null && mounted) await showCredentials(context, creds);
    }
  }

  /// Runs an action that needs no form (after a question).
  Future<void> _quick(String action, String question, {String yes = 'Yes', bool danger = false}) async {
    final ok = await confirmAsk(context, title: question, message: _quickText(action), yes: yes, danger: danger);
    if (!ok || !mounted) return;
    final r = await runAction(context, () => s.post('admin/connections/${widget.id}/action', {'action': action}));
    if (r != null) {
      _done();
      final creds = r.o('credentials');
      if (creds != null && mounted) await showCredentials(context, creds);
    }
  }

  String _quickText(String action) {
    switch (action) {
      case 'no_answer':
        return 'The customer sees "We called you but could not reach you" in their account.';
      case 'approve_change':
        return 'The new package and price apply from the next invoice.';
      case 'reject_change':
        return 'The change request is removed.';
      case 'reset_password':
        return 'A new password is made. You can send it on WhatsApp.';
      case 'resend_verification':
        return 'The activation link is emailed again.';
      case 'mark_verified':
        return 'The customer can log in without opening the email link.';
      default:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: RoyalPage(
        title: 'Connection',
        body: Loader(
          key: _loader,
          load: () => s.get('admin/connections/${widget.id}'),
          builder: (ctx, d, reload) => FutureBuilder<Json>(
            future: s.adminOptions(),
            builder: (ctx, snap) => _body(context, d, snap.data),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, Json d, Json? options) {
    final c = d.o('connection')!;
    final u = d.o('customer') ?? const <String, dynamic>{};
    final status = c.s('status');
    final login = c.o('login');
    final requested = c.o('requested_package');
    final today = ymd(DateTime.now());
    final received = [for (final r in options?.list('received') ?? const <Json>[]) (r.s('value'), r.s('label'))];
    final packages = [
      for (final p in options?.list('packages') ?? const <Json>[])
        if (p.s('status') == 'active') ('${p.n('id')}', '${p.n('speed')} Mbps · ${p.s('name')} · ${p.money('price')}'),
    ];
    final months = [for (final m in (options?['topup_months'] as List? ?? const [1, 2, 3, 6, 12])) if (m is num) ('${m.toInt()}', '${m.toInt()} month${m == 1 ? '' : 's'}')];
    final areas = options?.texts('areas') ?? const <String>[];
    final company = c.o('net_company');
    final companies = [
      ('', 'No company'),
      for (final co in options?.list('net_companies') ?? const <Json>[]) (co.s('id'), co.s('name')),
    ];
    final keep = <String, dynamic>{
      'area': c.s('area'),
      'address': c.s('address'),
      'admin_note': c.s('admin_note'),
      'connection_id': login?.s('connection_id') ?? '',
      'login_user': login?.s('username') ?? '',
      'login_pass': login?.s('password') ?? '',
    };
    final priceValue = c.amount('price');

    return PageList(
      children: [
        // Customer header.
        Section(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (company != null) ...[
                    CompanyLogo(company, size: 46),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Text(u.s('name'), style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
                  ),
                  StatusPill(status, c.s('status_label')),
                ],
              ),
              const SizedBox(height: 4),
              Text('${u.s('phone')}${u.s('email').isEmpty ? '' : '  ·  ${u.s('email')}'}', style: const TextStyle(color: RoyalColors.muted)),
              const SizedBox(height: 12),
              Text('${c.n('speed')} Mbps · ${c.s('package_name')} · ${c.money('price')}/month',
                  style: const TextStyle(color: RoyalColors.goldLight, fontWeight: FontWeight.w800, fontSize: 15)),
              if (company != null) ...[
                const SizedBox(height: 4),
                Text('Net company: ${company.s('name')}', style: const TextStyle(color: RoyalColors.muted, fontWeight: FontWeight.w600)),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  if (u.s('call').isNotEmpty)
                    Expanded(child: QuickAction(icon: RI.call, label: 'Call', color: RoyalColors.blue, onTap: () => openLink(context, u.s('call')))),
                  if (u.s('whatsapp').isNotEmpty) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: QuickAction(
                        icon: RI.chat,
                        label: 'WhatsApp',
                        color: const Color(0xFF25D366),
                        onTap: () => openLink(context, u.s('whatsapp')),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        if (u.b('needs_activation') || (!u.b('email_verified') && u.s('email').isNotEmpty))
          Section(
            title: u.b('needs_activation') ? 'Account not activated' : 'Email not confirmed',
            icon: RI.markEmailUnread,
            child: Row(
              children: [
                Expanded(
                  child: RoyalButton(secondary: true, label: 'Send link', onPressed: () => _quick('resend_verification', 'Email the link again?', yes: 'Send')),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: RoyalButton(label: 'Mark confirmed', onPressed: () => _quick('mark_verified', 'Mark email as confirmed?')),
                ),
              ],
            ),
          ),
        if (requested != null)
          Section(
            title: 'Package change requested',
            icon: RI.swapVert,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('From ${c.n('speed')} Mbps to ${requested.n('speed')} Mbps · ${requested.money('price')}/month',
                    style: const TextStyle(color: RoyalColors.ink)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: RoyalButton(secondary: true, label: 'Decline', onPressed: () => _quick('reject_change', 'Decline the change?', yes: 'Decline'))),
                    const SizedBox(width: 10),
                    Expanded(child: RoyalButton(label: 'Approve', onPressed: () => _quick('approve_change', 'Approve the new package?', yes: 'Approve'))),
                  ],
                ),
              ],
            ),
          ),
        for (final p in d.list('pending_payments'))
          PaymentCard(
            session: s,
            p: p,
            onChanged: _done,
          ),
        // Actions.
        Section(
          title: 'Actions',
          icon: RI.bolt,
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (status == 'pending') ...[
                _act(RI.checkCircle, 'Activate', RoyalColors.success, () => _form(
                      'Activate connection',
                      'activate',
                      [
                        FieldSpec('date', 'Installation date', kind: FieldKind.date, initial: today),
                        FieldSpec('net_company', 'Net company', kind: FieldKind.picker, icon: RI.locationCity, options: companies, initial: company?.s('id') ?? ''),
                        FieldSpec('price', 'Customer price per month', kind: FieldKind.number, icon: RI.payments,
                            initial: priceValue > 0 ? '$priceValue' : '', help: 'The bills use this price.'),
                        FieldSpec('connection_id', 'Connection ID', icon: RI.tag, initial: c.o('login')?.s('connection_id') ?? ''),
                        FieldSpec('login_user', 'PPPoE username', icon: RI.person, initial: c.o('login')?.s('username') ?? ''),
                        FieldSpec('login_pass', 'PPPoE password', icon: RI.key, initial: c.o('login')?.s('password') ?? ''),
                        const FieldSpec('bill_now', 'Make the first bill now', kind: FieldKind.toggle, initial: '1', help: 'Off: the first bill is made at the next cycle.'),
                        const FieldSpec('charge_label', 'One-time charge (optional)', icon: RI.build, help: 'Installation charges'),
                        const FieldSpec('charge_amount', 'Charge amount', kind: FieldKind.number, icon: RI.payments),
                      ],
                      submit: 'Activate',
                    )),
                _act(RI.phoneMissed, 'Call not answered', RoyalColors.gold, () => _quick('no_answer', 'Add "call not answered"?', yes: 'Add')),
                _act(RI.cancel, 'Reject', RoyalColors.danger, () => _form('Reject request', 'reject', const [
                      FieldSpec('reason', 'Reason (the customer sees it)', kind: FieldKind.multiline, icon: RI.info),
                    ], submit: 'Reject')),
              ],
              if (status == 'active' || status == 'suspended')
                _act(RI.payments, 'Record payment', RoyalColors.success, () => _form(
                      'Record payment',
                      'extend',
                      [
                        FieldSpec('months', 'Months paid', kind: FieldKind.picker, icon: RI.eventRepeat, options: months, initial: '1'),
                        FieldSpec('received', 'Received in', kind: FieldKind.picker, icon: RI.accountBalanceWallet, options: received, initial: 'cash'),
                        const FieldSpec('ref', 'Reference (optional)', icon: RI.tag),
                      ],
                      intro: 'Makes a bill for these months and marks it paid.',
                      submit: 'Record payment',
                    )),
              if (status == 'active') ...[
                _act(RI.addCard, 'Manual bill', RoyalColors.gold, () => _form('Manual bill', 'add_charge', const [
                      FieldSpec('label', 'Item', icon: RI.description, help: 'e.g. Router, ONU, wire, shifting'),
                      FieldSpec('amount', 'Amount', kind: FieldKind.number, icon: RI.payments),
                      FieldSpec('label2', 'Item 2 (optional)', icon: RI.description),
                      FieldSpec('amount2', 'Amount 2', kind: FieldKind.number, icon: RI.payments),
                      FieldSpec('label3', 'Item 3 (optional)', icon: RI.description),
                      FieldSpec('amount3', 'Amount 3', kind: FieldKind.number, icon: RI.payments),
                      FieldSpec('note', 'Note for the customer (optional)', kind: FieldKind.multiline, icon: RI.message),
                      FieldSpec('notify', 'Send the bill to the customer\'s app', kind: FieldKind.toggle, initial: '1'),
                      FieldSpec('due_date', 'Due date (optional)', kind: FieldKind.date),
                    ], submit: 'Create bill')),
                _act(RI.swapVert, 'Change package', RoyalColors.blue, () => _form('Change package', 'change_package', [
                      FieldSpec('package_id', 'New package', kind: FieldKind.picker, icon: RI.speed, options: packages, initial: '${c.n('package_id')}'),
                      FieldSpec('net_company', 'Net company', kind: FieldKind.picker, icon: RI.locationCity, options: companies, initial: company?.s('id') ?? ''),
                      const FieldSpec('price', 'Customer price per month (optional)', kind: FieldKind.number, icon: RI.payments,
                          help: 'Empty: the new package\'s price is used.'),
                    ], intro: 'The new price applies from the next invoice. It is saved in the company & price history.', submit: 'Change')),
                _act(RI.pauseCircle, 'Suspend', const Color(0xFFFB923C), () => _form('Suspend connection', 'suspend', const [
                      FieldSpec('reason', 'Reason (the customer sees it)', kind: FieldKind.multiline, icon: RI.info),
                    ], submit: 'Suspend')),
              ],
              if (status == 'cancelled' || status == 'rejected')
                _act(RI.playCircle, 'Activate again', RoyalColors.success, () => _form(
                      'Activate ${u.s('name')} again',
                      'reactivate',
                      [
                        FieldSpec('date', 'Connection starts again on', kind: FieldKind.date, initial: today),
                        FieldSpec('net_company', 'Net company', kind: FieldKind.picker, icon: RI.locationCity, options: companies, initial: company?.s('id') ?? ''),
                        FieldSpec('price', 'Customer price per month', kind: FieldKind.number, icon: RI.payments,
                            initial: priceValue > 0 ? '$priceValue' : ''),
                        const FieldSpec('whatsapp', 'Send the bill to the customer on WhatsApp', kind: FieldKind.toggle, initial: '1'),
                      ],
                      intro: 'The connection becomes active, a new monthly bill is made from this date, and the customer gets it in the app'
                          ' and on WhatsApp.',
                      submit: 'Activate',
                    )),
              if (status == 'suspended')
                _act(RI.playCircle, 'Resume', RoyalColors.success, () => _form('Resume connection', 'resume', [
                      FieldSpec('date', 'New cycle starts on', kind: FieldKind.date, initial: today),
                    ], submit: 'Resume')),
              if (status == 'active' || status == 'suspended')
                _act(RI.block, 'Cancel', RoyalColors.danger, () => _form('Cancel connection', 'cancel', const [
                      FieldSpec('reason', 'Reason (the customer sees it)', kind: FieldKind.multiline, icon: RI.info),
                    ], submit: 'Cancel connection')),
              if (status == 'active' || status == 'suspended')
                _act(RI.alarm, 'Bill reminder', RoyalColors.pink, () => _form(
                      'Send bill reminder',
                      'bill_reminder',
                      const [FieldSpec('email', 'Also send by email', kind: FieldKind.toggle, initial: '1')],
                      intro: 'The customer gets a reminder about their bill in the app right now.',
                      submit: 'Send reminder',
                    )),
              _act(RI.bellRing, 'Notify', RoyalColors.orange, () {
                Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => NotifyScreen(
                    session: s,
                    customer: {'id': c.n('id'), 'name': u.s('name'), 'phone': u.s('phone')},
                  ),
                ));
              }),
              _act(RI.campaign, 'Send update', RoyalColors.gold, () => _form('Send an update', 'add_note', const [
                    FieldSpec('message', 'Message', kind: FieldKind.multiline, icon: RI.message),
                    FieldSpec('visible', 'Customer can see it', kind: FieldKind.toggle, initial: '1', help: 'Off: a note for staff only.'),
                  ], submit: 'Save')),
              _act(RI.edit, 'Edit details', RoyalColors.blue, () => _form('Edit details', 'update', [
                    if (areas.isEmpty)
                      FieldSpec('area', 'Area', icon: RI.map, initial: c.s('area'))
                    else
                      FieldSpec('area', 'Area', kind: FieldKind.picker, icon: RI.map, options: [for (final a in {...areas, if (c.s('area').isNotEmpty) c.s('area')}) (a, a)], initial: c.s('area')),
                    FieldSpec('address', 'Address', kind: FieldKind.multiline, icon: RI.locationOn, initial: c.s('address')),
                    FieldSpec('connection_id', 'Connection ID', icon: RI.tag, initial: login?.s('connection_id') ?? ''),
                    FieldSpec('login_user', 'PPPoE username', icon: RI.person, initial: login?.s('username') ?? ''),
                    FieldSpec('login_pass', 'PPPoE password', icon: RI.key, initial: login?.s('password') ?? ''),
                    FieldSpec('admin_note', 'Staff note', kind: FieldKind.multiline, icon: RI.stickyNote2, initial: c.s('admin_note')),
                    FieldSpec('price', 'Customer price (per month)', kind: FieldKind.number, icon: RI.payments, initial: priceValue > 0 ? '$priceValue' : ''),
                    FieldSpec('net_company', 'Net company', kind: FieldKind.picker, icon: RI.locationCity, options: companies, initial: company?.s('id') ?? ''),
                  ])),
              _act(RI.payments, 'Price & company', RoyalColors.teal, () => _form(
                    'Customer price & net company',
                    'update',
                    [
                      FieldSpec('price', 'Monthly price for this customer', kind: FieldKind.number, icon: RI.payments,
                          initial: priceValue > 0 ? '$priceValue' : '', help: 'New bills use this price.'),
                      FieldSpec('net_company', 'Net company', kind: FieldKind.picker, icon: RI.locationCity, options: companies, initial: company?.s('id') ?? ''),
                    ],
                    intro: companies.length <= 1 ? 'Add companies like Wateen or Zong with their logo in More → Net companies.' : null,
                    extra: keep,
                  )),
              _act(RI.lockReset, 'New password', RoyalColors.muted, () => _quick('reset_password', 'Make a new password?', yes: 'Make password')),
              _act(RI.delete, 'Delete customer', RoyalColors.danger, () => _form(
                    'Delete ${u.s('name')}?',
                    'delete_customer',
                    const [FieldSpec('confirm', 'Type DELETE to confirm', icon: RI.warning)],
                    intro: 'This removes the customer, their connection, all their bills, payments and messages for good. It cannot be undone.',
                    submit: 'Delete customer',
                  )),
            ],
          ),
        ),
        if (c.list('plan_history').isNotEmpty)
          Section(
            title: 'Company & price history',
            icon: RI.history,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final h in c.list('plan_history'))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: 92, child: Text(h.s('date'), style: const TextStyle(color: RoyalColors.muted, fontSize: 13))),
                        Expanded(child: Text(h.s('text'), style: const TextStyle(color: RoyalColors.ink, height: 1.35))),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        Section(
          title: 'Connection details',
          icon: RI.info,
          child: Column(
            children: [
              InfoRow('Area', c.s('area')),
              InfoRow('Address', c.s('address')),
              InfoRow('Active since', c.date('activated_at').isEmpty ? '' : '${c.date('activated_at')} (${c.s('since')})'),
              InfoRow('Valid till', c.date('valid_till'), strong: true),
              InfoRow('Next bill made on', c.date('next_invoice_date')),
              InfoRow('Connection ID', login?.s('connection_id') ?? '', copy: true),
              InfoRow('PPPoE username', login?.s('username') ?? '', copy: true),
              InfoRow('PPPoE password', login?.s('password') ?? '', copy: true),
              InfoRow('Customer note', c.s('customer_note')),
              InfoRow('Staff note', c.s('admin_note')),
              InfoRow('Requested', c.s('requested_at')),
            ],
          ),
        ),
        Section(
          title: 'Bills',
          icon: RI.receiptLong,
          child: Column(
            children: [
              if (d.list('invoices').isEmpty) const EmptyState(icon: RI.receiptLong, text: 'No bills yet.'),
              for (final inv in d.list('invoices'))
                InvoiceTile(
                  invoice: inv,
                  onTap: () async {
                    final changed = await Navigator.of(context).push<bool>(
                      MaterialPageRoute(builder: (_) => AdminInvoiceScreen(home: widget.home, id: inv.n('id'))),
                    );
                    if (changed == true) _done();
                  },
                ),
            ],
          ),
        ),
        if (d.list('notes').isNotEmpty)
          Section(
            title: 'Updates and notes',
            icon: RI.history,
            child: Column(
              children: [
                for (final n in d.list('notes'))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        IconDisc(n.b('visible') ? RI.campaign : RI.lock,
                            size: 32, color: n.b('visible') ? RoyalColors.gold : RoyalColors.muted),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(n.s('message'), style: const TextStyle(color: RoyalColors.ink, height: 1.35)),
                              Text('${n.s('type_label')} · ${n.s('at')}${n.b('visible') ? '' : ' · staff only'}',
                                  style: const TextStyle(color: RoyalColors.muted, fontSize: 12)),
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
    );
  }

  Widget _act(String icon, String label, Color color, VoidCallback onTap) {
    return SizedBox(
      width: 104,
      child: QuickAction(icon: icon, label: label, color: color, onTap: onTap),
    );
  }
}
