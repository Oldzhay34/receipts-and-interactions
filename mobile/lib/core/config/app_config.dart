/// Build-time configuration, injected with `--dart-define` (no hard-coded hosts in code).
///
/// `flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000`
/// (10.0.2.2 is the host machine as seen from the Android emulator).
class AppConfig {
  const AppConfig({required this.apiBaseUrl, required this.timeout});

  /// Reads the `--dart-define` values; the default points at a local backend
  /// from the Android emulator.
  factory AppConfig.fromEnvironment() => const AppConfig(
        apiBaseUrl: String.fromEnvironment(
          'API_BASE_URL',
          defaultValue: 'http://10.0.2.2:8000',
        ),
        timeout: Duration(
          seconds: int.fromEnvironment('API_TIMEOUT_SECONDS', defaultValue: 15),
        ),
      );

  final String apiBaseUrl;
  final Duration timeout;
}
