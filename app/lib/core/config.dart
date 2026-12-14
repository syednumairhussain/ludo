import 'dart:io' show Platform;

/// Build-time and runtime configuration.
///
/// The API location can be overridden with
/// `--dart-define=API_BASE_URL=https://api.example.com`, and can also be
/// changed at runtime from Settings → Server connection (stored on device).
class AppConfig {
  const AppConfig._();

  static const String appName = 'Ludo';
  static const String tagline = 'Play Smart. Play Together.';
  static const String version = '1.0.0';
  static const String packageId = 'com.ludogame.app';

  static const String _defineBaseUrl =
      String.fromEnvironment('API_BASE_URL', defaultValue: '');

  /// Android emulators reach the host machine through 10.0.2.2; every other
  /// platform (including a physical device on the same network) uses the
  /// configured host.
  static String get defaultServerUrl {
    if (_defineBaseUrl.isNotEmpty) return _defineBaseUrl;
    try {
      if (Platform.isAndroid) return 'http://10.0.2.2:4000';
    } catch (_) {
      // Platform is unavailable on web; fall through to localhost.
    }
    return 'http://localhost:4000';
  }

  static const Duration aiThinkTime = Duration(milliseconds: 700);
  static const Duration socketTimeout = Duration(seconds: 12);
}
