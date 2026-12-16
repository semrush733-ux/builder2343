import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Which Royal Net app is running.
enum RoyalAppKind { client, admin }

/// Settings for one app build.
class RoyalConfig {
  const RoyalConfig({
    required this.kind,
    required this.siteUrl,
    this.appVersion = '1.0.0',
  });

  /// Client or admin.
  final RoyalAppKind kind;

  /// Website address with a trailing slash, e.g. `https://royalnet.pk/`.
  final String siteUrl;

  /// Shown on the login screen and sent in the web view's user agent.
  final String appVersion;

  /// Name shown everywhere in the app.
  static const String brand = 'Royal Net';

  bool get isAdmin => kind == RoyalAppKind.admin;

  /// `client` or `admin`, as the website API expects.
  String get appParam => isAdmin ? 'admin' : 'client';

  /// The website recognises the app by this mark in the user agent.
  String get userAgentMark =>
      isAdmin ? 'RoyalNetAppAdmin/$appVersion' : 'RoyalNetApp/$appVersion';

  /// The website's current address. It starts as [siteUrl] and follows the
  /// website if it moves to a new domain (see [RoyalSiteMove]).
  static String? liveSite;

  Uri get siteUri {
    final s = liveSite ?? siteUrl;
    return Uri.parse(s.endsWith('/') ? s : '$s/');
  }

  /// REST endpoint on the website.
  Uri api(String path) => siteUri.resolve('wp-json/royal-net/v1/$path');

  /// Admin page inside wp-admin.
  Uri adminPage(String page) =>
      siteUri.resolve('wp-admin/admin.php?page=$page');
}

/// Keeps the app working when the website moves to a new domain.
///
/// The old address redirects to the new one; the website's `config` answer
/// names its real address, which the app saves and uses from then on.
class RoyalSiteMove {
  static const _key = 'rn_site_url';

  /// Use the saved address, if the website moved before.
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_key);
      if (saved != null && saved.startsWith('http')) RoyalConfig.liveSite = saved;
    } catch (_) {}
  }

  /// Ask the website for its address and follow it if it changed.
  static Future<void> follow(RoyalConfig config) async {
    try {
      final res = await http.get(config.api('config'), headers: {'Accept': 'application/json'}).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return;
      final site = '${(jsonDecode(res.body) as Map)['site'] ?? ''}';
      final uri = Uri.tryParse(site);
      if (uri == null || !uri.hasScheme || uri.host.isEmpty || !site.startsWith('http')) return;
      if (uri.host == config.siteUri.host) return;
      RoyalConfig.liveSite = site;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, site);
    } catch (_) {}
  }
}
