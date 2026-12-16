import 'package:flutter/material.dart';

import '../app/notifier.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../screens/login_screen.dart';
import 'admin_invoices_tab.dart';
import 'connections_tab.dart';
import 'dashboard_tab.dart';
import 'more_tab.dart';
import 'payments_tab.dart';
import '../app/ricons.dart';

/// Admin app after login: Dashboard, Connections, Payments, Bills, More.
class AdminHome extends StatefulWidget {
  const AdminHome({super.key, required this.session});

  final RoyalAppSession session;

  @override
  State<AdminHome> createState() => AdminHomeState();
}

class AdminHomeState extends State<AdminHome> {
  int _tab = 0;
  int paymentsToCheck = 0;
  bool _leaving = false;
  final dashboardKey = GlobalKey<LoaderState>();
  final connectionsKey = GlobalKey<ConnectionsTabState>();
  final paymentsKey = GlobalKey<PaymentsTabState>();
  final invoicesKey = GlobalKey<AdminInvoicesTabState>();

  RoyalAppSession get s => widget.session;

  @override
  void initState() {
    super.initState();
    s.onExpired = () => _toLogin('Please log in again.');
  }

  void _toLogin(String notice) {
    if (_leaving || !mounted) return;
    _leaving = true;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => LoginScreen(config: s.config, notice: notice)),
      (_) => false,
    );
  }

  Future<void> logout() async {
    final yes = await confirmAsk(context, title: 'Log out?', message: 'You will need your password to log in again.', yes: 'Log out');
    if (!yes) return;
    await RoyalNotifier.stop(s);
    await s.logout();
    _toLogin('You have logged out.');
  }

  /// Data changed somewhere: refresh all lists.
  void refreshAll() {
    dashboardKey.currentState?.reload();
    connectionsKey.currentState?.reload();
    paymentsKey.currentState?.reload();
    invoicesKey.currentState?.reload();
  }

  void setPaymentsToCheck(int n) {
    if (n != paymentsToCheck && mounted) setState(() => paymentsToCheck = n);
  }

  /// Open the Connections tab with a filter.
  void showConnections(String status) {
    setState(() => _tab = 1);
    connectionsKey.currentState?.setStatus(status);
  }

  void goTo(int tab) => setState(() => _tab = tab);

  @override
  Widget build(BuildContext context) {
    const titles = ['Dashboard', 'Connections', 'Payments', 'Bills', 'More'];
    return RoyalPage(
      title: titles[_tab],
      actions: [
        IconButton(tooltip: 'Refresh', onPressed: refreshAll, icon: const RIcon(RI.refresh)),
      ],
      bottom: RoyalNavBar(
        index: _tab,
        onTap: goTo,
        items: [
          (RI.spaceDashboard, 'Dashboard', 0),
          (RI.router, 'Connections', 0),
          (RI.payments, 'Payments', paymentsToCheck),
          (RI.receiptLong, 'Bills', 0),
          (RI.gridView, 'More', 0),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          DashboardTab(home: this),
          ConnectionsTab(key: connectionsKey, home: this),
          PaymentsTab(key: paymentsKey, home: this),
          AdminInvoicesTab(key: invoicesKey, home: this),
          MoreTab(home: this),
        ],
      ),
    );
  }
}
