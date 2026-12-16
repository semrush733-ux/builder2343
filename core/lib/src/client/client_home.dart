import 'package:flutter/material.dart';

import '../app/json.dart';
import '../app/notifier.dart';
import '../app/session.dart';
import '../app/ui.dart';
import '../screens/login_screen.dart';
import 'bills_tab.dart';
import 'home_tab.dart';
import 'notices_screen.dart';
import 'package_tab.dart';
import 'profile_tab.dart';
import '../app/ricons.dart';

/// Customer app after login: Home, Package, Bills, Profile.
class ClientHome extends StatefulWidget {
  const ClientHome({super.key, required this.session});

  final RoyalAppSession session;

  @override
  State<ClientHome> createState() => ClientHomeState();
}

class ClientHomeState extends State<ClientHome> with WidgetsBindingObserver {
  int _tab = 0;
  final _homeKey = GlobalKey<LoaderState>();
  final _packageKey = GlobalKey<LoaderState>();
  final _billsKey = GlobalKey<BillsTabState>();
  bool _leaving = false;
  int _unread = 0;

  RoyalAppSession get s => widget.session;

  @override
  void initState() {
    super.initState();
    s.onExpired = () => _toLogin('Please log in again.');
    WidgetsBinding.instance.addObserver(this);
    RoyalNotifier.start(
      s,
      onArrive: () {
        _checkNotices();
        refreshAll();
      },
      onOpen: () {
        if (mounted) _openNotices();
      },
    ).then((_) => _checkNotices());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkNotices();
      refreshAll();
    }
  }

  Future<void> _checkNotices() async {
    try {
      final n = await RoyalNotifier.check(s.config);
      if (mounted) setState(() => _unread = n);
    } catch (_) {}
  }

  void _openNotices() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => NoticesScreen(
        session: s,
        onChanged: () {
          if (mounted) setState(() => _unread = 0);
          refreshAll();
        },
      ),
    ));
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

  /// The customer deleted their account: forget everything on this phone.
  Future<void> accountDeleted() async {
    try {
      await RoyalNotifier.stop(s);
    } catch (_) {}
    try {
      await s.store.clear();
    } catch (_) {}
    _toLogin('Your account has been deleted.');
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
        IconButton(
          tooltip: 'Notifications',
          onPressed: _openNotices,
          icon: Badge(
            isLabelVisible: _unread > 0,
            label: Text('$_unread'),
            child: const RIcon(RI.bell),
          ),
        ),
      ],
      bottom: RoyalNavBar(
        index: _tab,
        onTap: goTo,
        items: const [
          (RI.home, 'Home', 0),
          (RI.speed, 'Package', 0),
          (RI.receiptLong, 'Bills', 0),
          (RI.person, 'Profile', 0),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          Loader(
            key: _homeKey,
            cacheKey: 'me',
            load: () => s.get('me'),
            builder: (ctx, me, reload) => HomeTab(home: this, session: s, me: me),
          ),
          Loader(
            key: _packageKey,
            cacheKey: 'me',
            load: () => s.get('me'),
            builder: (ctx, me, reload) => PackageTab(home: this, session: s, me: me),
          ),
          BillsTab(key: _billsKey, home: this, session: s),
          Loader(
            cacheKey: 'me',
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
