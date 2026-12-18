import 'package:flutter/material.dart';

import '../app/ricons.dart';
import '../app/ui.dart';
import '../theme.dart';
import '../widgets/royal_emblem.dart';
import '../widgets/royal_wordmark.dart';
import 'accounts_screen.dart';
import 'add_customer_screen.dart';
import 'admin_home.dart';
import 'notify_screen.dart';
import 'packages_screen.dart';
import 'net_companies_screen.dart';
import 'reports_screen.dart';
import 'settings_screen.dart';

/// Everything else, as a grouped menu.
class MoreTab extends StatelessWidget {
  const MoreTab({super.key, required this.home});

  final AdminHomeState home;

  void _push(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page)).then((_) => home.refreshAll());
  }

  @override
  Widget build(BuildContext context) {
    final s = home.s;
    return PageList(
      children: [
        const Center(child: RoyalEmblem(size: 64, admin: true, interactive: false)),
        const Center(child: RoyalWordmark(size: 18, subtitle: 'ADMIN PANEL')),
        const SizedBox(height: 20),
        Section(
          title: 'Customers',
          child: Column(
            children: [
              MenuRow(
                icon: RI.personAdd,
                color: RoyalColors.blue,
                title: 'Add customer',
                subtitle: 'New or existing connection',
                onTap: () => openAddCustomer(context, home),
              ),
              MenuRow(
                icon: RI.bellRing,
                color: RoyalColors.orange,
                title: 'Send notification',
                subtitle: 'To all customers or one customer',
                onTap: () => _push(context, NotifyScreen(session: s)),
              ),
              MenuRow(
                icon: RI.alarm,
                color: RoyalColors.pink,
                title: 'Send today\'s bill reminders',
                subtitle: 'Bills due soon or late, one per customer a day',
                last: true,
                onTap: () async {
                  final ok = await confirmAsk(
                    context,
                    title: 'Send bill reminders now?',
                    message: 'Customers whose bill is due soon or late get a reminder in the app. They also get them every day automatically.',
                    yes: 'Send',
                  );
                  if (ok && context.mounted) await runAction(context, () => s.post('admin/reminders/run'));
                },
              ),
            ],
          ),
        ),
        Section(
          title: 'Business',
          child: Column(
            children: [
              MenuRow(
                icon: RI.insights,
                color: RoyalColors.violet,
                title: 'Reports',
                subtitle: 'Money collected and bills, month by month',
                onTap: () => _push(context, ReportsScreen(session: s)),
              ),
              MenuRow(
                icon: RI.speed,
                color: RoyalColors.success,
                title: 'Packages',
                subtitle: 'Speeds and monthly prices',
                onTap: () => _push(context, PackagesScreen(session: s)),
              ),
              MenuRow(
                icon: RI.locationCity,
                color: RoyalColors.sky,
                title: 'Net companies',
                subtitle: 'Wateen, Zong and others, with their logos',
                onTap: () => _push(context, NetCompaniesScreen(session: s)),
              ),
              MenuRow(
                icon: RI.accountBalanceWallet,
                color: RoyalColors.teal,
                title: 'Payment accounts',
                subtitle: 'Bank, JazzCash, Easypaisa, Raast',
                onTap: () => _push(context, AccountsScreen(session: s)),
              ),
              MenuRow(
                icon: RI.autoAwesome,
                color: RoyalColors.gold,
                title: 'Make due bills now',
                subtitle: 'Normally done automatically every hour',
                onTap: () async {
                  final r = await runAction(context, () => s.post('admin/generate-bills'));
                  if (r != null) home.refreshAll();
                },
              ),
              MenuRow(
                icon: RI.settings,
                color: RoyalColors.slate,
                title: 'Settings',
                subtitle: 'Business details, billing, reminders, emails',
                last: true,
                onTap: () => _push(context, SettingsScreen(session: s)),
              ),
            ],
          ),
        ),
        Section(
          child: MenuRow(
            icon: RI.logout,
            color: RoyalColors.danger,
            title: 'Log out',
            subtitle: s.name.isEmpty ? '' : 'Signed in as ${s.name}',
            last: true,
            onTap: home.logout,
          ),
        ),
        Text('Royal Net Admin ${s.config.appVersion}', textAlign: TextAlign.center,
            style: const TextStyle(color: RoyalColors.muted, fontSize: 12)),
      ],
    );
  }
}
