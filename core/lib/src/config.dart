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

  Uri get siteUri => Uri.parse(siteUrl.endsWith('/') ? siteUrl : '$siteUrl/');

  /// REST endpoint on the website.
  Uri api(String path) => siteUri.resolve('wp-json/royal-net/v1/$path');

  /// Admin page inside wp-admin.
  Uri adminPage(String page) =>
      siteUri.resolve('wp-admin/admin.php?page=$page');
}
