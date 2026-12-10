import 'package:andx_transfer/data/storage/local_database.dart';
import 'package:andx_transfer/data/storage/secure_token_store.dart';
import 'package:andx_transfer/domain/models/account.dart';
import 'package:andx_transfer/domain/models/activity_item.dart';
import 'package:andx_transfer/domain/models/transfer_intent.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _MockFlutterSecureStorage extends Mock implements FlutterSecureStorage {}

void main() {
  sqfliteFfiInit();

  group('TokenStore security and redaction', () {
    test('SessionTokens.toString redacts access and refresh tokens', () {
      const tokens = SessionTokens(
        userId: 'alice',
        accessToken: 'secret-access-token-123',
        refreshToken: 'secret-refresh-token-456',
      );
      final str = tokens.toString();
      expect(str, contains('alice'));
      expect(str, contains('[REDACTED]'));
      expect(str, isNot(contains('secret-access-token-123')));
      expect(str, isNot(contains('secret-refresh-token-456')));
    });

    test('FlutterSecureTokenStore reads/writes/clears via FlutterSecureStorage', () async {
      final mockStorage = _MockFlutterSecureStorage();
      final backing = <String, String>{};

      when(() => mockStorage.write(key: any(named: 'key'), value: any(named: 'value')))
          .thenAnswer((inv) async {
        backing[inv.namedArguments[#key] as String] =
            inv.namedArguments[#value] as String;
      });
      when(() => mockStorage.read(key: any(named: 'key'))).thenAnswer((inv) async {
        return backing[inv.namedArguments[#key] as String];
      });
      when(() => mockStorage.delete(key: any(named: 'key'))).thenAnswer((inv) async {
        backing.remove(inv.namedArguments[#key] as String);
      });

      final store = FlutterSecureTokenStore(storage: mockStorage);
      const tokens = SessionTokens(
        userId: 'alice',
        accessToken: 'acc-1',
        refreshToken: 'ref-1',
      );
      await store.saveTokens(tokens);

      expect(await store.readActiveUserId(), 'alice');
      expect(await store.readTokens('alice'), tokens);

      await store.clearTokens('alice');
      expect(await store.readActiveUserId(), isNull);
      expect(await store.readTokens('alice'), isNull);
    });
  });

  group('LocalDatabase durability, bounds, version monotonicity, and isolation', () {
    late LocalDatabase db;

    setUp(() async {
      db = await LocalDatabase.open(
        dbPath: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
        maxPersistedHistory: 5,
      );
    });

    tearDown(() async {
      await db.close();
    });

    test('version-monotonic merge never regresses on lower version', () async {
      const v2 = ActivityItem(
        id: 'tx-1',
        sequence: 10001,
        version: 2,
        status: 'succeeded',
        amountUnits: '1000000',
        recipient: '0x1111111111111111111111111111111111111111',
        chainId: 31337,
        asset: 'TEST',
      );
      const v1Stale = ActivityItem(
        id: 'tx-1',
        sequence: 10001,
        version: 1,
        status: 'pending',
        amountUnits: '1000000',
        recipient: '0x1111111111111111111111111111111111111111',
        chainId: 31337,
        asset: 'TEST',
      );

      await db.mergeHistoryItems('alice', [v2]);
      await db.mergeHistoryItems('alice', [v1Stale]);

      final items = await db.getHistoryItems('alice');
      expect(items, hasLength(1));
      expect(items.first.version, 2);
      expect(items.first.status, 'succeeded');
    });

    test('history retention bounds rows per account without evicting pending intents', () async {
      await db.upsertIntent(
        const TransferIntent(
          idempotencyKey: 'alice-key-1',
          accountId: 'alice',
          recipient: '0x1111111111111111111111111111111111111111',
          chainId: 31337,
          amountUnits: '1000000',
          status: IntentStatus.queued,
          attemptCount: 0,
          nextRetryAtMs: 0,
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
      );

      final batch = List.generate(
        8,
        (i) => ActivityItem(
          id: 'tx-$i',
          sequence: i + 1,
          version: 1,
          status: 'succeeded',
          amountUnits: '1000000',
          recipient: '0x1111111111111111111111111111111111111111',
          chainId: 31337,
          asset: 'TEST',
        ),
      );
      await db.mergeHistoryItems('alice', batch);

      expect(await db.getHistoryCount('alice'), 5);
      final kept = await db.getHistoryItems('alice');
      expect(kept.map((e) => e.sequence), [8, 7, 6, 5, 4]);

      // Pending intent must remain untouched.
      final intents = await db.getRecoverableIntents('alice');
      expect(intents, hasLength(1));
      expect(intents.first.idempotencyKey, 'alice-key-1');
    });

    test('strictly isolates accounts for intents, history, and snapshots', () async {
      await db.upsertIntent(
        const TransferIntent(
          idempotencyKey: 'alice-k1',
          accountId: 'alice',
          recipient: '0x1111111111111111111111111111111111111111',
          chainId: 31337,
          amountUnits: '1000000',
          status: IntentStatus.queued,
          attemptCount: 0,
          nextRetryAtMs: 0,
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
      );
      await db.upsertAccountSnapshot(
        const AccountInfo(
          userId: 'alice',
          balanceUnits: '999000000',
          asset: 'TEST',
          decimals: 6,
          chainId: 31337,
        ),
        10,
      );

      expect(await db.getRecoverableIntents('bob'), isEmpty);
      expect(await db.getHistoryItems('bob'), isEmpty);
      expect(await db.getAccountSnapshot('bob'), isNull);
    });
  });
}
