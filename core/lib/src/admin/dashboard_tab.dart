import 'package:flutter/material.dart';

import '../app/json.dart';
import '../app/ui.dart';
import '../theme.dart';
import 'add_customer_screen.dart';
import 'admin_home.dart';
import 'connection_screen.dart';

/// Money this month, what needs attention, and the last six months.
class DashboardTab extends StatelessWidget {
  const DashboardTab({super.key, required this.home});

  final AdminHomeState home;

  @override
  Widget build(BuildContext context) {
    final s = home.s;
    return Loader(
      key: home.dashboardKey,
      load: () async {
        final d = await s.get('admin/dashboard');
        home.setPaymentsToCheck(d.o('stats')?.n('payments_to_check') ?? 0);
        return d;
      },
      builder: (ctx, d, reload) {
        final st = d.o('stats') ?? const <String, dynamic>{};
        final counts = d.o('counts') ?? const <String, dynamic>{};
        final unpaid = st.o('unpaid') ?? const <String, dynamic>{};
        final overdue = st.o('overdue') ?? const <String, dynamic>{};
        return PageList(
          children: [
            Text('Assalam o Alaikum, ${d.o('admin')?.s('name') ?? ''}',
                style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
            Text(d.s('month'), style: const TextStyle(color: RoyalColors.muted)),
            const SizedBox(height: 16),
            TileGrid(
              children: [
                StatTile(label: 'Collected this month', value: st.money('collected_month'), icon: Icons.savings_rounded, color: RoyalColors.success),
                StatTile(label: 'Billed this month', value: st.money('billed_month'), icon: Icons.receipt_long_rounded, color: RoyalColors.blue),
                StatTile(
                  label: 'Unpaid bills',
                  value: unpaid.money('total'),
                  sub: '${unpaid.n('count')} bills',
                  icon: Icons.pending_actions_rounded,
                  onTap: () => home.goTo(3),
                ),
                StatTile(
                  label: 'Overdue',
                  value: overdue.money('total'),
                  sub: '${overdue.n('count')} bills',
                  icon: Icons.warning_rounded,
                  color: RoyalColors.danger,
                  onTap: () => home.goTo(3),
                ),
                StatTile(
                  label: 'Payments to check',
                  value: '${st.n('payments_to_check')}',
                  icon: Icons.fact_check_rounded,
                  color: const Color(0xFFA78BFA),
                  onTap: () => home.goTo(2),
                ),
                StatTile(
                  label: 'New requests',
                  value: '${counts.n('pending')}',
                  icon: Icons.person_add_alt_1_rounded,
                  color: RoyalColors.gold,
                  onTap: () => home.showConnections('pending'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Section(
              title: 'Connections',
              icon: Icons.router_rounded,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in const [
                    ('active', 'Active'),
                    ('pending', 'Pending'),
                    ('suspended', 'Suspended'),
                    ('changes', 'Change requests'),
                    ('cancelled', 'Cancelled'),
                  ])
                    ActionChip(
                      avatar: CircleAvatar(
                        backgroundColor: StatusPill.colorOf(c.$1 == 'changes' ? 'review' : c.$1),
                        child: Text('${counts.n(c.$1)}',
                            style: const TextStyle(fontSize: 11, color: RoyalColors.navy, fontWeight: FontWeight.w900)),
                      ),
                      label: Text(c.$2),
                      backgroundColor: Colors.white.withValues(alpha: 0.06),
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
                      labelStyle: const TextStyle(color: RoyalColors.ink, fontWeight: FontWeight.w700),
                      onPressed: () => home.showConnections(c.$1),
                    ),
                ],
              ),
            ),
            Section(
              title: 'Last 6 months',
              icon: Icons.bar_chart_rounded,
              child: TrendChart(points: d.list('trend')),
            ),
            if (d.list('pending').isNotEmpty)
              Section(
                title: 'New connection requests',
                icon: Icons.person_add_alt_1_rounded,
                child: Column(
                  children: [
                    for (final c in d.list('pending'))
                      RoyalTile(
                        leading: const IconDisc(Icons.person_rounded),
                        title: c.s('name'),
                        subtitle: '${c.s('phone')} · ${c.n('speed')} Mbps · ${c.s('area')}',
                        onTap: () => openConnection(context, home, c.n('id')),
                      ),
                  ],
                ),
              ),
            if (d.list('expiring').isNotEmpty)
              Section(
                title: 'Bills due in 3 days',
                icon: Icons.alarm_rounded,
                child: Column(
                  children: [
                    for (final e in d.list('expiring'))
                      RoyalTile(
                        leading: const IconDisc(Icons.alarm_rounded, color: Color(0xFFFB923C)),
                        title: '${e.s('name')} · ${e.money('amount')}',
                        subtitle: '${e.s('phone')} · due ${e.date('due_date')}',
                        onTap: () => openConnection(context, home, e.n('subscription_id')),
                      ),
                  ],
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: QuickAction(
                    icon: Icons.person_add_rounded,
                    label: 'Add customer',
                    onTap: () => openAddCustomer(context, home),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: QuickAction(
                    icon: Icons.auto_awesome_rounded,
                    label: 'Make due bills now',
                    onTap: () async {
                      final r = await runAction(context, () => s.post('admin/generate-bills'));
                      if (r != null) home.refreshAll();
                    },
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
