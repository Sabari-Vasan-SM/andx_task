import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:andx_transfer/app.dart';
import 'package:andx_transfer/core/config/app_config.dart';
import 'package:andx_transfer/data/network/api_client.dart';
import 'package:andx_transfer/data/repositories/transfer_repository.dart';
import 'package:andx_transfer/data/scheduler/retry_scheduler.dart';
import 'package:andx_transfer/data/storage/local_database.dart';
import 'package:andx_transfer/data/storage/secure_token_store.dart';
import 'package:andx_transfer/data/workers/history_worker.dart';
import 'package:andx_transfer/domain/models/activity_item.dart';
import 'package:andx_transfer/domain/models/transfer_intent.dart';
import 'package:andx_transfer/presentation/theme/andx_theme.dart';
import 'package:andx_transfer/presentation/widgets/skeleton_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _WidgetLabServer {
  final Map<String, BigInt> balances = {
    'alice': BigInt.parse('1000000000000'),
    'bob': BigInt.parse('1000000000000'),
  };
  final Map<String, Map<String, Map<String, dynamic>>> transfersByUserAndKey = {
    'alice': {},
    'bob': {},
  };
  int seq = 10000;
  bool dropAfterCommitOnce = false;
  Completer<void>? accountGate;

  MockClient client() {
    return MockClient((request) async {
      final path = request.url.path;
      if (path == '/v1/session' && request.method == 'POST') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final userId = body['userId'] as String;
        return http.Response(
          jsonEncode({
            'userId': userId,
            'accessToken': 'acc-$userId',
            'refreshToken': 'ref-$userId',
            'tokenType': 'Bearer',
          }),
          200,
        );
      }
      final userId = request.headers['Authorization']?.replaceFirst('Bearer acc-', '');
      if (userId == null || !balances.containsKey(userId)) {
        return http.Response(jsonEncode({'code': 'ACCESS_INVALID'}), 401);
      }
      if (path == '/v1/account') {
        if (accountGate != null) {
          await accountGate!.future;
        }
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
      if (path == '/v1/history') {
        final items = transfersByUserAndKey[userId]!.values.toList();
        return http.Response(
          jsonEncode({
            'userId': userId,
            'items': items,
            'nextCursor': null,
            'snapshot': seq,
          }),
          200,
        );
      }
      if (path == '/v1/transfers/by-key') {
        final key = request.url.queryParameters['key'];
        final item = transfersByUserAndKey[userId]![key];
        if (item == null) {
          return http.Response(jsonEncode({'code': 'NOT_FOUND'}), 404);
        }
        return http.Response(jsonEncode(item), 200);
      }
      if (path == '/v1/transfers' && request.method == 'POST') {
        final key = request.headers['Idempotency-Key']!;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final existing = transfersByUserAndKey[userId]![key];
        if (existing != null) {
          return http.Response(jsonEncode(existing), 200);
        }
        final amt = BigInt.parse(body['amountUnits'] as String);
        balances[userId] = balances[userId]! - amt;
        seq++;
        final item = {
          'id': 'tx-$seq',
          'sequence': seq,
          'version': 1,
          'status': 'succeeded',
          'amountUnits': body['amountUnits'],
          'recipient': (body['recipient'] as String).toLowerCase(),
          'chainId': body['chainId'],
          'asset': 'TEST',
          'idempotencyKey': key,
        };
        transfersByUserAndKey[userId]![key] = item;
        if (dropAfterCommitOnce) {
          dropAfterCommitOnce = false;
          throw const SocketException('Dropped after commit');
        }
        return http.Response(jsonEncode(item), 201);
      }
      return http.Response('Not found', 404);
    });
  }
}

Future<({AndxApp app, LocalDatabase db, RetryScheduler scheduler, HistoryWorkerManager worker, _WidgetLabServer server})>
_buildTestApp() async {
  final server = _WidgetLabServer();
  final tokenStore = InMemoryTokenStore();
  final db = await LocalDatabase.open(
    dbPath: inMemoryDatabasePath,
    factory: databaseFactoryFfi,
  );
  const config = AppConfig(apiBaseUrl: 'http://127.0.0.1:8080');

  void Function(String userId)? cbSessionExpired;
  void Function(TransferIntent intent)? cbIntentUpdated;
  void Function(String accountId, ActivityItem item)? cbTransferSucceeded;

  final apiClient = AndxApiClient(
    config: config,
    tokenStore: tokenStore,
    httpClient: server.client(),
    onSessionExpired: (u) => cbSessionExpired?.call(u),
  );
  final scheduler = RetryScheduler(
    database: db,
    apiClient: apiClient,
    config: config,
    onIntentUpdated: (i) => cbIntentUpdated?.call(i),
    onTransferSucceeded: (a, item) => cbTransferSucceeded?.call(a, item),
  );
  final repo = TransferRepository(
    apiClient: apiClient,
    database: db,
    tokenStore: tokenStore,
    scheduler: scheduler,
    config: config,
  );
  final worker = HistoryWorkerManager();

  final app = AndxApp(
    repository: repo,
    workerManager: worker,
    config: config,
    onRegisterCallbacks: ({
      required void Function(String userId) onSessionExpired,
      required void Function(TransferIntent intent) onIntentUpdated,
      required void Function(String accountId, ActivityItem item) onTransferSucceeded,
    }) {
      cbSessionExpired = onSessionExpired;
      cbIntentUpdated = onIntentUpdated;
      cbTransferSucceeded = onTransferSucceeded;
    },
  );
  return (app: app, db: db, scheduler: scheduler, worker: worker, server: server);
}

void main() {
  sqfliteFfiInit();

  testWidgets('App-level success flow: sign in as alice and complete transfer', (tester) async {
    final env = await tester.runAsync(() => _buildTestApp());
    if (env == null) fail('Failed to build test app');
    addTearDown(() async {
      await tester.runAsync(() async {
        env.scheduler.stop();
        await env.worker.dispose();
        await env.db.close();
      });
    });

    await tester.pumpWidget(env.app);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    // Tap through Splash -> Session screen
    await tester.ensureVisible(find.byKey(const Key('open_lab_session_button')));
    await tester.tap(find.byKey(const Key('open_lab_session_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const Key('login_alice')));
    for (var i = 0; i < 30; i++) {
      await tester.pump();
      if (find.text('1000000 TEST').evaluate().isNotEmpty) break;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    }
    expect(find.text('Account: alice'), findsOneWidget);

    await tester.tap(find.byKey(const Key('new_transfer_fab')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.enterText(
      find.byKey(const Key('recipient_field')),
      '0x1111111111111111111111111111111111111111',
    );
    await tester.pump();
    await tester.enterText(find.byKey(const Key('amount_field')), '1.5');
    await tester.pump();
    await tester.pump();

    await tester.ensureVisible(find.byKey(const Key('confirm_transfer_button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('confirm_transfer_button')));
    for (var i = 0; i < 30; i++) {
      await tester.pump();
      if (find.text('Succeeded').evaluate().isNotEmpty) break;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    }

    expect(find.text('Succeeded'), findsOneWidget);
    expect(env.server.transfersByUserAndKey['alice']!.length, 1);
    expect(env.server.balances['alice'], BigInt.parse('999998500000'));
  });

  testWidgets('App-level recovery flow: lost response shows Unknown then reconciles cleanly', (tester) async {
    final env = await tester.runAsync(() => _buildTestApp());
    if (env == null) fail('Failed to build test app');
    addTearDown(() async {
      await tester.runAsync(() async {
        env.scheduler.stop();
        await env.worker.dispose();
        await env.db.close();
      });
    });

    env.server.dropAfterCommitOnce = true;

    await tester.pumpWidget(env.app);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    // Tap through Splash -> Session screen
    await tester.ensureVisible(find.byKey(const Key('open_lab_session_button')));
    await tester.tap(find.byKey(const Key('open_lab_session_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const Key('login_alice')));
    for (var i = 0; i < 30; i++) {
      await tester.pump();
      if (find.text('1000000 TEST').evaluate().isNotEmpty) break;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    }

    await tester.tap(find.byKey(const Key('new_transfer_fab')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.enterText(
      find.byKey(const Key('recipient_field')),
      '0x1111111111111111111111111111111111111111',
    );
    await tester.pump();
    await tester.enterText(find.byKey(const Key('amount_field')), '2');
    await tester.pump();
    await tester.pump();

    await tester.ensureVisible(find.byKey(const Key('confirm_transfer_button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('confirm_transfer_button')));
    for (var i = 0; i < 30; i++) {
      await tester.pump();
      if (find.text('Unknown / Reconciling (server may have committed)').evaluate().isNotEmpty) {
        break;
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    }

    // Must NOT show Succeeded when response was lost; shows Unknown / Reconciling.
    expect(
      find.text('Unknown / Reconciling (server may have committed)'),
      findsOneWidget,
    );
    expect(env.server.transfersByUserAndKey['alice']!.length, 1);

    // Tap manual Reconcile / Retry Now and verify reconciliation to Succeeded with 1 debit.
    await tester.ensureVisible(find.byKey(const Key('retry_intent_button')));
    await tester.tap(find.byKey(const Key('retry_intent_button')));
    for (var i = 0; i < 30; i++) {
      await tester.pump();
      if (find.text('Succeeded').evaluate().isNotEmpty) break;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    }

    expect(find.text('Succeeded'), findsOneWidget);
    expect(env.server.transfersByUserAndKey['alice']!.length, 1);
    expect(env.server.balances['alice'], BigInt.parse('999998000000'));
  });

  testWidgets('Large-text accessibility scale (2.0x) renders without overflow', (tester) async {
    final env = await tester.runAsync(() => _buildTestApp());
    if (env == null) fail('Failed to build test app');
    addTearDown(() async {
      await tester.runAsync(() async {
        env.scheduler.stop();
        await env.worker.dispose();
        await env.db.close();
      });
    });

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
        child: env.app,
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(find.byKey(const Key('open_lab_session_button')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('open_lab_session_button')));
    await tester.tap(find.byKey(const Key('open_lab_session_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('login_alice')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Splash screen & skeleton loading placeholders render cleanly', (tester) async {
    final env = await tester.runAsync(() => _buildTestApp());
    if (env == null) fail('Failed to build test app');
    addTearDown(() async {
      await tester.runAsync(() async {
        env.scheduler.stop();
        await env.worker.dispose();
        await env.db.close();
      });
    });

    env.server.accountGate = Completer<void>();

    await tester.pumpWidget(env.app);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    // Splash screen assertions
    expect(find.text('ANDX Lab'), findsOneWidget);
    expect(find.text('chainId 31337'), findsOneWidget);
    expect(find.byKey(const Key('open_lab_session_button')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('open_lab_session_button')));
    await tester.tap(find.byKey(const Key('open_lab_session_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Sign in while /v1/account is gated -> skeleton placeholders must show
    await tester.tap(find.byKey(const Key('login_alice')));
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.byKey(const Key('account_balance_skeleton')).evaluate().isNotEmpty) {
        break;
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    }
    expect(find.byKey(const Key('account_balance_skeleton')), findsOneWidget);
    expect(find.byKey(const Key('history_list_skeleton')), findsOneWidget);

    // Release gate -> skeletons replaced by real balance
    env.server.accountGate!.complete();
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('1000000 TEST').evaluate().isNotEmpty) break;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    }
    expect(find.byKey(const Key('account_balance_skeleton')), findsNothing);
    expect(find.text('1000000 TEST'), findsOneWidget);
  });

  testWidgets('TransferSubmittingSkeleton renders cleanly in monochrome theme', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AndxTheme.light(),
        home: const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: TransferSubmittingSkeleton(),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('transfer_submitting_skeleton')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Expandable Recent Activity card reveals full details and collapses on second tap', (tester) async {
    final env = await tester.runAsync(() => _buildTestApp());
    if (env == null) fail('Failed to build test app');
    addTearDown(() async {
      await tester.runAsync(() async {
        env.scheduler.stop();
        await env.worker.dispose();
        await env.db.close();
      });
    });

    env.server.transfersByUserAndKey['alice']!['exp-key-1'] = {
      'id': 'tx-expand-1',
      'sequence': 10001,
      'version': 1,
      'status': 'succeeded',
      'amountUnits': '1500000',
      'recipient': '0xabcdef1234567890abcdef1234567890abcdef12',
      'chainId': 31337,
      'asset': 'TEST',
      'idempotencyKey': 'exp-key-1',
    };

    await tester.pumpWidget(env.app);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    await tester.ensureVisible(find.byKey(const Key('open_lab_session_button')));
    await tester.tap(find.byKey(const Key('open_lab_session_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const Key('login_alice')));
    for (var i = 0; i < 30; i++) {
      await tester.pump();
      if (find.byKey(const ValueKey('activity_tx-expand-1')).evaluate().isNotEmpty) {
        break;
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    }

    final cardFinder = find.byKey(const ValueKey('activity_tx-expand-1'));
    final detailsFinder = find.byKey(const ValueKey('activity_details_tx-expand-1'));
    expect(cardFinder, findsOneWidget);
    expect(detailsFinder, findsNothing);

    await tester.ensureVisible(cardFinder);
    await tester.tap(cardFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(detailsFinder, findsOneWidget);
    expect(find.text('0xabcdef1234567890abcdef1234567890abcdef12'), findsOneWidget);
    expect(find.text('tx-expand-1'), findsOneWidget);
    expect(find.text('exp-key-1'), findsOneWidget);
    expect(find.text('1.5 TEST (1500000 units)'), findsOneWidget);
    expect(find.text('31337'), findsOneWidget);

    // Tap again to collapse.
    await tester.tap(cardFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(detailsFinder, findsNothing);
  });
}
