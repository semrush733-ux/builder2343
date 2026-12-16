import 'package:flutter/material.dart';

import '../app/action_form.dart';
import '../app/json.dart';
import '../app/session.dart';
import '../app/ui.dart';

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
                    FieldSpec('brand_name', 'Business name', icon: Icons.storefront_rounded, initial: v('brand_name')),
                    FieldSpec('tagline', 'Tagline', icon: Icons.short_text_rounded, initial: v('tagline')),
                    FieldSpec('phone', 'Phone', kind: FieldKind.phone, icon: Icons.call_rounded, initial: v('phone')),
                    FieldSpec('whatsapp', 'WhatsApp number', kind: FieldKind.phone, icon: Icons.chat_rounded, initial: v('whatsapp')),
                    FieldSpec('email', 'Email for alerts', kind: FieldKind.email, icon: Icons.mail_rounded, initial: v('email')),
                    FieldSpec('address', 'Office address', icon: Icons.location_on_rounded, initial: v('address')),
                    FieldSpec('city', 'City', icon: Icons.location_city_rounded, initial: v('city')),
                    FieldSpec('service_areas', 'Service areas (one per line)', kind: FieldKind.multiline, icon: Icons.map_rounded, initial: v('service_areas')),
                    FieldSpec('invoice_prefix', 'Invoice number prefix', icon: Icons.tag_rounded, initial: v('invoice_prefix')),
                    FieldSpec('due_days', 'Days to pay', kind: FieldKind.number, icon: Icons.timer_rounded, initial: v('due_days')),
                    FieldSpec('bill_lead_days', 'Make next bill … days before package ends', kind: FieldKind.number, icon: Icons.event_rounded, initial: v('bill_lead_days')),
                    FieldSpec('currency', 'Currency label', icon: Icons.currency_exchange_rounded, initial: v('currency')),
                    FieldSpec('payment_info', 'Payment instructions (one per line)', kind: FieldKind.multiline, icon: Icons.info_rounded, initial: v('payment_info')),
                    FieldSpec('invoice_note', 'Note on invoices', icon: Icons.notes_rounded, initial: v('invoice_note')),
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
