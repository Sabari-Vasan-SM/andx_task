import 'dart:async';

import 'package:andx_transfer/core/config/app_config.dart';
import 'package:andx_transfer/data/repositories/transfer_repository.dart';
import 'package:andx_transfer/data/workers/history_worker.dart';
import 'package:andx_transfer/domain/models/account.dart';
import 'package:andx_transfer/domain/models/activity_item.dart';
import 'package:andx_transfer/domain/models/transfer_intent.dart';
import 'package:andx_transfer/presentation/blocs/auth/auth_bloc.dart';
import 'package:andx_transfer/presentation/blocs/history/history_bloc.dart';
import 'package:andx_transfer/presentation/blocs/transfer/transfer_bloc.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockTransferRepository extends Mock implements TransferRepository {}

class _MockHistoryWorkerManager extends Mock implements HistoryWorkerManager {}

void main() {
  const validRecipient = '0x1111111111111111111111111111111111111111';

  group('AuthBloc', () {
    late _MockTransferRepository repo;
    late _MockHistoryWorkerManager worker;

    setUp(() {
      repo = _MockTransferRepository();
      worker = _MockHistoryWorkerManager();
      when(() => worker.cancelActive()).thenAnswer((_) async {});
      when(() => worker.dispose()).thenAnswer((_) async {});
      when(() => repo.logout(any())).thenAnswer((_) async {});
      when(() => repo.startRecoveryForAccount(any())).thenAnswer((_) async {});
    });

    blocTest<AuthBloc, AuthState>(
      'restores active session without replaying transfers',
      build: () {
        when(() => repo.restoreActiveUserId()).thenAnswer((_) async => 'alice');
        return AuthBloc(repository: repo, workerManager: worker);
      },
      act: (bloc) => bloc.add(const AuthRestoreRequested()),
      expect: () => [
        const AuthAuthenticated(userId: 'alice', generation: 1),
      ],
      verify: (_) {
        verify(() => repo.startRecoveryForAccount('alice')).called(1);
        verifyNever(() => repo.confirmAndQueueIntent(
          accountId: any(named: 'accountId'),
          recipient: any(named: 'recipient'),
          chainId: any(named: 'chainId'),
          amountUnits: any(named: 'amountUnits'),
          idempotencyKey: any(named: 'idempotencyKey'),
        ));
      },
    );

    test('logout during slow login prevents stale AuthAuthenticated emission', () async {
      final loginCompleter = Completer<String>();
      when(() => repo.login('alice')).thenAnswer((_) => loginCompleter.future);

      final bloc = AuthBloc(repository: repo, workerManager: worker);
      bloc.add(const AuthLoginRequested('alice'));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      bloc.add(const AuthLogoutRequested());
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(bloc.state, const AuthUnauthenticated());

      // Now complete the stale login future; generation guard must ignore it.
      loginCompleter.complete('alice');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(bloc.state, const AuthUnauthenticated());

      await bloc.close();
    });
  });

  group('HistoryBloc', () {
    late _MockTransferRepository repo;
    late _MockHistoryWorkerManager worker;

    setUp(() {
      repo = _MockTransferRepository();
      worker = _MockHistoryWorkerManager();
      when(() => worker.cancelActive()).thenAnswer((_) async {});
      when(() => repo.loadCachedAccount(any())).thenAnswer((_) async => null);
      when(() => repo.loadCachedHistory(any())).thenAnswer((_) async => const []);
    });

    test('mergeItems deduplicates, preserves higher version, and bounds memory', () {
      const v2 = ActivityItem(
        id: 'tx-1',
        sequence: 10,
        version: 2,
        status: 'succeeded',
        amountUnits: '1000000',
        recipient: validRecipient,
        chainId: 31337,
        asset: 'TEST',
      );
      const v1Stale = ActivityItem(
        id: 'tx-1',
        sequence: 10,
        version: 1,
        status: 'pending',
        amountUnits: '1000000',
        recipient: validRecipient,
        chainId: 31337,
        asset: 'TEST',
      );
      const older = ActivityItem(
        id: 'tx-0',
        sequence: 9,
        version: 1,
        status: 'succeeded',
        amountUnits: '1000000',
        recipient: validRecipient,
        chainId: 31337,
        asset: 'TEST',
      );

      final merged = HistoryBloc.mergeItems(
        existing: const [v2],
        incoming: const [v1Stale, older],
        maxMemoryRows: 2,
      );
      expect(merged.map((e) => e.id), ['tx-1', 'tx-0']);
      expect(merged.first.version, 2);
      expect(merged.first.status, 'succeeded');
    });

    test('out-of-order refresh / account switch discards stale alice response', () async {
      final aliceAccountCompleter = Completer<AccountInfo>();
      when(() => repo.fetchAccount('alice'))
          .thenAnswer((_) => aliceAccountCompleter.future);
      when(() => repo.fetchAccount('bob')).thenAnswer(
        (_) async => const AccountInfo(
          userId: 'bob',
          balanceUnits: '5000000',
          asset: 'TEST',
          decimals: 6,
          chainId: 31337,
        ),
      );
      when(() => repo.fetchHistoryPage('bob', limit: 50)).thenAnswer(
        (_) async => const HistoryPage(
          userId: 'bob',
          items: [],
          nextCursor: null,
          snapshot: 1,
        ),
      );

      final bloc = HistoryBloc(
        repository: repo,
        workerManager: worker,
        config: const AppConfig(apiBaseUrl: 'http://127.0.0.1:8080'),
      );

      bloc.add(const HistorySessionChanged(userId: 'alice', generation: 1));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      bloc.add(const HistorySessionChanged(userId: 'bob', generation: 2));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(bloc.state.accountId, 'bob');
      expect(bloc.state.account?.userId, 'bob');

      // Complete stale alice response.
      aliceAccountCompleter.complete(
        const AccountInfo(
          userId: 'alice',
          balanceUnits: '9999999',
          asset: 'TEST',
          decimals: 6,
          chainId: 31337,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(bloc.state.accountId, 'bob');
      expect(bloc.state.account?.userId, 'bob');
      await bloc.close();
    });
  });

  group('TransferBloc', () {
    late _MockTransferRepository repo;
    int keySeq = 0;

    setUp(() {
      repo = _MockTransferRepository();
      keySeq = 0;
      when(() => repo.getAllIntents(any())).thenAnswer((_) async => const []);
    });

    test('double confirmation creates one intent and keeps prior state immutable', () async {
      final confirmCompleter = Completer<TransferIntent>();
      when(
        () => repo.confirmAndQueueIntent(
          accountId: 'alice',
          recipient: validRecipient,
          chainId: 31337,
          amountUnits: '1000000',
          idempotencyKey: any(named: 'idempotencyKey'),
        ),
      ).thenAnswer((_) => confirmCompleter.future);

      final bloc = TransferBloc(
        repository: repo,
        generateKey: () => 'key-${++keySeq}',
      );
      bloc.add(const TransferSessionChanged(userId: 'alice', generation: 1));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      bloc.add(
        const TransferDraftUpdated(
          recipient: validRecipient,
          amountText: '1',
          chainId: 31337,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final stateBeforeConfirm = bloc.state;
      expect(stateBeforeConfirm.isDraftValid, isTrue);

      // Rapid double tap.
      bloc.add(const TransferConfirmed());
      bloc.add(const TransferConfirmed());
      await Future<void>.delayed(const Duration(milliseconds: 20));

      confirmCompleter.complete(
        const TransferIntent(
          idempotencyKey: 'key-2',
          accountId: 'alice',
          recipient: validRecipient,
          chainId: 31337,
          amountUnits: '1000000',
          status: IntentStatus.queued,
          attemptCount: 0,
          nextRetryAtMs: 0,
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      verify(
        () => repo.confirmAndQueueIntent(
          accountId: 'alice',
          recipient: validRecipient,
          chainId: 31337,
          amountUnits: '1000000',
          idempotencyKey: any(named: 'idempotencyKey'),
        ),
      ).called(1);

      expect(stateBeforeConfirm.intents, isEmpty);
      expect(bloc.state.intents, hasLength(1));
      await bloc.close();
    });
  });
}
