import 'package:flutter/material.dart';

import '../app/action_form.dart';
import '../app/json.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../app/ricons.dart';
import '../theme.dart';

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
                title: 'Instant notifications (Firebase)',
                icon: RI.bellRing,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        StatusPill(st.b('push_ready') ? 'active' : 'pending', st.b('push_ready') ? 'Set up' : 'Not set up'),
                        const Spacer(),
                        TextButton(
                          onPressed: () => runAction(context, () => session.post('admin/push-test')),
                          child: const Text('Test Firebase', style: TextStyle(color: RoyalColors.goldLight, fontWeight: FontWeight.w800)),
                        ),
                      ],
                    ),
                    if (st.s('push_error').isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text('Last error: ${st.s('push_error')}', style: const TextStyle(color: RoyalColors.danger, fontSize: 12.5)),
                      ),
                  ],
                ),
              ),
              Section(
                title: 'WhatsApp alerts for new payments',
                icon: RI.chat,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        StatusPill(st.b('wa_alert_ready') ? 'active' : 'pending', st.b('wa_alert_ready') ? 'Set up' : 'Not set up'),
                        const Spacer(),
                        TextButton(
                          onPressed: () => runAction(context, () => session.post('admin/wa-alert-test')),
                          child: const Text('Send test', style: TextStyle(color: RoyalColors.goldLight, fontWeight: FontWeight.w800)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      '1. Get an API key at textmebot.com and link your WhatsApp there.\n'
                      '2. Choose TextMeBot below, put the number that should get the alerts and the API key, and save.\n'
                      '3. Press "Send test".',
                      style: TextStyle(color: RoyalColors.muted, height: 1.45, fontSize: 13),
                    ),
                  ],
                ),
              ),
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
                    FieldSpec('fcm_api_key', 'Firebase: Android app API key', icon: RI.key, initial: v('fcm_api_key')),
                    FieldSpec('fcm_app_id', 'Firebase: Android app ID', icon: RI.tag, initial: v('fcm_app_id')),
                    FieldSpec('fcm_sender_id', 'Firebase: Sender ID (project number)', kind: FieldKind.number, icon: RI.numbers, initial: v('fcm_sender_id')),
                    const FieldSpec('fcm_service_account', 'Firebase: service account key (paste JSON, empty = keep)', kind: FieldKind.multiline, icon: RI.lock),
                    FieldSpec('email_alerts', 'Email me about requests and payments', kind: FieldKind.toggle, initial: on('email_alerts')),
                    FieldSpec('wa_alert_provider', 'WhatsApp service', kind: FieldKind.picker, icon: RI.chat,
                        options: const [('textmebot', 'TextMeBot'), ('callmebot', 'CallMeBot')], initial: v('wa_alert_provider').isEmpty ? 'textmebot' : v('wa_alert_provider')),
                    FieldSpec('wa_alert_phone', 'WhatsApp alerts to my number', kind: FieldKind.phone, icon: RI.chat, initial: v('wa_alert_phone')),
                    FieldSpec('wa_alert_apikey', st.b('wa_alert_ready') ? 'WhatsApp API key (saved, empty = keep)' : 'WhatsApp API key', icon: RI.key),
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
