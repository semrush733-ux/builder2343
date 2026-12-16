import 'package:flutter/material.dart';

import '../app/json.dart';
import '../app/ricons.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../theme.dart';
import 'bills_tab.dart';

/// Notifications from Royal Net: messages, new bills, reminders, payments.
class NoticesScreen extends StatelessWidget {
  const NoticesScreen({super.key, required this.session, required this.onChanged});

  final RoyalAppSession session;
  final VoidCallback onChanged;

  static (String, Color) look(String type) {
    switch (type) {
      case 'reminder':
        return (RI.alarm, RoyalColors.pink);
      case 'bill':
        return (RI.receiptLong, RoyalColors.blue);
      case 'payment':
        return (RI.verified, RoyalColors.success);
      default:
        return (RI.campaign, RoyalColors.orange);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RoyalPage(
      title: 'Notifications',
      body: Loader(
        load: () async {
          final d = await session.get('me/notices');
          if (d.n('last_id') > 0) {
            try {
              await session.post('me/notices/seen', {'last_id': d.n('last_id')});
              onChanged();
            } catch (_) {}
          }
          return d;
        },
        builder: (ctx, d, reload) {
          final rows = d.list('notices');
          return PageList(
            children: [
              if (rows.isEmpty) const EmptyState(icon: RI.bell, text: 'No notifications yet.'),
              for (final n in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: n.n('invoice_id') > 0 ? () => openInvoice(context, session, n.n('invoice_id'), onChanged) : null,
                    child: Ink(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        color: Colors.white.withValues(alpha: n.b('unread') ? 0.1 : 0.05),
                        border: Border.all(
                          color: n.b('unread') ? RoyalColors.gold.withValues(alpha: 0.5) : Colors.white.withValues(alpha: 0.08),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          IconDisc(look(n.s('type')).$1, color: look(n.s('type')).$2, size: 42),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(n.s('title'),
                                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
                                    ),
                                    if (n.b('unread'))
                                      Container(
                                        width: 9,
                                        height: 9,
                                        decoration: const BoxDecoration(color: RoyalColors.gold, shape: BoxShape.circle),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(n.s('body'), style: const TextStyle(color: RoyalColors.ink, height: 1.4)),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Text(n.s('at'), style: const TextStyle(color: RoyalColors.muted, fontSize: 12)),
                                    const Spacer(),
                                    if (n.n('invoice_id') > 0)
                                      const Text('Open bill', style: TextStyle(color: RoyalColors.goldLight, fontSize: 12.5, fontWeight: FontWeight.w700)),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
