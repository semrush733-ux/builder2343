import 'package:royal_core/royal_core.dart';

/// Your website address. Change it here when the site moves to its own domain,
/// then build the app again. Keep the "/" at the end.
const String siteUrl = 'https://rustic-lightgoldenrodyellow-swan-47.hostingersite.com/';

const appConfig = RoyalConfig(
  kind: RoyalAppKind.client,
  siteUrl: siteUrl,
  appVersion: '1.5.0',
);
