import 'package:flutter/material.dart';

import '../app/ui.dart';
import '../theme.dart';
import '../widgets/royal_button.dart';
import '../widgets/royal_emblem.dart';
import '../widgets/royal_wordmark.dart';
import 'accounts_screen.dart';
import 'add_customer_screen.dart';
import 'admin_home.dart';
import 'packages_screen.dart';
import 'reports_screen.dart';
import 'settings_screen.dart';

/// Everything else: add customer, reports, packages, accounts, settings.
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
        const Center(child: RoyalEmblem(size: 70, admin: true, interactive: false)),
        const Center(child: RoyalWordmark(size: 20, subtitle: 'ADMIN PANEL')),
        const SizedBox(height: 22),
        TileGrid(
          ratio: 1.15,
          children: [
            _tile(Icons.person_add_rounded, 'Add customer', RoyalColors.gold, () => openAddCustomer(context, home)),
            _tile(Icons.insights_rounded, 'Reports', RoyalColors.blue, () => _push(context, ReportsScreen(session: s))),
            _tile(Icons.speed_rounded, 'Packages', RoyalColors.success, () => _push(context, PackagesScreen(session: s))),
            _tile(Icons.account_balance_wallet_rounded, 'Payment accounts', const Color(0xFFA78BFA), () => _push(context, AccountsScreen(session: s))),
            _tile(Icons.settings_rounded, 'Settings', RoyalColors.muted, () => _push(context, SettingsScreen(session: s))),
            _tile(Icons.auto_awesome_rounded, 'Make due bills now', const Color(0xFFFB923C), () async {
              final r = await runAction(context, () => s.post('admin/generate-bills'));
              if (r != null) home.refreshAll();
            }),
          ],
        ),
        const SizedBox(height: 20),
        RoyalButton(secondary: true, label: 'Log out', icon: Icons.logout_rounded, onPressed: home.logout),
        const SizedBox(height: 12),
        Text('Signed in as ${s.name} · app ${s.config.appVersion}', textAlign: TextAlign.center,
            style: const TextStyle(color: RoyalColors.muted, fontSize: 12)),
      ],
    );
  }

  Widget _tile(IconData icon, String label, Color color, VoidCallback onTap) {
    return StatTile(label: '', value: label, icon: icon, color: color, onTap: onTap);
  }
}
