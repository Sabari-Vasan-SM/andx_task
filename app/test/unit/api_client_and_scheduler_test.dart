import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:andx_transfer/core/config/app_config.dart';
import 'package:andx_transfer/data/network/api_client.dart';
import 'package:andx_transfer/data/repositories/transfer_repository.dart';
import 'package:andx_transfer/data/scheduler/retry_scheduler.dart';
import 'package:andx_transfer/data/storage/local_database.dart';
import 'package:andx_transfer/data/storage/secure_token_store.dart';
import 'package:andx_transfer/domain/models/transfer_intent.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _SimulatedServer {
  final Map<String, String> activeAccess = {};
  final Map<String, String> activeRefresh = {};
  final Map<String, BigInt> balances = {
    'alice': BigInt.parse('1000000000000'),
    'bob': BigInt.parse('1000000000000'),
  };
  final Map<String, Map<String, Map<String, dynamic>>> transfersByUserAndKey = {
    'alice': {},
    'bob': {},
  };

  int tokenCounter = 0;
  int sequenceCounter = 10000;
  int refreshCalls = 0;
  int postTransferCalls = 0;

  bool expireAccessOnce = false;
  bool refreshInvalid = false;
  bool dropAfterCommitOnce = false;
  bool rateOnce = false;
  bool offline = false;
  Completer<void>? delayGate;

  String? _userForAccess(String? authHeader) {
    if (authHeader == null || !authHeader.startsWith('Bearer ')) return null;
    final token = authHeader.substring('Bearer '.length);
    for (final entry in activeAccess.entries) {
      if (entry.value == token) return entry.key;
    }
    return null;
  }

  MockClient createClient() {
    return MockClient((request) async {
      if (offline) {
        throw const SocketException('Simulated offline');
      }
      final path = request.url.path;

      if (path == '/v1/session' && request.method == 'POST') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final userId = body['userId'] as String;
        tokenCounter++;
        activeAccess[userId] = 'acc-$userId-$tokenCounter';
        activeRefresh[userId] = 'ref-$userId-$tokenCounter';
        return http.Response(
          jsonEncode({
            'userId': userId,
            'accessToken': activeAccess[userId],
            'refreshToken': activeRefresh[userId],
            'tokenType': 'Bearer',
          }),
          200,
        );
      }

      if (path == '/v1/session/refresh' && request.method == 'POST') {
        refreshCalls++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final ref = body['refreshToken'] as String;
        if (refreshInvalid) {
          return http.Response(jsonEncode({'code': 'REFRESH_INVALID'}), 401);
        }
        final user = activeRefresh.entries
            .where((e) => e.value == ref)
            .map((e) => e.key)
            .firstOrNull;
        if (user == null) {
          return http.Response(jsonEncode({'code': 'REFRESH_INVALID'}), 401);
        }
        tokenCounter++;
        activeAccess[user] = 'acc-$user-$tokenCounter';
        activeRefresh[user] = 'ref-$user-$tokenCounter';
        return http.Response(
          jsonEncode({
            'userId': user,
            'accessToken': activeAccess[user],
            'refreshToken': activeRefresh[user],
            'tokenType': 'Bearer',
          }),
          200,
        );
      }

      final userId = _userForAccess(request.headers['Authorization']);
      if (userId == null || expireAccessOnce) {
        return http.Response(jsonEncode({'code': 'ACCESS_INVALID'}), 401);
      }

      if (delayGate != null) {
        await delayGate!.future;
      }

      if (path == '/v1/account' && request.method == 'GET') {
        return http.Response(
          jsonEncode({
            'userId': userId,
            'balanceUnits': balances[userId].toString(),
            'asset': 'TEST',
            'decimals': 6,
            'chainId': 31337,
          }),
          200,
        );
      }

      if (path == '/v1/transfers/by-key' && request.method == 'GET') {
        final key = request.url.queryParameters['key'];
        final existing = transfersByUserAndKey[userId]![key];
        if (existing == null) {
          return http.Response(jsonEncode({'code': 'NOT_FOUND'}), 404);
        }
        return http.Response(jsonEncode(existing), 200);
      }

      if (path == '/v1/transfers' && request.method == 'POST') {
        postTransferCalls++;
        if (rateOnce) {
          rateOnce = false;
          return http.Response(
            jsonEncode({'code': 'RATE_LIMITED'}),
            429,
            headers: {'retry-after': '2'},
          );
        }

        final key = request.headers['Idempotency-Key']!;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final recipient = (body['recipient'] as String).toLowerCase();
        final chainId = body['chainId'] as int;
        final amountUnits = body['amountUnits'] as String;

        final existing = transfersByUserAndKey[userId]![key];
        if (existing != null) {
          if (existing['recipient'] != recipient ||
              existing['chainId'] != chainId ||
              existing['amountUnits'] != amountUnits) {
            return http.Response(
              jsonEncode({'code': 'IDEMPOTENCY_CONFLICT', 'message': 'Payload mismatch'}),
              409,
            );
          }
          return http.Response(jsonEncode(existing), 200);
        }

        final amt = BigInt.parse(amountUnits);
        if (amt > balances[userId]!) {
          return http.Response(
            jsonEncode({'code': 'INSUFFICIENT_FUNDS', 'message': 'Insufficient funds'}),
            422,
          );
        }

        balances[userId] = balances[userId]! - amt;
        sequenceCounter++;
        final item = {
          'id': 'tx-$sequenceCounter',
          'sequence': sequenceCounter,
          'version': 1,
          'status': 'succeeded',
          'amountUnits': amountUnits,
          'recipient': recipient,
          'chainId': chainId,
          'asset': 'TEST',
          'idempotencyKey': key,
        };
        transfersByUserAndKey[userId]![key] = item;

        if (dropAfterCommitOnce) {
          dropAfterCommitOnce = false;
          throw const SocketException('Connection reset after commit');
        }
        return http.Response(jsonEncode(item), 201);
      }

      return http.Response('Not Found', 404);
    });
  }
}

void main() {
  sqfliteFfiInit();

  const recipient = '0x1111111111111111111111111111111111111111';

  test('Single-flight 401 refresh: concurrent requests trigger exactly 1 refresh', () async {
    final server = _SimulatedServer();
    final tokenStore = InMemoryTokenStore();
    final client = AndxApiClient(
      config: const AppConfig(apiBaseUrl: 'http://127.0.0.1:8080'),
      tokenStore: tokenStore,
      httpClient: server.createClient(),
    );

    await client.login('alice');
    server.activeAccess['alice'] = 'invalidated-on-server';

    final results = await Future.wait([
      client.getAccount('alice'),
      client.getAccount('alice'),
      client.getAccount('alice'),
      client.getAccount('alice'),
      client.getAccount('alice'),
    ]);

    expect(results, hasLength(5));
    expect(server.refreshCalls, 1);
  });

  test('Refresh failure clears tokens and invokes onSessionExpired without fake failure', () async {
    final server = _SimulatedServer();
    final tokenStore = InMemoryTokenStore();
    String? expiredUser;
    final client = AndxApiClient(
      config: const AppConfig(apiBaseUrl: 'http://127.0.0.1:8080'),
      tokenStore: tokenStore,
      httpClient: server.createClient(),
      onSessionExpired: (u) => expiredUser = u,
    );

    await client.login('alice');
    server.activeAccess['alice'] = 'invalidated';
    server.refreshInvalid = true;

    await expectLater(
      client.getAccount('alice'),
      throwsA(isA<SessionExpiredException>()),
    );
    expect(expiredUser, 'alice');
    expect(await tokenStore.readTokens('alice'), isNull);
  });

  group('RetryScheduler & TransferRepository durable state machine', () {
    late Directory tempDir;
    late String dbPath;
    late _SimulatedServer server;
    late InMemoryTokenStore tokenStore;
    late LocalDatabase db;
    late AndxApiClient client;
    late RetryScheduler scheduler;
    late TransferRepository repo;
    int fakeNowMs = DateTime.now().millisecondsSinceEpoch;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('andx_qa_test_');
      dbPath = p.join(tempDir.path, 'test.db');
      fakeNowMs = DateTime.now().millisecondsSinceEpoch + 1000;
      server = _SimulatedServer();
      tokenStore = InMemoryTokenStore();
      db = await LocalDatabase.open(dbPath: dbPath, factory: databaseFactoryFfi);
      client = AndxApiClient(
        config: const AppConfig(apiBaseUrl: 'http://127.0.0.1:8080'),
        tokenStore: tokenStore,
        httpClient: server.createClient(),
      );
      scheduler = RetryScheduler(
        database: db,
        apiClient: client,
        nowMs: () => fakeNowMs,
        nextRandom: () => 0.5,
      );
      repo = TransferRepository(
        apiClient: client,
        database: db,
        tokenStore: tokenStore,
        scheduler: scheduler,
      );
      await repo.login('alice');
    });

    tearDown(() async {
      scheduler.stop();
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('Double tap and same-key replay produce 1 transfer and 1 debit', () async {
      final i1 = await repo.confirmAndQueueIntent(
        accountId: 'alice',
        recipient: recipient,
        chainId: 31337,
        amountUnits: '1000000',
        idempotencyKey: 'dup-key-1',
      );
      final i2 = await repo.confirmAndQueueIntent(
        accountId: 'alice',
        recipient: recipient,
        chainId: 31337,
        amountUnits: '1000000',
        idempotencyKey: 'dup-key-1',
      );
      expect(i1.idempotencyKey, i2.idempotencyKey);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      final stored = await db.getIntentByKey('dup-key-1');
      expect(stored?.status, IntentStatus.succeeded);
      expect(server.transfersByUserAndKey['alice']!.length, 1);
      expect(server.balances['alice'], BigInt.parse('999999000000'));
    });

    test('409 IDEMPOTENCY_CONFLICT is terminal and never regenerates key', () async {
      await repo.confirmAndQueueIntent(
        accountId: 'alice',
        recipient: recipient,
        chainId: 31337,
        amountUnits: '1000000',
        idempotencyKey: 'conflict-k1',
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Attempt another intent with same key but different amount directly at DB/scheduler level.
      await db.upsertIntent(
        TransferIntent(
          idempotencyKey: 'conflict-k1',
          accountId: 'alice',
          recipient: recipient,
          chainId: 31337,
          amountUnits: '2000000',
          status: IntentStatus.queued,
          attemptCount: 0,
          nextRetryAtMs: fakeNowMs,
          createdAtMs: fakeNowMs,
          updatedAtMs: fakeNowMs,
        ),
      );
      await scheduler.startForAccount('alice');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final stored = await db.getIntentByKey('conflict-k1');
      expect(stored?.status, IntentStatus.rejected);
      expect(stored?.lastErrorCode, 'IDEMPOTENCY_CONFLICT');
      expect(server.transfersByUserAndKey['alice']!.length, 1);
    });

    test('Lost response after commit + force-stop/relaunch reconciles without duplicate debit', () async {
      server.dropAfterCommitOnce = true;

      await repo.confirmAndQueueIntent(
        accountId: 'alice',
        recipient: recipient,
        chainId: 31337,
        amountUnits: '1000000',
        idempotencyKey: 'drop-k1',
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Server committed, client saw SocketException -> status unknown.
      expect(server.transfersByUserAndKey['alice']!.length, 1);
      expect(server.balances['alice'], BigInt.parse('999999000000'));
      final beforeKill = await db.getIntentByKey('drop-k1');
      expect(beforeKill?.status, IntentStatus.unknown);

      // Simulate OS force-stop & relaunch with a brand new LocalDatabase & RetryScheduler.
      scheduler.stop();
      await db.close();

      db = await LocalDatabase.open(dbPath: dbPath, factory: databaseFactoryFfi);
      scheduler = RetryScheduler(
        database: db,
        apiClient: AndxApiClient(
          config: const AppConfig(apiBaseUrl: 'http://127.0.0.1:8080'),
          tokenStore: tokenStore,
          httpClient: server.createClient(),
        ),
        nowMs: () => fakeNowMs,
        nextRandom: () => 0.5,
      );
      fakeNowMs += 5000;
      await scheduler.startForAccount('alice');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final afterRelaunch = await db.getIntentByKey('drop-k1');
      expect(afterRelaunch?.status, IntentStatus.succeeded);
      expect(server.transfersByUserAndKey['alice']!.length, 1);
      expect(server.balances['alice'], BigInt.parse('999999000000'));
    });

    test('Offline -> online transition reconciles queued intent safely', () async {
      server.offline = true;
      await repo.confirmAndQueueIntent(
        accountId: 'alice',
        recipient: recipient,
        chainId: 31337,
        amountUnits: '1000000',
        idempotencyKey: 'offline-k1',
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect((await db.getIntentByKey('offline-k1'))?.status, IntentStatus.unknown);

      // Come back online and advance fake clock past backoff.
      server.offline = false;
      fakeNowMs += 10000;
      await scheduler.flushDue();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final finalIntent = await db.getIntentByKey('offline-k1');
      expect(finalIntent?.status, IntentStatus.succeeded);
      expect(server.transfersByUserAndKey['alice']!.length, 1);
    });

    test('Retry-After and bounded backoff with fake clock and deterministic RNG', () async {
      // With nextRandom = 0.5, jitterFactor = 0.75.
      // attempt 1 -> exp 1000 * 0.75 = 750ms; Retry-After: 2s -> floor 2000ms.
      expect(
        scheduler.computeBackoffMs(
          attempt: 1,
          retryAfter: const Duration(seconds: 2),
        ),
        2000,
      );
      // Bounded cap at 30000 * 0.75 = 22500ms.
      expect(scheduler.computeBackoffMs(attempt: 10), 22500);

      server.rateOnce = true;
      await repo.confirmAndQueueIntent(
        accountId: 'alice',
        recipient: recipient,
        chainId: 31337,
        amountUnits: '1000000',
        idempotencyKey: 'rate-k1',
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final throttled = await db.getIntentByKey('rate-k1');
      expect(throttled?.status, IntentStatus.unknown);
      expect(throttled?.nextRetryAtMs, fakeNowMs + 2000);
    });

    test('Account switch with in-flight send isolates alice and bob', () async {
      server.delayGate = Completer<void>();
      await repo.confirmAndQueueIntent(
        accountId: 'alice',
        recipient: recipient,
        chainId: 31337,
        amountUnits: '1000000',
        idempotencyKey: 'alice-inflight',
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Switch to bob while alice's request is in flight.
      await repo.logout('alice');
      await repo.login('bob');
      server.delayGate!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(scheduler.activeAccountId, 'bob');
      expect(await db.getAllIntentsForAccount('bob'), isEmpty);
      expect(server.transfersByUserAndKey['bob'], isEmpty);
    });

    test('Manual retry resets session attempt limit after 5 failed attempts and succeeds', () async {
      server.offline = true;
      await repo.confirmAndQueueIntent(
        accountId: 'alice',
        recipient: recipient,
        chainId: 31337,
        amountUnits: '1000000',
        idempotencyKey: 'cap-k1',
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      // Exhaust maxSessionAttempts (5).
      for (var i = 0; i < 4; i++) {
        fakeNowMs += 35000;
        await scheduler.flushDue();
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }

      // A 6th enqueue without resetSessionAttempts hits SESSION_ATTEMPT_LIMIT.
      final afterFive = await db.getIntentByKey('cap-k1');
      expect(afterFive?.attemptCount, 5);
      await scheduler.enqueue(afterFive!.copyWith(nextRetryAtMs: fakeNowMs));
      await Future<void>.delayed(const Duration(milliseconds: 30));

      final paused = await db.getIntentByKey('cap-k1');
      expect(paused?.status, IntentStatus.unknown);
      expect(paused?.lastErrorCode, 'SESSION_ATTEMPT_LIMIT');

      // Come back online and tap manual Retry.
      server.offline = false;
      await repo.retryIntentManually(paused!);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final resolved = await db.getIntentByKey('cap-k1');
      expect(resolved?.status, IntentStatus.succeeded);
      expect(server.transfersByUserAndKey['alice']!.length, 1);
    });
  });
}
