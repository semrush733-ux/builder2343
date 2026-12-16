import 'package:flutter/material.dart';

import '../app/json.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../theme.dart';
import '../app/ricons.dart';

/// Money and bills for one month.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, required this.session});

  final RoyalAppSession session;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  final _loader = GlobalKey<LoaderState>();

  String get _ym => '${_month.year}-${_month.month.toString().padLeft(2, '0')}';

  void _shift(int by) {
    final next = DateTime(_month.year, _month.month + by);
    final now = DateTime.now();
    if (next.isAfter(DateTime(now.year, now.month))) return;
    setState(() => _month = next);
    _loader.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return RoyalPage(
      title: 'Reports',
      body: Loader(
        key: _loader,
        load: () => widget.session.get('admin/reports', query: {'month': _ym}),
        builder: (ctx, d, reload) {
          final made = d.o('made') ?? const <String, dynamic>{};
          final got = d.o('collected') ?? const <String, dynamic>{};
          final open = d.o('open') ?? const <String, dynamic>{};
          return PageList(
            children: [
              Row(
                children: [
                  IconButton(onPressed: () => _shift(-1), icon: const RIcon(RI.chevronLeft, color: Colors.white, size: 30)),
                  Expanded(
                    child: Text(d.s('month_label'), textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
                  ),
                  IconButton(onPressed: () => _shift(1), icon: const RIcon(RI.chevronRight, color: Colors.white, size: 30)),
                ],
              ),
              const SizedBox(height: 10),
              TileGrid(
                children: [
                  StatTile(label: 'Collected', value: got.money('total'), sub: '${got.n('count')} payments', icon: RI.savings, color: RoyalColors.success),
                  StatTile(label: 'Bills made', value: made.money('total'), sub: '${made.n('count')} bills', icon: RI.receiptLong, color: RoyalColors.blue),
                  StatTile(label: 'Of these, paid', value: made.money('paid_total'), sub: '${made.n('paid_count')} bills', icon: RI.verified, color: RoyalColors.success),
                  StatTile(label: 'Of these, unpaid', value: made.money('unpaid_total'), sub: '${made.n('unpaid_count')} bills', icon: RI.pendingActions),
                  StatTile(label: 'All open bills', value: open.money('total'), sub: '${open.n('count')} bills', icon: RI.accountBalance, color: RoyalColors.danger),
                  StatTile(label: 'New connections', value: '${d.n('new_connections')}', icon: RI.router, color: const Color(0xFFA78BFA)),
                ],
              ),
              const SizedBox(height: 16),
              Section(title: '6 months', icon: RI.barChart, child: TrendChart(points: d.list('trend'))),
              if (d.list('by_method').isNotEmpty)
                Section(
                  title: 'By payment way',
                  icon: RI.payments,
                  child: Column(children: [for (final m in d.list('by_method')) InfoRow('${m.s('label')} (${m.n('count')})', m.money('total'), strong: true)]),
                ),
              if (d.list('by_account').isNotEmpty)
                Section(
                  title: 'By account',
                  icon: RI.accountBalanceWallet,
                  child: Column(children: [for (final m in d.list('by_account')) InfoRow('${m.s('label')} (${m.n('count')})', m.money('total'))]),
                ),
            ],
          );
        },
      ),
    );
  }
}
