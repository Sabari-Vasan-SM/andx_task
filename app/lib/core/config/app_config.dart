/// Application configuration and security boundaries.
class AppConfig {
  const AppConfig({
    required this.apiBaseUrl,
    this.chainId = 31337,
    this.asset = 'TEST',
    this.decimals = 6,
    this.maxMemoryHistory = 500,
    this.maxPersistedHistory = 2000,
    this.maxConcurrentSends = 2,
    this.maxSessionAttempts = 5,
    this.requestTimeout = const Duration(seconds: 5),
    this.allowInsecureLocalHttp = true,
  });

  /// Default Android emulator loopback to host 8080; override via --dart-define=API_BASE_URL=...
  factory AppConfig.fromEnvironment() {
    const envUrl = String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: 'http://10.0.2.2:8080',
    );
    return const AppConfig(apiBaseUrl: envUrl);
  }

  final String apiBaseUrl;
  final int chainId;
  final String asset;
  final int decimals;
  final int maxMemoryHistory;
  final int maxPersistedHistory;
  final int maxConcurrentSends;
  final int maxSessionAttempts;
  final Duration requestTimeout;
  final bool allowInsecureLocalHttp;

  /// Enforces HTTPS for all non-local endpoints.
  void validateEndpointSecurity() {
    final uri = Uri.parse(apiBaseUrl);
    if (uri.scheme == 'https') return;
    final isLocalHost =
        uri.host == '127.0.0.1' ||
        uri.host == '10.0.2.2' ||
        uri.host == 'localhost';
    if (uri.scheme == 'http' && allowInsecureLocalHttp && isLocalHost) {
      return;
    }
    throw StateError(
      'Insecure HTTP is only permitted for explicit local lab hosts; '
      'HTTPS is mandatory for ${uri.host}.',
    );
  }
}
