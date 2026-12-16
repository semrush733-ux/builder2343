import 'package:flutter/material.dart';

import '../app/json.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../theme.dart';
import '../widgets/royal_button.dart';
import 'bills_tab.dart';
import 'client_home.dart';
import 'home_tab.dart';

/// Current package, change requests and paying months ahead.
class PackageTab extends StatelessWidget {
  const PackageTab({super.key, required this.home, required this.session, required this.me});

  final ClientHomeState home;
  final RoyalAppSession session;
  final Json me;

  Future<void> _request(BuildContext context, Json pkg) async {
    final yes = await confirmAsk(
      context,
      title: 'Change to ${pkg.n('speed')} Mbps?',
      message: 'We will send your request to the Royal Net team. The new price (${pkg.money('price')}/month) starts from your next bill after we confirm.',
      yes: 'Send request',
    );
    if (!yes || !context.mounted) return;
    final r = await runAction(context, () => session.post('me/package-change', {'package_id': pkg.n('id')}));
    if (r != null) home.refreshAll();
  }

  Future<void> _cancelRequest(BuildContext context) async {
    final r = await runAction(context, () => session.post('me/package-change/cancel'));
    if (r != null) home.refreshAll();
  }

  Future<void> _topup(BuildContext context, int months) async {
    final r = await runAction(context, () => session.post('me/topup', {'months': months}));
    if (r != null && context.mounted) {
      home.refreshAll();
      await openInvoice(context, session, r.n('invoice_id'), home.refreshAll);
    }
  }

  @override
  Widget build(BuildContext context) {
    final conn = me.o('connection');
    final status = conn?.s('status') ?? '';
    if (conn == null || !(status == 'active' || status == 'suspended')) {
      return const PageList(
        children: [
          EmptyState(
            icon: Icons.speed_rounded,
            text: 'Your package details show here once your connection is active.',
          ),
        ],
      );
    }
    final requested = conn.o('requested_package');
    final packages = me.list('packages');
    final months = [for (final m in (me['topup_months'] as List? ?? const [])) if (m is num) m.toInt()];
    return PageList(
      children: [
        ConnectionCard(conn: conn),
        const SizedBox(height: 14),
        if (conn.texts('features').isNotEmpty)
          Section(
            title: 'Included',
            icon: Icons.star_rounded,
            child: Column(
              children: [
                for (final f in conn.texts('features'))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_rounded, color: RoyalColors.gold, size: 18),
                        const SizedBox(width: 10),
                        Expanded(child: Text(f, style: const TextStyle(color: RoyalColors.ink))),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (requested != null)
          Section(
            title: 'Change requested',
            icon: Icons.swap_vert_rounded,
            trailing: const StatusPill('pending', 'Waiting'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('You asked to move to ${requested.n('speed')} Mbps (${requested.money('price')}/month). Our team will confirm it.',
                    style: const TextStyle(color: RoyalColors.ink, height: 1.4)),
                const SizedBox(height: 12),
                RoyalButton(secondary: true, label: 'Cancel my request', icon: Icons.close_rounded, onPressed: () => _cancelRequest(context)),
              ],
            ),
          ),
        Section(
          title: 'Pay in advance',
          icon: Icons.event_repeat_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Make one bill for several months and pay it at once.',
                  style: TextStyle(color: RoyalColors.muted)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final m in months)
                    ActionChip(
                      label: Text('$m month${m == 1 ? '' : 's'}'),
                      backgroundColor: Colors.white.withValues(alpha: 0.07),
                      side: BorderSide(color: RoyalColors.gold.withValues(alpha: 0.5)),
                      labelStyle: const TextStyle(color: RoyalColors.goldLight, fontWeight: FontWeight.w800),
                      onPressed: () => _topup(context, m),
                    ),
                ],
              ),
            ],
          ),
        ),
        if (requested == null)
          Section(
            title: 'Change package',
            icon: Icons.swap_vert_rounded,
            child: Column(
              children: [
                for (final p in packages)
                  if (p.n('id') != conn.n('package_id'))
                    RoyalTile(
                      leading: IconDisc(p.n('speed') > conn.n('speed') ? Icons.trending_up_rounded : Icons.trending_down_rounded),
                      title: '${p.n('speed')} Mbps · ${p.s('name')}',
                      subtitle: '${p.money('price')}/month',
                      trailing: p.b('popular') ? const StatusPill('due', 'Popular') : null,
                      onTap: () => _request(context, p),
                    ),
              ],
            ),
          ),
      ],
    );
  }
}
