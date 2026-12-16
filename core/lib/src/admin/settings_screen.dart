import 'package:flutter/material.dart';

import '../app/action_form.dart';
import '../app/json.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../app/ricons.dart';

/// Business, billing and email settings (same as the website's Settings page).
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.session});

  final RoyalAppSession session;

  @override
  Widget build(BuildContext context) {
    return RoyalPage(
      title: 'Settings',
      body: Loader(
        load: () => session.get('admin/settings'),
        builder: (ctx, d, reload) {
          final st = d.o('settings') ?? const <String, dynamic>{};
          String v(String k) => st.s(k);
          String on(String k) => st.n(k) == 1 ? '1' : '';
          return PageList(
            children: [
              Section(
                child: ActionForm(
                  popOnDone: false,
                  onDone: (_) => session.clearOptions(),
                  fields: [
                    FieldSpec('brand_name', 'Business name', icon: RI.storefront, initial: v('brand_name')),
                    FieldSpec('tagline', 'Tagline', icon: RI.shortText, initial: v('tagline')),
                    FieldSpec('phone', 'Phone', kind: FieldKind.phone, icon: RI.call, initial: v('phone')),
                    FieldSpec('whatsapp', 'WhatsApp number', kind: FieldKind.phone, icon: RI.chat, initial: v('whatsapp')),
                    FieldSpec('email', 'Email for alerts', kind: FieldKind.email, icon: RI.mail, initial: v('email')),
                    FieldSpec('address', 'Office address', icon: RI.locationOn, initial: v('address')),
                    FieldSpec('city', 'City', icon: RI.locationCity, initial: v('city')),
                    FieldSpec('service_areas', 'Service areas (one per line)', kind: FieldKind.multiline, icon: RI.map, initial: v('service_areas')),
                    FieldSpec('invoice_prefix', 'Invoice number prefix', icon: RI.tag, initial: v('invoice_prefix')),
                    FieldSpec('due_days', 'Days to pay', kind: FieldKind.number, icon: RI.timer, initial: v('due_days')),
                    FieldSpec('bill_lead_days', 'Make next bill … days before package ends', kind: FieldKind.number, icon: RI.event, initial: v('bill_lead_days')),
                    FieldSpec('currency', 'Currency label', icon: RI.currencyExchange, initial: v('currency')),
                    FieldSpec('payment_info', 'Payment instructions (one per line)', kind: FieldKind.multiline, icon: RI.info, initial: v('payment_info')),
                    FieldSpec('invoice_note', 'Note on invoices', icon: RI.notes, initial: v('invoice_note')),
                    FieldSpec('reminder_days', 'Bill reminders start … days before the due date', kind: FieldKind.number, icon: RI.alarm, initial: v('reminder_days').isEmpty ? '5' : v('reminder_days')),
                    FieldSpec('reminder_email', 'Also email the daily bill reminders', kind: FieldKind.toggle, initial: st.n('reminder_email') == 1 || !st.containsKey('reminder_email') ? '1' : ''),
                    FieldSpec('email_alerts', 'Email me about requests and payments', kind: FieldKind.toggle, initial: on('email_alerts')),
                    FieldSpec('verify_email', 'New customers must confirm their email', kind: FieldKind.toggle, initial: on('verify_email')),
                    FieldSpec('email_customers', 'Email customers about bills and payments', kind: FieldKind.toggle, initial: on('email_customers')),
                    FieldSpec('auto_suspend', 'Suspend automatically when the bill is unpaid', kind: FieldKind.toggle, initial: on('auto_suspend')),
                  ],
                  submitLabel: 'Save settings',
                  onSubmit: (values) => session.post('admin/settings', values),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
