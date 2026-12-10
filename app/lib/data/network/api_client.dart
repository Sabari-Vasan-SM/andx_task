import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../core/config/app_config.dart';
import '../../domain/models/account.dart';
import '../../domain/models/activity_item.dart';
import '../../domain/models/transfer_intent.dart';
import '../storage/secure_token_store.dart';

class SessionExpiredException implements Exception {
  SessionExpiredException(this.userId, [this.message = 'Session expired']);
  final String userId;
  final String message;

  @override
  String toString() => 'SessionExpiredException($userId): $message';
}

class TerminalApiException implements Exception {
  TerminalApiException({
    required this.statusCode,
    required this.code,
    required this.message,
  });

  final int statusCode;
  final String code;
  final String message;

  @override
  String toString() => 'TerminalApiException($statusCode, $code): $message';
}

class TransientApiException implements Exception {
  TransientApiException({
    this.statusCode,
    this.code,
    this.message = 'Transient network or server error',
    this.retryAfter,
    this.isAmbiguous = true,
  });

  final int? statusCode;
  final String? code;
  final String message;
  final Duration? retryAfter;
  final bool isAmbiguous;

  @override
  String toString() =>
      'TransientApiException(status=$statusCode, code=$code, retryAfter=$retryAfter): $message';
}

/// HTTP client for the ANDX mobile lab API with per-account single-flight 401 refresh.
class AndxApiClient {
  AndxApiClient({
    required this.config,
    required this.tokenStore,
    http.Client? httpClient,
    this.onSessionExpired,
  }) : _http = httpClient ?? http.Client() {
    config.validateEndpointSecurity();
  }

  final AppConfig config;
  final TokenStore tokenStore;
  final http.Client _http;
  final void Function(String userId)? onSessionExpired;

  /// Single-flight refresh lock per account.
  final Map<String, Future<SessionTokens>> _inFlightRefreshes = {};

  Uri _uri(String path, [Map<String, String>? queryParameters]) {
    final base = Uri.parse(config.apiBaseUrl);
    return base.replace(
      path: '${base.path.endsWith('/') ? base.path.substring(0, base.path.length - 1) : base.path}$path',
      queryParameters: queryParameters,
    );
  }

  Future<SessionTokens> login(String userId) async {
    final response = await _sendRaw(
      () => _http.post(
        _uri('/v1/session'),
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({'userId': userId}),
      ),
    );
    if (response.statusCode != 200) {
      throw TransientApiException(
        statusCode: response.statusCode,
        message: 'Login failed (${response.statusCode})',
        isAmbiguous: false,
      );
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final tokens = SessionTokens(
      userId: data['userId'] as String,
      accessToken: data['accessToken'] as String,
      refreshToken: data['refreshToken'] as String,
    );
    await tokenStore.saveTokens(tokens);
    return tokens;
  }

  Future<AccountInfo> getAccount(String userId) async {
    final response = await _authenticatedRequest(
      userId: userId,
      send: (accessToken) => _http.get(
        _uri('/v1/account'),
        headers: {'Authorization': 'Bearer $accessToken'},
      ),
    );
    if (response.statusCode == 200) {
      return AccountInfo.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    }
    throw _mapNon200(response);
  }

  Future<HistoryPage> getHistory(
    String userId, {
    int limit = 50,
    String? cursor,
  }) async {
    final params = <String, String>{'limit': limit.toString()};
    if (cursor != null && cursor.isNotEmpty) {
      params['cursor'] = cursor;
    }
    final response = await _authenticatedRequest(
      userId: userId,
      send: (accessToken) => _http.get(
        _uri('/v1/history', params),
        headers: {'Authorization': 'Bearer $accessToken'},
      ),
    );
    if (response.statusCode == 200) {
      return HistoryPage.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    }
    throw _mapNon200(response);
  }

  /// Looks up a transfer by its idempotency key. Returns null on 404 NOT_FOUND.
  Future<ActivityItem?> getTransferByKey(
    String userId,
    String idempotencyKey,
  ) async {
    final response = await _authenticatedRequest(
      userId: userId,
      send: (accessToken) => _http.get(
        _uri('/v1/transfers/by-key', {'key': idempotencyKey}),
        headers: {'Authorization': 'Bearer $accessToken'},
      ),
    );
    if (response.statusCode == 200) {
      return ActivityItem.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    }
    if (response.statusCode == 404) {
      return null;
    }
    throw _mapNon200(response);
  }

  /// Submits or replays a transfer with the exact canonical 3-field body and Idempotency-Key.
  Future<ActivityItem> postTransfer(
    String userId,
    TransferIntent intent,
  ) async {
    final body = jsonEncode(intent.toTransferPayload());
    final response = await _authenticatedRequest(
      userId: userId,
      send: (accessToken) => _http.post(
        _uri('/v1/transfers'),
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
          'Idempotency-Key': intent.idempotencyKey,
        },
        body: body,
      ),
    );
    if (response.statusCode == 200 || response.statusCode == 201) {
      return ActivityItem.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    }
    throw _mapNon200(response);
  }

  Future<http.Response> _authenticatedRequest({
    required String userId,
    required Future<http.Response> Function(String accessToken) send,
  }) async {
    var tokens = await tokenStore.readTokens(userId);
    if (tokens == null) {
      onSessionExpired?.call(userId);
      throw SessionExpiredException(userId, 'No tokens stored');
    }

    var response = await _sendRaw(() => send(tokens.accessToken));
    if (response.statusCode != 401) {
      return response;
    }

    // 401: coordinate single-flight refresh per account.
    final refreshed = await _refreshSingleFlight(
      userId: userId,
      failedAccessToken: tokens.accessToken,
    );
    response = await _sendRaw(() => send(refreshed.accessToken));
    if (response.statusCode == 401) {
      await tokenStore.clearTokens(userId);
      onSessionExpired?.call(userId);
      throw SessionExpiredException(userId, 'Unauthorized after refresh');
    }
    return response;
  }

  Future<SessionTokens> _refreshSingleFlight({
    required String userId,
    required String failedAccessToken,
  }) {
    final existing = _inFlightRefreshes[userId];
    if (existing != null) {
      return existing;
    }

    final future = _performRefresh(userId, failedAccessToken).whenComplete(() {
      _inFlightRefreshes.remove(userId);
    });
    _inFlightRefreshes[userId] = future;
    return future;
  }

  Future<SessionTokens> _performRefresh(
    String userId,
    String failedAccessToken,
  ) async {
    final current = await tokenStore.readTokens(userId);
    if (current == null) {
      onSessionExpired?.call(userId);
      throw SessionExpiredException(userId, 'Missing refresh token');
    }
    // Another concurrent caller already rotated the token.
    if (current.accessToken != failedAccessToken) {
      return current;
    }

    final response = await _sendRaw(
      () => _http.post(
        _uri('/v1/session/refresh'),
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({'refreshToken': current.refreshToken}),
      ),
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final nextTokens = SessionTokens(
        userId: data['userId'] as String,
        accessToken: data['accessToken'] as String,
        refreshToken: data['refreshToken'] as String,
      );
      await tokenStore.saveTokens(nextTokens);
      return nextTokens;
    }

    if (response.statusCode == 401) {
      await tokenStore.clearTokens(userId);
      onSessionExpired?.call(userId);
      throw SessionExpiredException(userId, 'Refresh token invalid or expired');
    }

    throw _mapNon200(response);
  }

  Future<http.Response> _sendRaw(Future<http.Response> Function() fn) async {
    try {
      return await fn().timeout(config.requestTimeout);
    } on TimeoutException catch (e) {
      throw TransientApiException(
        message: 'Request timed out: ${e.message ?? ''}'.trim(),
        isAmbiguous: true,
      );
    } on SocketException catch (e) {
      throw TransientApiException(
        message: 'Network error: ${e.message}',
        isAmbiguous: true,
      );
    } on HttpException catch (e) {
      throw TransientApiException(
        message: 'HTTP transport error: ${e.message}',
        isAmbiguous: true,
      );
    } on http.ClientException catch (e) {
      throw TransientApiException(
        message: 'Client connection error: ${e.message}',
        isAmbiguous: true,
      );
    }
  }

  Exception _mapNon200(http.Response response) {
    String? code;
    String message = 'HTTP ${response.statusCode}';
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        code = decoded['code'] as String?;
        message = (decoded['message'] as String?) ?? code ?? message;
      }
    } catch (_) {
      // Non-JSON error body
    }

    if (response.statusCode == 400 ||
        response.statusCode == 409 ||
        response.statusCode == 422) {
      return TerminalApiException(
        statusCode: response.statusCode,
        code: code ?? 'HTTP_${response.statusCode}',
        message: message,
      );
    }

    Duration? retryAfter;
    if (response.statusCode == 429) {
      final rawRetryAfter = response.headers['retry-after'];
      final seconds = int.tryParse(rawRetryAfter ?? '');
      if (seconds != null && seconds >= 0) {
        retryAfter = Duration(seconds: seconds);
      }
    }

    return TransientApiException(
      statusCode: response.statusCode,
      code: code ?? 'HTTP_${response.statusCode}',
      message: message,
      retryAfter: retryAfter,
      isAmbiguous: response.statusCode >= 500,
    );
  }

  void dispose() {
    _http.close();
  }
}
