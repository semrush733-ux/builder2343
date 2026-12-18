import 'package:flutter/material.dart';

import '../app/action_form.dart';
import '../app/json.dart';
import '../app/ui.dart';
import 'admin_home.dart';
import 'connection_screen.dart';
import '../app/ricons.dart';

/// Opens the add-customer form; afterwards shows the login details and the new connection.
Future<void> openAddCustomer(BuildContext context, AdminHomeState home) async {
  final r = await Navigator.of(context).push<Json>(
    MaterialPageRoute(builder: (_) => AddCustomerScreen(home: home)),
  );
  if (r == null || !context.mounted) return;
  home.refreshAll();
  final creds = r.o('credentials');
  if (creds != null) await showCredentials(context, creds);
  if (context.mounted && r.n('connection_id') > 0) {
    await openConnection(context, home, r.n('connection_id'));
  }
}

/// Add an existing or new customer (same as Royal Internet → Add Customer).
class AddCustomerScreen extends StatelessWidget {
  const AddCustomerScreen({super.key, required this.home});

  final AdminHomeState home;

  @override
  Widget build(BuildContext context) {
    final s = home.s;
    return RoyalPage(
      title: 'Add customer',
      body: Loader(
        load: () => s.adminOptions(),
        builder: (ctx, o, reload) {
          final packages = [
            for (final p in o.list('packages'))
              if (p.s('status') == 'active') ('${p.n('id')}', '${p.n('speed')} Mbps · ${p.s('name')} · ${p.money('price')}'),
          ];
          final areas = o.texts('areas');
          final companies = [('', 'No company'), for (final c in o.list('net_companies')) (c.s('id'), c.s('name'))];
          return PageList(
            children: [
              Section(
                child: ActionForm(
                  intro: 'The mobile number is the customer\'s login. Leave the password empty to make one automatically.',
                  fields: [
                    const FieldSpec('name', 'Full name', icon: RI.badge),
                    const FieldSpec('phone', 'Mobile number', kind: FieldKind.phone, icon: RI.phoneIphone, help: '0300-1234567'),
                    const FieldSpec('email', 'Email (optional)', kind: FieldKind.email, icon: RI.alternateEmail),
                    const FieldSpec('password', 'Password (optional)', icon: RI.lock),
                    FieldSpec('package_id', 'Package', kind: FieldKind.picker, icon: RI.speed, options: packages),
                    FieldSpec('net_company', 'Net company', kind: FieldKind.picker, icon: RI.locationCity, options: companies, initial: ''),
                    const FieldSpec('price', 'Customer price per month (optional)', kind: FieldKind.number, icon: RI.payments,
                        help: 'Empty: the package price is used.'),
                    const FieldSpec(
                      'status',
                      'Status',
                      kind: FieldKind.picker,
                      icon: RI.toggleOn,
                      initial: 'active',
                      options: [('active', 'Already connected (active)'), ('pending', 'New request (pending)')],
                    ),
                    FieldSpec('since', 'Connected since', kind: FieldKind.date, initial: today(), showIf: const ('status', 'active')),
                    const FieldSpec(
                      'billing',
                      'First bill',
                      kind: FieldKind.picker,
                      icon: RI.receiptLong,
                      initial: 'current',
                      options: [('current', 'For the current cycle'), ('next', 'From the next cycle')],
                      showIf: ('status', 'active'),
                    ),
                    if (areas.isEmpty)
                      const FieldSpec('area', 'Area', icon: RI.map)
                    else
                      FieldSpec('area', 'Area', kind: FieldKind.picker, icon: RI.map, options: [for (final a in areas) (a, a)]),
                    const FieldSpec('address', 'Address', kind: FieldKind.multiline, icon: RI.locationOn),
                    const FieldSpec('connection_id', 'Connection ID (optional)', icon: RI.tag),
                    const FieldSpec('login_user', 'PPPoE username (optional)', icon: RI.person),
                    const FieldSpec('login_pass', 'PPPoE password (optional)', icon: RI.key),
                    const FieldSpec('send_email', 'Email the login details', kind: FieldKind.toggle, initial: '1'),
                  ],
                  submitLabel: 'Add customer',
                  submitIcon: RI.personAdd,
                  onSubmit: (v) => s.post('admin/customers', v),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
