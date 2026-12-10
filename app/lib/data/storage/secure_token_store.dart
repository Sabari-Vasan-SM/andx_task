import 'package:equatable/equatable.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Session tokens held only in secure storage, never in BLoC state, logs, or SQLite.
class SessionTokens extends Equatable {
  const SessionTokens({
    required this.userId,
    required this.accessToken,
    required this.refreshToken,
  });

  final String userId;
  final String accessToken;
  final String refreshToken;

  @override
  List<Object?> get props => [userId, accessToken, refreshToken];

  /// Redacted string representation to prevent accidental token leakage in logs.
  @override
  String toString() => 'SessionTokens(userId: $userId, accessToken: [REDACTED])';
}

/// Abstract interface for platform-backed secure token persistence.
abstract class TokenStore {
  Future<void> saveTokens(SessionTokens tokens);
  Future<SessionTokens?> readTokens(String userId);
  Future<String?> readActiveUserId();
  Future<void> clearTokens(String userId);
  Future<void> clearAll();
}

/// Production implementation backed by Android Keystore / iOS Keychain via FlutterSecureStorage.
class FlutterSecureTokenStore implements TokenStore {
  FlutterSecureTokenStore({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(),
          );

  final FlutterSecureStorage _storage;

  static const _activeUserKey = 'andx_active_user_id';
  static String _accessKey(String userId) => 'andx_access_token_$userId';
  static String _refreshKey(String userId) => 'andx_refresh_token_$userId';

  @override
  Future<void> saveTokens(SessionTokens tokens) async {
    await _storage.write(key: _activeUserKey, value: tokens.userId);
    await _storage.write(
      key: _accessKey(tokens.userId),
      value: tokens.accessToken,
    );
    await _storage.write(
      key: _refreshKey(tokens.userId),
      value: tokens.refreshToken,
    );
  }

  @override
  Future<SessionTokens?> readTokens(String userId) async {
    final access = await _storage.read(key: _accessKey(userId));
    final refresh = await _storage.read(key: _refreshKey(userId));
    if (access == null || refresh == null) return null;
    return SessionTokens(
      userId: userId,
      accessToken: access,
      refreshToken: refresh,
    );
  }

  @override
  Future<String?> readActiveUserId() async {
    return _storage.read(key: _activeUserKey);
  }

  @override
  Future<void> clearTokens(String userId) async {
    await _storage.delete(key: _accessKey(userId));
    await _storage.delete(key: _refreshKey(userId));
    final active = await _storage.read(key: _activeUserKey);
    if (active == userId) {
      await _storage.delete(key: _activeUserKey);
    }
  }

  @override
  Future<void> clearAll() async {
    await _storage.deleteAll();
  }
}

/// In-memory TokenStore for deterministic unit/BLoC testing.
class InMemoryTokenStore implements TokenStore {
  final Map<String, SessionTokens> _tokens = {};
  String? _activeUserId;

  @override
  Future<void> saveTokens(SessionTokens tokens) async {
    _tokens[tokens.userId] = tokens;
    _activeUserId = tokens.userId;
  }

  @override
  Future<SessionTokens?> readTokens(String userId) async => _tokens[userId];

  @override
  Future<String?> readActiveUserId() async => _activeUserId;

  @override
  Future<void> clearTokens(String userId) async {
    _tokens.remove(userId);
    if (_activeUserId == userId) {
      _activeUserId = null;
    }
  }

  @override
  Future<void> clearAll() async {
    _tokens.clear();
    _activeUserId = null;
  }
}
