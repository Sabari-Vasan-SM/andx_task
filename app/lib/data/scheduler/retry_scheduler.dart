import 'dart:async';
import 'dart:math';

import '../../core/config/app_config.dart';
import '../../core/dsa/indexed_priority_queue.dart';
import '../../domain/models/activity_item.dart';
import '../../domain/models/transfer_intent.dart';
import '../network/api_client.dart';
import '../storage/local_database.dart';

typedef ClockNowMs = int Function();
typedef RandomFraction = double Function();

/// Per-session durable retry scheduler backed by @dsa-dev's IndexedPriorityQueue.
/// Rebuilt from SQLite on startup/login and stopped on logout/account switch.
class RetryScheduler {
  RetryScheduler({
    required this.database,
    required this.apiClient,
    this.config = const AppConfig(apiBaseUrl: 'http://10.0.2.2:8080'),
    ClockNowMs? nowMs,
    RandomFraction? nextRandom,
    this.onIntentUpdated,
    this.onTransferSucceeded,
  }) : _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
       _nextRandom = nextRandom ?? Random().nextDouble;

  final LocalDatabase database;
  final AndxApiClient apiClient;
  final AppConfig config;
  final ClockNowMs _nowMs;
  final RandomFraction _nextRandom;

  final void Function(TransferIntent intent)? onIntentUpdated;
  final void Function(String accountId, ActivityItem item)? onTransferSucceeded;

  final IndexedPriorityQueue _queue = IndexedPriorityQueue();
  final Set<String> _inFlightKeys = <String>{};
  final Map<String, int> _sessionAttempts = <String, int>{};

  String? _activeAccountId;
  int _sessionGeneration = 0;
  Timer? _wakeTimer;
  bool _isFlushing = false;

  int get queueSize => _queue.size;
  int get inFlightCount => _inFlightKeys.length;
  String? get activeAccountId => _activeAccountId;

  /// Qualifies queue entry ID with accountId so jobs are strictly account-scoped.
  static String qualifyJobId(String accountId, String idempotencyKey) =>
      '$accountId:$idempotencyKey';

  /// Starts scheduler for [accountId] and rebuilds the queue from durable SQLite intents.
  Future<void> startForAccount(String accountId) async {
    stop();
    _activeAccountId = accountId;
    final gen = _sessionGeneration;

    final pending = await database.getRecoverableIntents(accountId);
    if (gen != _sessionGeneration || _activeAccountId != accountId) return;

    final now = _nowMs();
    for (final intent in pending) {
      final due = intent.nextRetryAtMs > 0 ? intent.nextRetryAtMs : now;
      _queue.upsert(
        ScheduleEntry(
          id: qualifyJobId(accountId, intent.idempotencyKey),
          dueMs: due,
          priority: intent.status == IntentStatus.unknown ? 1 : 2,
        ),
      );
    }
    await flushDue();
  }

  /// Stops all scheduling for the current session and clears the in-memory queue.
  void stop() {
    _sessionGeneration++;
    _activeAccountId = null;
    _wakeTimer?.cancel();
    _wakeTimer = null;
    _queue.clear();
    _inFlightKeys.clear();
    _sessionAttempts.clear();
    _isFlushing = false;
  }

  /// Enqueues or updates a durable intent in the active session's queue.
  Future<void> enqueue(
    TransferIntent intent, {
    int priority = 2,
    bool resetSessionAttempts = false,
  }) async {
    if (_activeAccountId != intent.accountId) return;
    if (resetSessionAttempts) {
      _sessionAttempts.remove(intent.idempotencyKey);
    }
    final now = _nowMs();
    final due = intent.nextRetryAtMs > 0 ? intent.nextRetryAtMs : now;
    _queue.upsert(
      ScheduleEntry(
        id: qualifyJobId(intent.accountId, intent.idempotencyKey),
        dueMs: due,
        priority: priority,
      ),
    );
    await flushDue();
  }

  /// Flushes due jobs up to [AppConfig.maxConcurrentSends], preventing overlapping flushes.
  Future<void> flushDue() async {
    final accountId = _activeAccountId;
    final gen = _sessionGeneration;
    if (accountId == null || _isFlushing) return;
    _isFlushing = true;

    try {
      while (_activeAccountId == accountId &&
          gen == _sessionGeneration &&
          _inFlightKeys.length < config.maxConcurrentSends) {
        final availableSlots = config.maxConcurrentSends - _inFlightKeys.length;
        if (availableSlots <= 0) break;

        final now = _nowMs();
        final dueEntries = _queue.popDue(now, availableSlots);
        if (dueEntries.isEmpty) break;

        for (final entry in dueEntries) {
          final sep = entry.id.indexOf(':');
          if (sep <= 0) continue;
          final entryAccount = entry.id.substring(0, sep);
          final key = entry.id.substring(sep + 1);
          if (entryAccount != accountId) continue;
          if (_inFlightKeys.contains(key)) continue;

          _inFlightKeys.add(key);
          // Run concurrently up to maxConcurrentSends.
          unawaited(_executeJob(accountId, gen, key));
        }
      }
      _scheduleNextWake();
    } finally {
      _isFlushing = false;
    }
  }

  void _scheduleNextWake() {
    _wakeTimer?.cancel();
    _wakeTimer = null;
    if (_activeAccountId == null) return;
    final next = _queue.peek();
    if (next == null) return;

    final delayMs = max(0, next.dueMs - _nowMs());
    _wakeTimer = Timer(Duration(milliseconds: delayMs), () {
      unawaited(flushDue());
    });
  }

  Future<void> _executeJob(String accountId, int gen, String key) async {
    try {
      if (gen != _sessionGeneration || _activeAccountId != accountId) return;
      final intent = await database.getIntentByKey(key);
      if (intent == null ||
          intent.accountId != accountId ||
          intent.status.isTerminal) {
        return;
      }

      final sessionCount = (_sessionAttempts[key] ?? 0) + 1;
      if (sessionCount > config.maxSessionAttempts) {
        final capped = intent.copyWith(
          status: IntentStatus.unknown,
          lastErrorCode: 'SESSION_ATTEMPT_LIMIT',
          lastErrorMessage:
              'Paused after ${config.maxSessionAttempts} attempts in this session. Tap Retry to resume.',
          updatedAtMs: _nowMs(),
        );
        await database.upsertIntent(capped);
        if (gen == _sessionGeneration && _activeAccountId == accountId) {
          onIntentUpdated?.call(capped);
        }
        return;
      }
      _sessionAttempts[key] = sessionCount;

      final submitting = intent.copyWith(
        status: IntentStatus.submitting,
        attemptCount: intent.attemptCount + 1,
        updatedAtMs: _nowMs(),
        clearErrorCode: true,
        clearErrorMessage: true,
      );
      await database.upsertIntent(submitting);
      if (gen == _sessionGeneration && _activeAccountId == accountId) {
        onIntentUpdated?.call(submitting);
      }

      ActivityItem? committedItem;
      if (intent.status == IntentStatus.unknown) {
        // Reconcile by key first; 404 alone does NOT prove the prior request never committed.
        committedItem = await apiClient.getTransferByKey(accountId, key);
      }

      committedItem ??= await apiClient.postTransfer(accountId, submitting);

      final succeeded = submitting.copyWith(
        status: IntentStatus.succeeded,
        serverTransferId: committedItem.id,
        updatedAtMs: _nowMs(),
        clearErrorCode: true,
        clearErrorMessage: true,
      );
      await database.upsertIntent(succeeded);
      await database.mergeHistoryItems(accountId, [committedItem]);

      if (gen == _sessionGeneration && _activeAccountId == accountId) {
        onIntentUpdated?.call(succeeded);
        onTransferSucceeded?.call(accountId, committedItem);
      }
    } on TerminalApiException catch (e) {
      if (gen != _sessionGeneration || _activeAccountId != accountId) return;
      final latest = await database.getIntentByKey(key);
      if (latest == null) return;
      final rejected = latest.copyWith(
        status: IntentStatus.rejected,
        lastErrorCode: e.code,
        lastErrorMessage: e.message,
        updatedAtMs: _nowMs(),
      );
      await database.upsertIntent(rejected);
      if (gen == _sessionGeneration && _activeAccountId == accountId) {
        onIntentUpdated?.call(rejected);
      }
    } on SessionExpiredException {
      // Do NOT mark transfer as failed; leave as unknown/queued for re-auth.
      final latest = await database.getIntentByKey(key);
      if (latest != null && !latest.status.isTerminal) {
        final paused = latest.copyWith(
          status: IntentStatus.unknown,
          lastErrorCode: 'SESSION_EXPIRED',
          lastErrorMessage: 'Session expired; sign in to reconcile.',
          updatedAtMs: _nowMs(),
        );
        await database.upsertIntent(paused);
        if (gen == _sessionGeneration && _activeAccountId == accountId) {
          onIntentUpdated?.call(paused);
        }
      }
    } on TransientApiException catch (e) {
      final latest = await database.getIntentByKey(key);
      if (latest == null || latest.status.isTerminal) return;
      final nextDelayMs = computeBackoffMs(
        attempt: latest.attemptCount,
        retryAfter: e.retryAfter,
      );
      final nextRetryAt = _nowMs() + nextDelayMs;
      final unknownIntent = latest.copyWith(
        status: IntentStatus.unknown,
        nextRetryAtMs: nextRetryAt,
        lastErrorCode: e.code ?? 'TRANSIENT_ERROR',
        lastErrorMessage: e.message,
        updatedAtMs: _nowMs(),
      );
      await database.upsertIntent(unknownIntent);

      if (gen == _sessionGeneration && _activeAccountId == accountId) {
        onIntentUpdated?.call(unknownIntent);
        if ((_sessionAttempts[key] ?? 0) < config.maxSessionAttempts) {
          _queue.upsert(
            ScheduleEntry(
              id: qualifyJobId(accountId, key),
              dueMs: nextRetryAt,
              priority: 1,
            ),
          );
        }
      }
    } finally {
      _inFlightKeys.remove(key);
      if (gen == _sessionGeneration && _activeAccountId == accountId) {
        _scheduleNextWake();
        if (_queue.isNotEmpty) {
          final next = _queue.peek();
          if (next != null && next.dueMs <= _nowMs()) {
            unawaited(flushDue());
          }
        }
      }
    }
  }

  /// Bounded exponential backoff + jitter + Retry-After floor.
  int computeBackoffMs({required int attempt, Duration? retryAfter}) {
    const baseMs = 1000;
    const maxMs = 30000;
    final shift = attempt <= 0 ? 0 : (attempt - 1).clamp(0, 10);
    final expMs = min(maxMs, baseMs * (1 << shift));
    final jitterFactor = 0.5 + 0.5 * _nextRandom().clamp(0.0, 1.0);
    final jitteredMs = (expMs * jitterFactor).round();
    final retryAfterMs = retryAfter?.inMilliseconds ?? 0;
    return max(jitteredMs, retryAfterMs);
  }
}
