import 'package:flutter/material.dart';

import '../app/action_form.dart';
import '../app/json.dart';
import '../app/ui.dart';
import 'admin_home.dart';
import 'connection_screen.dart';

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
          return PageList(
            children: [
              Section(
                child: ActionForm(
                  intro: 'The mobile number is the customer\'s login. Leave the password empty to make one automatically.',
                  fields: [
                    const FieldSpec('name', 'Full name', icon: Icons.badge_rounded),
                    const FieldSpec('phone', 'Mobile number', kind: FieldKind.phone, icon: Icons.phone_iphone_rounded, help: '0300-1234567'),
                    const FieldSpec('email', 'Email (optional)', kind: FieldKind.email, icon: Icons.alternate_email_rounded),
                    const FieldSpec('password', 'Password (optional)', icon: Icons.lock_rounded),
                    FieldSpec('package_id', 'Package', kind: FieldKind.picker, icon: Icons.speed_rounded, options: packages),
                    const FieldSpec(
                      'status',
                      'Status',
                      kind: FieldKind.picker,
                      icon: Icons.toggle_on_rounded,
                      initial: 'active',
                      options: [('active', 'Already connected (active)'), ('pending', 'New request (pending)')],
                    ),
                    FieldSpec('since', 'Connected since', kind: FieldKind.date, initial: today(), showIf: const ('status', 'active')),
                    const FieldSpec(
                      'billing',
                      'First bill',
                      kind: FieldKind.picker,
                      icon: Icons.receipt_long_rounded,
                      initial: 'current',
                      options: [('current', 'For the current cycle'), ('next', 'From the next cycle')],
                      showIf: ('status', 'active'),
                    ),
                    if (areas.isEmpty)
                      const FieldSpec('area', 'Area', icon: Icons.map_rounded)
                    else
                      FieldSpec('area', 'Area', kind: FieldKind.picker, icon: Icons.map_rounded, options: [for (final a in areas) (a, a)]),
                    const FieldSpec('address', 'Address', kind: FieldKind.multiline, icon: Icons.location_on_rounded),
                    const FieldSpec('connection_id', 'Connection ID (optional)', icon: Icons.tag_rounded),
                    const FieldSpec('login_user', 'PPPoE username (optional)', icon: Icons.person_rounded),
                    const FieldSpec('login_pass', 'PPPoE password (optional)', icon: Icons.key_rounded),
                    const FieldSpec('send_email', 'Email the login details', kind: FieldKind.toggle, initial: '1'),
                  ],
                  submitLabel: 'Add customer',
                  submitIcon: Icons.person_add_rounded,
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
