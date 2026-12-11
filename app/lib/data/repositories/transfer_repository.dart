import '../../core/config/app_config.dart';
import '../../domain/models/account.dart';
import '../../domain/models/activity_item.dart';
import '../../domain/models/transfer_intent.dart';
import '../network/api_client.dart';
import '../scheduler/retry_scheduler.dart';
import '../storage/local_database.dart';
import '../storage/secure_token_store.dart';

/// Repository coordinating secure tokens, durable SQLite storage, HTTP API,
/// and the DSA-backed RetryScheduler.
class TransferRepository {
  TransferRepository({
    required this.apiClient,
    required this.database,
    required this.tokenStore,
    required this.scheduler,
    this.config = const AppConfig(apiBaseUrl: 'http://10.0.2.2:8080'),
  });

  final AndxApiClient apiClient;
  final LocalDatabase database;
  final TokenStore tokenStore;
  final RetryScheduler scheduler;
  final AppConfig config;

  Future<String?> restoreActiveUserId() async {
    final userId = await tokenStore.readActiveUserId();
    if (userId == null) return null;
    final tokens = await tokenStore.readTokens(userId);
    if (tokens == null) return null;
    return userId;
  }

  Future<String> login(String userId) async {
    final tokens = await apiClient.login(userId);
    await scheduler.startForAccount(tokens.userId);
    return tokens.userId;
  }

  Future<void> logout(String userId) async {
    scheduler.stop();
    await tokenStore.clearTokens(userId);
  }

  Future<AccountInfo?> loadCachedAccount(String userId) {
    return database.getAccountSnapshot(userId);
  }

  Future<AccountInfo> fetchAccount(String userId) async {
    final info = await apiClient.getAccount(userId);
    await database.upsertAccountSnapshot(
      info,
      DateTime.now().millisecondsSinceEpoch,
    );
    return info;
  }

  Future<List<ActivityItem>> loadCachedHistory(String userId) {
    return database.getHistoryItems(userId, limit: config.maxMemoryHistory);
  }

  Future<HistoryPage> fetchHistoryPage(
    String userId, {
    String? cursor,
    int limit = 50,
  }) async {
    final page = await apiClient.getHistory(
      userId,
      limit: limit,
      cursor: cursor,
    );
    await database.mergeHistoryItems(userId, page.items);
    return page;
  }

  Future<void> mergeWorkerNormalizedItems(
    String userId,
    List<ActivityItem> items,
  ) {
    return database.mergeHistoryItems(userId, items);
  }

  Future<List<TransferIntent>> getAllIntents(String userId) {
    return database.getAllIntentsForAccount(userId);
  }

  /// Atomically persists a queued intent before any network request is made.
  /// Idempotent on [idempotencyKey] to protect against rapid double taps.
  Future<TransferIntent> confirmAndQueueIntent({
    required String accountId,
    required String recipient,
    required int chainId,
    required String amountUnits,
    required String idempotencyKey,
  }) async {
    final existing = await database.getIntentByKey(idempotencyKey);
    if (existing != null) {
      return existing;
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final intent = TransferIntent(
      idempotencyKey: idempotencyKey,
      accountId: accountId,
      recipient: recipient.toLowerCase(),
      chainId: chainId,
      amountUnits: amountUnits,
      status: IntentStatus.queued,
      attemptCount: 0,
      nextRetryAtMs: now,
      createdAtMs: now,
      updatedAtMs: now,
    );

    await database.upsertIntent(intent);
    await scheduler.enqueue(intent, priority: 1);
    return intent;
  }

  Future<void> retryIntentManually(TransferIntent intent) async {
    if (intent.status.isTerminal) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final updated = intent.copyWith(
      nextRetryAtMs: now,
      updatedAtMs: now,
      clearErrorCode: true,
      clearErrorMessage: true,
    );
    await database.upsertIntent(updated);
    await scheduler.enqueue(updated, priority: 0, resetSessionAttempts: true);
  }

  Future<void> startRecoveryForAccount(String userId) {
    return scheduler.startForAccount(userId);
  }

  Future<void> flushDue() => scheduler.flushDue();
}
