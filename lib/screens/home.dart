import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../i18n.dart';
import '../backend.dart';
import '../country.dart';
import '../m3u.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets.dart';
import '../xtream.dart';
import 'browse.dart';
import 'catchup.dart';
import 'device.dart';
import 'login.dart';
import '../speedtest.dart';
import 'playlists.dart';
import 'settings.dart';
import 'update_web.dart' if (dart.library.io) 'update.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String formatDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.api, this.account});

  final Source api;
  final XAccount? account;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  XAccount? _account;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    _account = widget.account;
    log('screen=home');
    Backend.changes.addListener(_onBackendChange);
    if (_account == null) _refreshAccount();
  }

  /// On a normal start the saved login is used straight away and checked in
  /// the background, so the home screen appears without waiting.
  Future<void> _refreshAccount() async {
    try {
      final account = await widget.api.login();
      if (!mounted) return;
      setState(() {
        _account = account;
        _offline = false;
      });
    } on XtreamAuthException catch (e) {
      await Store.logout();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => LoginScreen(message: e.message)),
        (_) => false,
      );
    } catch (_) {
      if (mounted) setState(() => _offline = true);
    }
  }

  void _open(XKind kind) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => BrowseScreen(api: widget.api, kind: kind)));
  }

  /// The country picker at the top: Live TV then shows that country's channels only
  /// (movies and series stay worldwide). "All countries" shows everything.
  Future<void> _chooseCountry() async {
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: C.panel,
        insetPadding: const EdgeInsets.symmetric(horizontal: 120, vertical: 40),
        child: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
                child: Row(
                  children: [
                    const Icon(Icons.public_rounded, color: C.accent),
                    const SizedBox(width: 10),
                    Text(t('Choose your country'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Text(
                  t('Live TV shows only this country. Movies and series stay worldwide.'),
                  style: const TextStyle(fontSize: 12.5, color: C.dim),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  children: [
                    _countryRow(ctx, '', t('All countries')),
                    for (final c in kCountries) _countryRow(ctx, c.code, c.name),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    Store.setCountry(picked);
    setState(() {});
  }

  Widget _countryRow(BuildContext ctx, String code, String name) {
    final on = Store.country == code;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: TvFocus(
        autofocus: on,
        selected: on,
        color: C.card,
        radius: 8,
        onTap: () => Navigator.of(ctx).pop(code),
        child: SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                SizedBox(
                  width: 30,
                  child: code.isEmpty ? const Icon(Icons.public_rounded, size: 20, color: C.dim) : CountryFlag(code, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(name, style: TextStyle(fontSize: 15, fontWeight: on ? FontWeight.w800 : FontWeight.w500))),
                if (on) const Icon(Icons.check_circle_rounded, size: 20, color: C.accent),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openCatchup() {
    final api = widget.api;
    if (api is XtreamApi) {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CatchupScreen(api: api)));
      return;
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: C.panel,
        title: const Text('Catch Up'),
        content: const Text(
          'Catch Up works with Xtream accounts, where the server keeps recordings of past programmes. '
          'An M3U playlist link does not carry recordings.',
          style: TextStyle(height: 1.45),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK', style: TextStyle(color: C.accent))),
        ],
      ),
    );
  }

  /// "Playlists" above the tiles: shows the lists on this device's account
  /// (added on the website) and switches to the chosen one.
  Future<void> _choosePlaylist() async {
    final choice = await Navigator.of(context).push<BPlaylist>(
        MaterialPageRoute(builder: (_) => PlaylistsScreen(current: widget.api.label)));
    if (choice == null || !mounted) return;

    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        duration: const Duration(seconds: 20),
        behavior: SnackBarBehavior.floating,
        width: 360,
        content: Text('Loading "${choice.name}"…', textAlign: TextAlign.center),
      ));
    try {
      final Source source;
      final XAccount account;
      if (choice.isXtream) {
        final api = XtreamApi(parseServerInput(choice.url).server, choice.username, choice.password);
        account = await api.login();
        await Store.saveSession(api.server, api.username, api.password);
        source = api;
      } else {
        final src = M3uSource(choice.url, epgUrl: choice.epgUrl);
        account = await src.login();
        await Store.saveM3uSession(choice.url, epgUrl: choice.epgUrl);
        source = src;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      log('playlist switch ok');
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => HomeScreen(api: source, account: account)),
        (_) => false,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(
          duration: const Duration(seconds: 4),
          behavior: SnackBarBehavior.floating,
          width: 420,
          content: Text(friendlyError(e), textAlign: TextAlign.center),
        ));
    }
  }

  void _showDevice() => showDeviceDialog(context);

  void _showUpdate() {
    final update = Backend.update;
    if (update != null) showUpdateDialog(context, update);
  }

  void _onBackendChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    Backend.changes.removeListener(_onBackendChange);
    super.dispose();
  }

  Future<void> _logout() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: C.panel,
        title: const Text('Sign out?'),
        content: const Text('You will need your login details to sign in again.'),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Sign out')),
        ],
      ),
    );
    if (yes != true) return;
    await Store.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  String get _accountLine {
    final a = _account;
    if (a == null) return _offline ? 'No connection to the server' : '';
    if (a.note.isNotEmpty) return a.note;
    final parts = <String>[
      if (a.isTrial) 'Trial',
      a.expires == null ? 'No expiry date' : 'Valid until ${formatDate(a.expires!)}',
    ];
    return parts.join('  ·  ');
  }

  /// Back on the home screen asks before leaving, so one press of Back never closes the app by mistake.
  Future<void> _confirmExit() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: C.panel,
        title: Text(t('Exit Cloud Player?')),
        content: Text(t('Do you want to close the app?'), style: const TextStyle(height: 1.4)),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(t('Stay'), style: const TextStyle(color: C.accent, fontWeight: FontWeight.w800)),
          ),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(t('Exit'))),
        ],
      ),
    );
    if (leave == true) SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExit();
      },
      child: _homeBody(context),
    );
  }

  Widget _homeBody(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Faded entertainment picture far behind everything...
          Opacity(
            opacity: Store.wallpaper == 0 ? 0.42 : 0.9,
            child: Image.asset(
              wallpaperAsset(Store.wallpaper),
              fit: BoxFit.cover,
              alignment: Alignment.center,
              filterQuality: FilterQuality.low,
              errorBuilder: (_, __, ___) => const SizedBox(),
            ),
          ),
          // ...softened towards the edges so the tiles and text stay easy to read...
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0, -0.1),
                radius: 1.05,
                colors: [Color(0x330A0C10), Color(0xE60A0C10)],
              ),
            ),
          ),
          // ...and a large, very faint "Cloud Player" behind the tiles.
          const IgnorePointer(
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 30),
                  child: Text(
                    'Cloud Player',
                    style: TextStyle(
                      fontSize: 190,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -6,
                      color: Color(0x14FFFFFF),
                    ),
                  ),
                ),
              ),
            ),
          ),
          _homeContent(),
          // Gentle winter snow drifting down over everything (never takes focus or touches).
          const SnowFall(),
        ],
      ),
    );
  }

  Widget _homeContent() {
    return Padding(
        padding: const EdgeInsets.fromLTRB(44, 26, 44, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Logo(size: 30),
                const SizedBox(width: 16),
                TvFocus(
                  onTap: _choosePlaylist,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.playlist_play_rounded, size: 18, color: C.dim),
                        const SizedBox(width: 8),
                        Text(t('Playlists'), style: const TextStyle(fontSize: 14)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TvFocus(
                  // Language or wallpaper may have changed: redraw when the customer comes back.
                  onTap: () => Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => SettingsScreen(api: widget.api)))
                      .then((_) {
                    if (mounted) setState(() {});
                  }),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.settings_rounded, size: 18, color: C.dim),
                        const SizedBox(width: 8),
                        Text(t('Settings'), style: const TextStyle(fontSize: 14)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TvFocus(
                  onTap: () => showSpeedTest(context),
                  child: const Padding(
                    padding: EdgeInsets.all(8),
                    child: Icon(Icons.speed_rounded, size: 20, color: C.dim),
                  ),
                ),
                const SizedBox(width: 8),
                TvFocus(
                  onTap: _chooseCountry,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (Store.country.isEmpty)
                          const Icon(Icons.public_rounded, size: 18, color: C.dim)
                        else
                          CountryFlag(Store.country, size: 18),
                        const SizedBox(width: 8),
                        Text(Store.country.isEmpty ? t('All countries') : countryName(Store.country),
                            style: const TextStyle(fontSize: 14)),
                        const SizedBox(width: 4),
                        const Icon(Icons.arrow_drop_down_rounded, size: 20, color: C.dim),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                const Clock(),
                Container(
                  width: 1,
                  height: 34,
                  margin: const EdgeInsets.symmetric(horizontal: 20),
                  color: const Color(0xFF2A303C),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(widget.api.label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    if (_accountLine.isNotEmpty)
                      Text(_accountLine,
                          style: TextStyle(fontSize: 13, color: _offline && _account == null ? C.danger : C.dim)),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 22),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 290),
                  child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _BigTile(
                      autofocus: true,
                      order: 0,
                      icon: Icons.live_tv_rounded,
                      art: 'assets/tiles/live.jpg',
                      title: t('Live TV'),
                      subtitle: t('Channels and TV guide'),
                      colors: const [Color(0xFF0B2A33), Color(0xFF070B0F)],
                      onTap: () => _open(XKind.live),
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: _BigTile(
                      order: 1,
                      icon: Icons.movie_rounded,
                      art: 'assets/tiles/movies.png',
                      title: t('Movies'),
                      subtitle: t('Films on demand'),
                      colors: const [Color(0xFF0E2A3A), Color(0xFF0B1319)],
                      onTap: () => _open(XKind.vod),
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: _BigTile(
                      order: 2,
                      icon: Icons.video_library_rounded,
                      art: 'assets/tiles/series.png',
                      title: t('Series'),
                      subtitle: t('Seasons and episodes'),
                      colors: const [Color(0xFF2A1238), Color(0xFF120B17)],
                      onTap: () => _open(XKind.series),
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: _BigTile(
                      order: 3,
                      icon: Icons.history_rounded,
                      art: 'assets/tiles/catchup.png',
                      title: t('Catch Up'),
                      subtitle: t('Replay past TV'),
                      colors: const [Color(0xFF0F2E1C), Color(0xFF0A130D)],
                      onTap: _openCatchup,
                    ),
                  ),
                ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                if (Backend.deviceId.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xCC11141B),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: const Color(0x22FFFFFF)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.tv_rounded, size: 15, color: C.accent),
                        const SizedBox(width: 8),
                        Text('${t('Device ID')}  ', style: const TextStyle(fontSize: 12.5, color: C.dim)),
                        Text(Backend.deviceId,
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, letterSpacing: 0.5)),
                        if (Backend.pairingCode.isNotEmpty) ...[
                          Container(
                              width: 1, height: 14, margin: const EdgeInsets.symmetric(horizontal: 12), color: C.dim),
                          Text('${t('Device Key')}  ', style: const TextStyle(fontSize: 12.5, color: C.dim)),
                          Text(Backend.pairingCode,
                              style: const TextStyle(
                                  fontSize: 13.5, fontWeight: FontWeight.w800, color: C.accent, letterSpacing: 0.5)),
                        ],
                      ],
                    ),
                  ),
                const Spacer(),
                const SizedBox(width: 12),
                if (Backend.updateAvailable) ...[
                  TvFocus(
                    color: C.accent,
                    focusBorder: Colors.white,
                    onTap: _showUpdate,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.system_update_rounded, size: 17, color: Colors.black),
                          const SizedBox(width: 8),
                          Text(t('Update'),
                              style: const TextStyle(fontSize: 14, color: Colors.black, fontWeight: FontWeight.w800)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                TvFocus(
                  onTap: _showDevice,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.qr_code_2_rounded, size: 17, color: C.dim),
                        const SizedBox(width: 8),
                        Text(
                          Backend.statusLine.isEmpty ? t('My device') : '${t('My device')}  ·  ${Backend.statusLine}',
                          style: const TextStyle(fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                TvFocus(
                  onTap: _logout,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.logout_rounded, size: 17, color: C.dim),
                        const SizedBox(width: 8),
                        Text(t('Sign out'), style: const TextStyle(fontSize: 14)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
  }
}

class _BigTile extends StatefulWidget {
  const _BigTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.colors,
    required this.onTap,
    this.autofocus = false,
    this.order = 0,
    this.art,
  });

  /// Picture that fills the box (assets/tiles/...); without one the box shows its icon.
  final String? art;
  final int order;
  final IconData icon;
  final String title;
  final String subtitle;
  final List<Color> colors;
  final VoidCallback onTap;
  final bool autofocus;

  @override
  State<_BigTile> createState() => _BigTileState();
}

/// The box the remote is on leans a little towards the viewer (a light 3D tilt) and grows a
/// touch; the others stand straight.
class _BigTileState extends State<_BigTile> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (f) => setState(() => _focused = f),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: _focused ? 1 : 0),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) {
          final m = Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateX(0.06 * t)
            ..rotateY(-0.14 * t)
            ..scaleByDouble(1 + 0.04 * t, 1 + 0.04 * t, 1, 1);
          return Transform(alignment: Alignment.center, transform: m, child: child);
        },
        child: TvFocus(
          autofocus: widget.autofocus,
          radius: 18,
          color: widget.colors.last,
          onTap: widget.onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: widget.colors),
            ),
            padding: widget.art == null ? const EdgeInsets.all(26) : EdgeInsets.zero,
            child: widget.art == null
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _FloatIcon(icon: widget.icon, order: widget.order),
                      const Spacer(),
                      Text(widget.title, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text(widget.subtitle, style: const TextStyle(fontSize: 14, color: C.dim)),
                    ],
                  )
                : ClipRRect(
                    borderRadius: BorderRadius.circular(15),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // The picture fills the box and rises into place once, when the screen opens.
                        Positioned.fill(
                          bottom: 62,
                          child: _ArtIn(order: widget.order, child: Padding(
                            padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
                            child: Image.asset(widget.art!, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
                          )),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(22, 26, 22, 16),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Colors.transparent, Color(0xE6000000)],
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(widget.title, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                                const SizedBox(height: 2),
                                Text(widget.subtitle, style: const TextStyle(fontSize: 13.5, color: Color(0xFFB9C0CE))),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Fades a tile's picture in and lifts it a little, once.
class _ArtIn extends StatelessWidget {
  const _ArtIn({required this.order, required this.child});
  final int order;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 650 + order * 160),
      curve: Curves.easeOutCubic,
      builder: (context, v, c) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, 26 * (1 - v)), child: Transform.scale(scale: 0.9 + 0.1 * v, child: c)),
      ),
      child: child,
    );
  }
}

/// The tile's icon in a rounded badge that floats gently up and down,
/// so the home boxes feel alive without being distracting.
class _FloatIcon extends StatefulWidget {
  const _FloatIcon({required this.icon, this.order = 0});
  final IconData icon;

  /// Position of the tile (0..3): which corner the icon flies in from, and how late.
  final int order;

  @override
  State<_FloatIcon> createState() => _FloatIconState();
}

/// A 3D icon: it flies in from a corner of the screen spinning, once, and then stays still.
class _FloatIconState extends State<_FloatIcon> with TickerProviderStateMixin {
  static const _corners = [Offset(-150, -130), Offset(150, -130), Offset(-150, 130), Offset(150, 130)];

  late final AnimationController _enter = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(Duration(milliseconds: 150 + widget.order * 220), () {
      if (!mounted) return;
      _enter.forward();
    });
  }

  @override
  void dispose() {
    _enter.dispose();
    super.dispose();
  }

  Widget _badge() {
    // A few darker copies behind the icon give it thickness when it turns.
    return SizedBox(
      width: 84,
      height: 84,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 78,
            height: 78,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0x33FFFFFF), Color(0x0AFFFFFF)],
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0x22FFFFFF)),
              boxShadow: const [
                BoxShadow(color: Color(0x40FFC400), blurRadius: 28, offset: Offset(0, 14)),
              ],
            ),
          ),
          for (var d = 4; d >= 1; d--)
            Transform.translate(
              offset: Offset(d * 0.9, d * 1.2),
              child: Icon(widget.icon, size: 48, color: Color.lerp(const Color(0xFF7A5A00), const Color(0xFFB88A00), d / 4)),
            ),
          ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (r) => const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFFF1B0), C.accent, Color(0xFFFF9F1C)],
            ).createShader(r),
            child: Icon(widget.icon, size: 48),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _enter,
        builder: (context, child) {
          // Fly in: from the corner, small, spinning on two axes, settling with a small overshoot.
          final e = Curves.easeOutBack.transform(_enter.value);
          final fade = Curves.easeOut.transform((_enter.value * 1.6).clamp(0.0, 1.0));
          final corner = _corners[widget.order % _corners.length];
          final fly = Offset.lerp(corner, Offset.zero, e)!;
          final enterSpinY = (1 - e) * 2 * math.pi;
          final enterSpinX = (1 - e) * math.pi / 2;
          final scale = 0.3 + 0.7 * e;

          final m = Matrix4.identity()
            ..setEntry(3, 2, 0.0016) // perspective
            ..translateByDouble(fly.dx, fly.dy, 0, 1)
            ..rotateY(enterSpinY)
            ..rotateX(enterSpinX)
            ..scaleByDouble(scale, scale, scale, 1);
          return Opacity(
            opacity: fade,
            child: Transform(alignment: Alignment.center, transform: m, child: child),
          );
        },
        child: _badge(),
      ),
    );
  }
}

/// The picture for a wallpaper number (0 = the standard home background).
String wallpaperAsset(int n) =>
    n <= 0 || n > 20 ? 'assets/home_bg.webp' : 'assets/wallpapers/wp${n.toString().padLeft(2, '0')}.webp';
