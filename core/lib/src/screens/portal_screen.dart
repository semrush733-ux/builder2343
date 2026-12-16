import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../api.dart';
import '../config.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/royal_button.dart';
import '../widgets/royal_emblem.dart';
import '../widgets/royal_wordmark.dart';
import 'login_screen.dart';

/// One page of the admin panel in the admin app's bottom menu.
class AdminTab {
  const AdminTab(this.label, this.icon, this.page);
  final String label;
  final IconData icon;
  final String page;
}

const _adminTabs = [
  AdminTab('Dashboard', Icons.space_dashboard_rounded, 'ri-dashboard'),
  AdminTab('Connections', Icons.router_rounded, 'ri-connections'),
  AdminTab('Payments', Icons.payments_rounded, 'ri-payments'),
  AdminTab('Invoices', Icons.receipt_long_rounded, 'ri-invoices'),
];

const _adminMore = [
  AdminTab('Add customer', Icons.person_add_alt_1_rounded, 'ri-add-customer'),
  AdminTab('Reports', Icons.insights_rounded, 'ri-reports'),
  AdminTab('Payment accounts', Icons.account_balance_wallet_rounded, 'ri-accounts'),
  AdminTab('Packages', Icons.speed_rounded, 'ri-packages'),
  AdminTab('Settings', Icons.settings_rounded, 'ri-settings'),
];

/// The signed-in part of the app: the website's customer account
/// (client app) or the Royal Internet admin panel (admin app) in a web view.
class PortalScreen extends StatefulWidget {
  const PortalScreen({super.key, required this.config, required this.token, required this.openUrl});

  final RoyalConfig config;
  final String token;

  /// One-time sign-in link from the website.
  final String openUrl;

  @override
  State<PortalScreen> createState() => _PortalScreenState();
}

class _PortalScreenState extends State<PortalScreen> {
  late final RoyalApi _api = RoyalApi(widget.config);
  late final RoyalStore _store = RoyalStore(widget.config.appParam);
  late final WebViewController _web = WebViewController();

  bool _ready = false;
  int _progress = 0;
  String? _error;
  String _page = 'ri-dashboard';
  DateTime? _lastReauth;
  bool _leaving = false;

  bool get _admin => widget.config.isAdmin;
  String get _host => widget.config.siteUri.host;
  String get _base => widget.config.siteUri.path; // e.g. "/" or "/site/"

  @override
  void initState() {
    super.initState();
    _setup();
  }

  Future<void> _setup() async {
    final ua = await _web.getUserAgent();
    await _web.setUserAgent('${ua ?? ''} ${widget.config.userAgentMark}'.trim());
    await _web.setJavaScriptMode(JavaScriptMode.unrestricted);
    await _web.setBackgroundColor(_admin ? const Color(0xFFF4F6FB) : RoyalColors.navy);
    await _web.setNavigationDelegate(
      NavigationDelegate(
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        onPageStarted: (_) {
          if (mounted) setState(() => _error = null);
        },
        onPageFinished: (_) {
          if (mounted) setState(() => _ready = true);
        },
        onUrlChange: (change) => _trackPage(change.url),
        onWebResourceError: (e) {
          if (e.isForMainFrame ?? true) {
            if (mounted) {
              setState(() => _error = 'Could not open the page. Please check your internet connection.');
            }
          }
        },
        onNavigationRequest: _onNavigation,
      ),
    );

    final platform = _web.platform;
    if (platform is AndroidWebViewController) {
      await platform.setOnShowFileSelector(_pickFiles);
      await platform.setMediaPlaybackRequiresUserGesture(true);
    }
    await _web.loadRequest(Uri.parse(widget.openUrl));
  }

  void _trackPage(String? url) {
    if (url == null || !_admin) return;
    final page = Uri.tryParse(url)?.queryParameters['page'];
    if (page != null && mounted && page != _page) setState(() => _page = page);
  }

  bool _onSite(Uri u) => u.host == _host;

  String _sitePath(Uri u) {
    final p = u.path;
    return p.startsWith(_base) ? '/${p.substring(_base.length)}' : p;
  }

  Future<NavigationDecision> _onNavigation(NavigationRequest request) async {
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;

    // Phone, WhatsApp, email, maps: open in their apps.
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      await _openOutside(uri);
      return NavigationDecision.prevent;
    }
    if (!request.isMainFrame) return NavigationDecision.navigate;
    if (!_onSite(uri)) {
      await _openOutside(uri);
      return NavigationDecision.prevent;
    }

    final path = _sitePath(uri);
    final action = uri.queryParameters['action'];

    if (path.startsWith('/account/logout') || (path.endsWith('wp-login.php') && action == 'logout')) {
      _logout();
      return NavigationDecision.prevent;
    }
    if (path.endsWith('wp-login.php') && (action == 'lostpassword' || action == 'rp' || action == 'resetpass')) {
      return NavigationDecision.navigate;
    }
    // The website asks for a login: the web session ended. Sign in again with the app token.
    if (path.startsWith('/account/login') || path.startsWith('/account/signup') || path.endsWith('wp-login.php')) {
      _reauth();
      return NavigationDecision.prevent;
    }
    return NavigationDecision.navigate;
  }

  Future<void> _openOutside(Uri uri) async {
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) _toast('No app found to open this link.');
    } catch (_) {
      if (mounted) _toast('No app found to open this link.');
    }
  }

  Future<void> _reauth({String to = ''}) async {
    final now = DateTime.now();
    if (_lastReauth != null && now.difference(_lastReauth!) < const Duration(seconds: 20)) {
      // Signing in again did not help: ask for the password.
      return _toLogin('Please log in again.');
    }
    _lastReauth = now;
    try {
      final s = await _api.session(widget.token, to: to);
      await _web.loadRequest(Uri.parse(s.openUrl));
    } on RoyalApiException catch (e) {
      if (e.isOffline) {
        if (mounted) setState(() => _error = e.message);
      } else {
        await _store.clear();
        _toLogin('Please log in again.');
      }
    }
  }

  Future<void> _openAdminPage(String page) async {
    setState(() => _page = page);
    await _web.loadRequest(widget.config.adminPage(page));
  }

  Future<void> _logout() async {
    if (_leaving) return;
    _leaving = true;
    await _api.logout(widget.token);
    await _store.clear();
    _toLogin('You have logged out.');
  }

  Future<void> _toLogin(String notice) async {
    _leaving = true;
    try {
      await WebViewCookieManager().clearCookies();
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => LoginScreen(config: widget.config, notice: notice)),
      (_) => false,
    );
  }

  /// Android: let the website's upload buttons (payment screenshots) pick a photo.
  Future<List<String>> _pickFiles(FileSelectorParams params) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: RoyalColors.navy,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_rounded, color: RoyalColors.gold),
              title: const Text('Choose from gallery', style: TextStyle(color: RoyalColors.ink)),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded, color: RoyalColors.gold),
              title: const Text('Take a photo', style: TextStyle(color: RoyalColors.ink)),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (source == null) return <String>[];
    try {
      final file = await ImagePicker().pickImage(source: source, imageQuality: 85, maxWidth: 2200);
      if (file == null) return <String>[];
      return <String>[Uri.file(file.path).toString()];
    } catch (_) {
      if (mounted) _toast('Could not open the photos. Please allow access in phone settings.');
      return <String>[];
    }
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _onBack() async {
    if (await _web.canGoBack()) {
      await _web.goBack();
    } else if (_admin && _page != 'ri-dashboard') {
      await _openAdminPage('ri-dashboard');
    } else {
      await SystemNavigator.pop();
    }
  }

  void _showMore() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: RoyalColors.navy,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.05,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (final t in _adminMore)
                    _MoreTile(
                      tab: t,
                      active: _page == t.page,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _openAdminPage(t.page);
                      },
                    ),
                  _MoreTile(
                    tab: const AdminTab('Refresh', Icons.refresh_rounded, ''),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _web.reload();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 14),
              RoyalButton(
                secondary: true,
                label: 'Log out',
                icon: Icons.logout_rounded,
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _logout();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tabIndex = _adminTabs.indexWhere((t) => t.page == _page);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: _admin ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: _admin ? const Color(0xFFF4F6FB) : RoyalColors.navy,
          appBar: _admin ? _adminBar() : null,
          body: SafeArea(
            top: !_admin,
            bottom: !_admin,
            child: Stack(
              children: [
                WebViewWidget(controller: _web),
                if (_progress < 100 && _ready)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: LinearProgressIndicator(
                      value: _progress / 100,
                      minHeight: 3,
                      backgroundColor: Colors.transparent,
                      color: RoyalColors.gold,
                    ),
                  ),
                if (!_ready) _Loading(admin: _admin),
                if (_error != null)
                  _ErrorPanel(
                    message: _error!,
                    onRetry: () {
                      setState(() => _error = null);
                      _ready ? _web.reload() : _reauth();
                    },
                  ),
              ],
            ),
          ),
          bottomNavigationBar: _admin
              ? NavigationBar(
                  backgroundColor: RoyalColors.navy,
                  indicatorColor: RoyalColors.gold,
                  selectedIndex: tabIndex < 0 ? _adminTabs.length : tabIndex,
                  labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                  onDestinationSelected: (i) => i == _adminTabs.length ? _showMore() : _openAdminPage(_adminTabs[i].page),
                  destinations: [
                    for (final t in _adminTabs)
                      NavigationDestination(
                        icon: Icon(t.icon, color: RoyalColors.muted),
                        selectedIcon: Icon(t.icon, color: RoyalColors.navy),
                        label: t.label,
                      ),
                    const NavigationDestination(
                      icon: Icon(Icons.grid_view_rounded, color: RoyalColors.muted),
                      selectedIcon: Icon(Icons.grid_view_rounded, color: RoyalColors.navy),
                      label: 'More',
                    ),
                  ],
                )
              : null,
        ),
      ),
    );
  }

  PreferredSizeWidget _adminBar() => AppBar(
        backgroundColor: RoyalColors.navy,
        foregroundColor: Colors.white,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        titleSpacing: 12,
        title: const Row(
          children: [
            RoyalEmblem(size: 26, admin: true, interactive: false),
            SizedBox(width: 2),
            RoyalWordmark(size: 15),
          ],
        ),
        actions: [
          IconButton(tooltip: 'Refresh', onPressed: () => _web.reload(), icon: const Icon(Icons.refresh_rounded)),
        ],
      );
}

class _MoreTile extends StatelessWidget {
  const _MoreTile({required this.tab, required this.onTap, this.active = false});

  final AdminTab tab;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF1B2A6B), Color(0xFF0E1645)],
            ),
            border: Border.all(color: active ? RoyalColors.gold : Colors.white.withValues(alpha: 0.1)),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 12, offset: const Offset(0, 6))],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(tab.icon, color: RoyalColors.gold, size: 28),
              const SizedBox(height: 8),
              Text(
                tab.label,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: const TextStyle(color: RoyalColors.ink, fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading({required this.admin});

  final bool admin;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: RoyalColors.navy,
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RoyalEmblem(size: 96, admin: admin, interactive: false),
          const SizedBox(height: 18),
          const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.4)),
          const SizedBox(height: 14),
          Text(admin ? 'Opening admin panel…' : 'Opening your account…', style: const TextStyle(color: RoyalColors.muted)),
        ],
      ),
    );
  }
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: RoyalColors.navy,
      padding: const EdgeInsets.all(28),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.wifi_off_rounded, color: RoyalColors.gold, size: 56),
          const SizedBox(height: 16),
          Text(message, textAlign: TextAlign.center, style: const TextStyle(color: RoyalColors.ink, height: 1.4, fontSize: 16)),
          const SizedBox(height: 22),
          SizedBox(width: 220, child: RoyalButton(label: 'Try again', icon: Icons.refresh_rounded, onPressed: onRetry)),
        ],
      ),
    );
  }
}
