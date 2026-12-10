import 'dart:async';
import 'dart:io';

import 'package:andx_transfer/data/workers/history_worker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HistoryWorkerManager Isolate lifecycle', () {
    test('normalizes and deduplicates 10,000-row fixture in owned Isolate', () async {
      final manager = HistoryWorkerManager();
      final result = await manager.normalize10kHistory(
        accountId: 'alice',
        sessionGeneration: 1,
        isCurrentSession: (acc, gen) => acc == 'alice' && gen == 1,
      );

      expect(result.rawCount, 10000);
      expect(result.dedupedCount, 9000);
      expect(result.items.length, 500);
      expect(result.items.first.sequence, greaterThan(result.items.last.sequence));
      expect(manager.activeWorkerCount, 0);
      expect(manager.activeOpenPortSets, 0);
      await manager.dispose();
    });

    test('deterministic barrier race: cancels mid-job, then replaces and completes', () async {
      final manager = HistoryWorkerManager();
      final barrierReached = Completer<void>();
      final releaseBarrier = Completer<void>();

      final firstJob = manager.normalize10kHistory(
        accountId: 'alice',
        sessionGeneration: 1,
        isCurrentSession: (acc, gen) => acc == 'alice' && gen == 1,
        onBarrierReached: barrierReached,
        releaseBarrier: releaseBarrier.future,
      );

      await barrierReached.future;
      expect(manager.activeWorkerCount, 1);

      // Cancel mid-job and verify WorkerCancelledException.
      final cancelFuture = expectLater(
        firstJob,
        throwsA(isA<WorkerCancelledException>()),
      );
      await manager.cancelActive();
      await cancelFuture;
      expect(manager.activeWorkerCount, 0);

      // Spawn replacement and verify clean completion.
      final replacement = await manager.normalize10kHistory(
        accountId: 'alice',
        sessionGeneration: 2,
        isCurrentSession: (acc, gen) => acc == 'alice' && gen == 2,
      );
      expect(replacement.dedupedCount, 9000);
      expect(manager.activeWorkerCount, 0);
      await manager.dispose();
    });

    test('retries once on crash, then exposes WorkerFailedException if persistent', () async {
      final manager = HistoryWorkerManager();

      final recovered = await manager.normalize10kHistory(
        accountId: 'alice',
        sessionGeneration: 1,
        isCurrentSession: (_, _) => true,
        simulateFirstCrash: true,
      );
      expect(recovered.dedupedCount, 9000);

      await expectLater(
        manager.normalize10kHistory(
          accountId: 'alice',
          sessionGeneration: 1,
          isCurrentSession: (_, _) => true,
          simulateAlwaysCrash: true,
        ),
        throwsA(isA<WorkerFailedException>()),
      );
      await manager.dispose();
    });

    test('20 start/cancel/replace/dispose cycles keep ports and memory bounded', () async {
      final rssBefore = ProcessInfo.currentRss;
      for (var i = 0; i < 20; i++) {
        final manager = HistoryWorkerManager();
        final barrier = Completer<void>();
        final release = Completer<void>();

        final job1 = manager.normalize10kHistory(
          accountId: 'alice',
          sessionGeneration: i + 1,
          isCurrentSession: (_, gen) => gen == i + 1,
          onBarrierReached: barrier,
          releaseBarrier: release.future,
        );
        final job1Expectation = expectLater(
          job1,
          throwsA(isA<WorkerCancelledException>()),
        );
        await barrier.future;

        // Replace with a second job (implicitly cancels job1), then dispose.
        final job2 = manager.normalize10kHistory(
          accountId: 'alice',
          sessionGeneration: i + 1,
          isCurrentSession: (_, gen) => gen == i + 1,
        );
        await job1Expectation;
        await job2;

        await manager.dispose();
        expect(manager.activeWorkerCount, 0);
        expect(manager.activeOpenPortSets, 0);
      }
      final rssAfter = ProcessInfo.currentRss;
      final rssDeltaMb = (rssAfter - rssBefore) / (1024 * 1024);
      // Bounded memory growth across 20 full Isolate spawn/kill cycles (< 64 MB).
      expect(rssDeltaMb, lessThan(64.0));
    });
  });
}
