/// App-wide settings.
const String kAppName = 'Cloud Player';

/// When the build sets a server address (config/server.txt), the login screen
/// hides the server field and customers only type username and password.
const String kLockedServer = String.fromEnvironment('B1G_SERVER');

/// Only used by the automated emulator test.
const String kPrefillServer = String.fromEnvironment('B1G_PREFILL_SERVER');
const String kPrefillUser = String.fromEnvironment('B1G_PREFILL_USER');
const String kPrefillPass = String.fromEnvironment('B1G_PREFILL_PASS');

/// Sent with every request, so the server can recognise the app.
const String kUserAgent = 'CloudPlayer/1.0 (Android TV)';

/// Extra engine messages in the device log (test builds only).
const bool kVerbose = bool.fromEnvironment('B1G_VERBOSE');

/// Test builds: stay in the standard picture mode even when it cannot draw (the emulator has no
/// graphics chip), so the automated test can exercise every screen.
const bool kNoAutoDirect = bool.fromEnvironment('B1G_NO_AUTO_DIRECT');

/// TMDB (themoviedb.org) adds cast photos, stills and trailers to the movie details page.
/// The key comes from the build (repository secret TMDB_API_KEY); without it the page shows
/// only what the IPTV server itself knows.
const String kTmdbKey = String.fromEnvironment('B1G_TMDB_KEY');
const String kTmdbBase = String.fromEnvironment('B1G_TMDB_BASE', defaultValue: 'https://api.themoviedb.org/3');
const String kTmdbImages = String.fromEnvironment('B1G_TMDB_IMAGES', defaultValue: 'https://image.tmdb.org/t/p');

/// The Google Play build: Play updates the app itself, and it leaves out the built-in VPN and the
/// Wi-Fi scan (location). Set by the "Google Play (AAB)" workflow.
const bool kPlay = bool.fromEnvironment('B1G_PLAY');

/// Free demo playlist (open sample streams) behind the "Try demo" button on the sign-in screen.
/// Empty hides the button. Override with --dart-define=B1G_DEMO_URL=...
const String kDemoUrl = String.fromEnvironment(
  'B1G_DEMO_URL',
  defaultValue: 'https://playercloud.app/wp-content/uploads/cloud-demo/demo.m3u',
);
