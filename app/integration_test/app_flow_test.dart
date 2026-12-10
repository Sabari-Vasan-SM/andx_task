import 'package:andx_transfer/core/config/app_config.dart';
import 'package:andx_transfer/data/network/api_client.dart';
import 'package:andx_transfer/data/repositories/transfer_repository.dart';
import 'package:andx_transfer/data/scheduler/retry_scheduler.dart';
import 'package:andx_transfer/data/storage/local_database.dart';
import 'package:andx_transfer/data/storage/secure_token_store.dart';
import 'package:andx_transfer/data/workers/history_worker.dart';
import 'package:andx_transfer/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  testWidgets('Session screen boots cleanly with fixture accounts', (tester) async {
    final tokenStore = InMemoryTokenStore();
    final db = await LocalDatabase.open(
      dbPath: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    const config = AppConfig(apiBaseUrl: 'http://127.0.0.1:8080');
    final apiClient = AndxApiClient(config: config, tokenStore: tokenStore);
    final scheduler = RetryScheduler(
      database: db,
      apiClient: apiClient,
      config: config,
    );
    final repo = TransferRepository(
      apiClient: apiClient,
      database: db,
      tokenStore: tokenStore,
      scheduler: scheduler,
      config: config,
    );
    final worker = HistoryWorkerManager();

    addTearDown(() async {
      scheduler.stop();
      await worker.dispose();
      await db.close();
    });

    await tester.pumpWidget(
      AndxApp(
        repository: repo,
        workerManager: worker,
        config: config,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('open_lab_session_button')), findsOneWidget);
    await tester.tap(find.byKey(const Key('open_lab_session_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('login_alice')), findsOneWidget);
    expect(find.byKey(const Key('login_bob')), findsOneWidget);
  });
}
