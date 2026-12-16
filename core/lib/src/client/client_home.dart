import 'package:flutter/material.dart';

import '../app/json.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../screens/login_screen.dart';
import 'bills_tab.dart';
import 'home_tab.dart';
import 'package_tab.dart';
import 'profile_tab.dart';

/// Customer app after login: Home, Package, Bills, Profile.
class ClientHome extends StatefulWidget {
  const ClientHome({super.key, required this.session});

  final RoyalAppSession session;

  @override
  State<ClientHome> createState() => ClientHomeState();
}

class ClientHomeState extends State<ClientHome> {
  int _tab = 0;
  final _homeKey = GlobalKey<LoaderState>();
  final _packageKey = GlobalKey<LoaderState>();
  final _billsKey = GlobalKey<BillsTabState>();
  bool _leaving = false;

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
    await s.logout();
    _toLogin('You have logged out.');
  }

  /// Something changed (payment sent, package requested): refresh every tab.
  void refreshAll() {
    _homeKey.currentState?.reload();
    _packageKey.currentState?.reload();
    _billsKey.currentState?.reload();
  }

  void goTo(int tab) => setState(() => _tab = tab);

  @override
  Widget build(BuildContext context) {
    const titles = ['Royal Net', 'My Package', 'Bills', 'Profile'];
    return RoyalPage(
      title: titles[_tab],
      actions: [
        if (_tab == 0)
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => _homeKey.currentState?.reload(),
            icon: const Icon(Icons.refresh_rounded),
          ),
      ],
      bottom: RoyalNavBar(
        index: _tab,
        onTap: goTo,
        items: const [
          (Icons.home_rounded, 'Home', 0),
          (Icons.speed_rounded, 'Package', 0),
          (Icons.receipt_long_rounded, 'Bills', 0),
          (Icons.person_rounded, 'Profile', 0),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          Loader(
            key: _homeKey,
            load: () => s.get('me'),
            builder: (ctx, me, reload) => HomeTab(home: this, session: s, me: me),
          ),
          Loader(
            key: _packageKey,
            load: () => s.get('me'),
            builder: (ctx, me, reload) => PackageTab(home: this, session: s, me: me),
          ),
          BillsTab(key: _billsKey, home: this, session: s),
          Loader(
            load: () => s.get('me'),
            builder: (ctx, me, reload) => ProfileTab(home: this, session: s, me: me, reload: reload),
          ),
        ],
      ),
    );
  }
}

/// First name for greetings.
String firstName(Json me) {
  final name = me.o('user')?.s('name') ?? '';
  final parts = name.trim().split(RegExp(r'\s+'));
  return parts.isEmpty ? '' : parts.first;
}
