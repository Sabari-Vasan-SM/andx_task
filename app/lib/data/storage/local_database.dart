import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../domain/models/account.dart';
import '../../domain/models/activity_item.dart';
import '../../domain/models/transfer_intent.dart';

/// Durable SQLite store for account-scoped pending transfer intents,
/// bounded history (<=2000 rows per account), and last-known account snapshots.
/// Never stores auth/refresh tokens.
class LocalDatabase {
  LocalDatabase._(this._db, {required this.maxPersistedHistory});

  final Database _db;
  final int maxPersistedHistory;

  static Future<LocalDatabase> open({
    String? dbPath,
    DatabaseFactory? factory,
    int maxPersistedHistory = 2000,
  }) async {
    final resolvedFactory = factory ?? databaseFactory;
    final resolvedPath =
        dbPath ?? p.join(await getDatabasesPath(), 'andx_transfer.db');

    final db = await resolvedFactory.openDatabase(
      resolvedPath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE pending_intents (
              idempotency_key TEXT PRIMARY KEY,
              account_id TEXT NOT NULL,
              recipient TEXT NOT NULL,
              chain_id INTEGER NOT NULL,
              amount_units TEXT NOT NULL,
              status TEXT NOT NULL,
              attempt_count INTEGER NOT NULL DEFAULT 0,
              next_retry_at_ms INTEGER NOT NULL DEFAULT 0,
              last_error_code TEXT,
              last_error_message TEXT,
              server_transfer_id TEXT,
              created_at_ms INTEGER NOT NULL,
              updated_at_ms INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE INDEX idx_intents_account_status
            ON pending_intents (account_id, status, created_at_ms)
          ''');

          await db.execute('''
            CREATE TABLE history_items (
              account_id TEXT NOT NULL,
              id TEXT NOT NULL,
              sequence INTEGER NOT NULL,
              version INTEGER NOT NULL,
              status TEXT NOT NULL,
              amount_units TEXT NOT NULL,
              recipient TEXT NOT NULL,
              chain_id INTEGER NOT NULL,
              asset TEXT NOT NULL,
              idempotency_key TEXT,
              PRIMARY KEY (account_id, id)
            )
          ''');
          await db.execute('''
            CREATE INDEX idx_history_account_order
            ON history_items (account_id, sequence DESC, id ASC)
          ''');

          await db.execute('''
            CREATE TABLE account_snapshots (
              account_id TEXT PRIMARY KEY,
              balance_units TEXT NOT NULL,
              asset TEXT NOT NULL,
              decimals INTEGER NOT NULL,
              chain_id INTEGER NOT NULL,
              updated_at_ms INTEGER NOT NULL
            )
          ''');
        },
      ),
    );

    return LocalDatabase._(db, maxPersistedHistory: maxPersistedHistory);
  }

  Future<void> close() => _db.close();

  // --- Pending Intents (never evicted by history retention) ---

  Future<void> upsertIntent(TransferIntent intent) async {
    await _db.insert(
      'pending_intents',
      _intentToRow(intent),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<TransferIntent?> getIntentByKey(String idempotencyKey) async {
    final rows = await _db.query(
      'pending_intents',
      where: 'idempotency_key = ?',
      whereArgs: [idempotencyKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _rowToIntent(rows.first);
  }

  /// Returns recoverable intents (queued, submitting, unknown) for an account.
  Future<List<TransferIntent>> getRecoverableIntents(String accountId) async {
    final rows = await _db.query(
      'pending_intents',
      where: 'account_id = ? AND status IN (?, ?, ?)',
      whereArgs: [
        accountId,
        IntentStatus.queued.name,
        IntentStatus.submitting.name,
        IntentStatus.unknown.name,
      ],
      orderBy: 'created_at_ms ASC',
    );
    return rows.map(_rowToIntent).toList(growable: false);
  }

  Future<List<TransferIntent>> getAllIntentsForAccount(String accountId) async {
    final rows = await _db.query(
      'pending_intents',
      where: 'account_id = ?',
      whereArgs: [accountId],
      orderBy: 'created_at_ms DESC',
    );
    return rows.map(_rowToIntent).toList(growable: false);
  }

  // --- Bounded Account-Scoped History ---

  /// Merges items with version monotonicity (never regresses on a lower version)
  /// and evicts rows beyond [maxPersistedHistory] for [accountId].
  Future<void> mergeHistoryItems(
    String accountId,
    List<ActivityItem> items,
  ) async {
    if (items.isEmpty) return;
    await _db.transaction((txn) async {
      final batch = txn.batch();
      for (final item in items) {
        batch.rawInsert(
          '''
          INSERT INTO history_items (
            account_id, id, sequence, version, status,
            amount_units, recipient, chain_id, asset, idempotency_key
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(account_id, id) DO UPDATE SET
            sequence = excluded.sequence,
            version = excluded.version,
            status = excluded.status,
            amount_units = excluded.amount_units,
            recipient = excluded.recipient,
            chain_id = excluded.chain_id,
            asset = excluded.asset,
            idempotency_key = COALESCE(excluded.idempotency_key, history_items.idempotency_key)
          WHERE excluded.version > history_items.version
          ''',
          [
            accountId,
            item.id,
            item.sequence,
            item.version,
            item.status,
            item.amountUnits,
            item.recipient.toLowerCase(),
            item.chainId,
            item.asset,
            item.idempotencyKey,
          ],
        );
      }
      await batch.commit(noResult: true);

      // Evict oldest rows beyond maxPersistedHistory for this account only.
      await txn.rawDelete(
        '''
        DELETE FROM history_items
        WHERE account_id = ?
          AND id NOT IN (
            SELECT id FROM history_items
            WHERE account_id = ?
            ORDER BY sequence DESC, id ASC
            LIMIT ?
          )
        ''',
        [accountId, accountId, maxPersistedHistory],
      );
    });
  }

  Future<List<ActivityItem>> getHistoryItems(
    String accountId, {
    int limit = 500,
  }) async {
    final rows = await _db.query(
      'history_items',
      where: 'account_id = ?',
      whereArgs: [accountId],
      orderBy: 'sequence DESC, id ASC',
      limit: limit,
    );
    return rows.map(_rowToActivity).toList(growable: false);
  }

  Future<int> getHistoryCount(String accountId) async {
    final result = await _db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM history_items WHERE account_id = ?',
      [accountId],
    );
    return (result.first['cnt'] as num?)?.toInt() ?? 0;
  }

  // --- Account Snapshot ---

  Future<void> upsertAccountSnapshot(AccountInfo info, int updatedAtMs) async {
    await _db.insert(
      'account_snapshots',
      {
        'account_id': info.userId,
        'balance_units': info.balanceUnits,
        'asset': info.asset,
        'decimals': info.decimals,
        'chain_id': info.chainId,
        'updated_at_ms': updatedAtMs,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<AccountInfo?> getAccountSnapshot(String accountId) async {
    final rows = await _db.query(
      'account_snapshots',
      where: 'account_id = ?',
      whereArgs: [accountId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return AccountInfo(
      userId: row['account_id'] as String,
      balanceUnits: row['balance_units'] as String,
      asset: row['asset'] as String,
      decimals: (row['decimals'] as num).toInt(),
      chainId: (row['chain_id'] as num).toInt(),
    );
  }

  static Map<String, Object?> _intentToRow(TransferIntent intent) => {
    'idempotency_key': intent.idempotencyKey,
    'account_id': intent.accountId,
    'recipient': intent.recipient.toLowerCase(),
    'chain_id': intent.chainId,
    'amount_units': intent.amountUnits,
    'status': intent.status.name,
    'attempt_count': intent.attemptCount,
    'next_retry_at_ms': intent.nextRetryAtMs,
    'last_error_code': intent.lastErrorCode,
    'last_error_message': intent.lastErrorMessage,
    'server_transfer_id': intent.serverTransferId,
    'created_at_ms': intent.createdAtMs,
    'updated_at_ms': intent.updatedAtMs,
  };

  static TransferIntent _rowToIntent(Map<String, Object?> row) {
    return TransferIntent(
      idempotencyKey: row['idempotency_key'] as String,
      accountId: row['account_id'] as String,
      recipient: row['recipient'] as String,
      chainId: (row['chain_id'] as num).toInt(),
      amountUnits: row['amount_units'] as String,
      status: IntentStatus.fromString(row['status'] as String),
      attemptCount: (row['attempt_count'] as num).toInt(),
      nextRetryAtMs: (row['next_retry_at_ms'] as num).toInt(),
      lastErrorCode: row['last_error_code'] as String?,
      lastErrorMessage: row['last_error_message'] as String?,
      serverTransferId: row['server_transfer_id'] as String?,
      createdAtMs: (row['created_at_ms'] as num).toInt(),
      updatedAtMs: (row['updated_at_ms'] as num).toInt(),
    );
  }

  static ActivityItem _rowToActivity(Map<String, Object?> row) {
    return ActivityItem(
      id: row['id'] as String,
      sequence: (row['sequence'] as num).toInt(),
      version: (row['version'] as num).toInt(),
      status: row['status'] as String,
      amountUnits: row['amount_units'] as String,
      recipient: row['recipient'] as String,
      chainId: (row['chain_id'] as num).toInt(),
      asset: row['asset'] as String,
      idempotencyKey: row['idempotency_key'] as String?,
    );
  }
}
