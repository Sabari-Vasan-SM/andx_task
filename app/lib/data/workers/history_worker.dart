import 'dart:async';
import 'dart:isolate';

import 'package:equatable/equatable.dart';

import '../../domain/models/activity_item.dart';

class WorkerJobResult extends Equatable {
  const WorkerJobResult({
    required this.accountId,
    required this.sessionGeneration,
    required this.jobId,
    required this.items,
    required this.rawCount,
    required this.dedupedCount,
  });

  final String accountId;
  final int sessionGeneration;
  final int jobId;
  final List<ActivityItem> items;
  final int rawCount;
  final int dedupedCount;

  @override
  List<Object?> get props => [
    accountId,
    sessionGeneration,
    jobId,
    items,
    rawCount,
    dedupedCount,
  ];
}

class WorkerCancelledException implements Exception {
  const WorkerCancelledException();
  @override
  String toString() => 'WorkerCancelledException';
}

class WorkerFailedException implements Exception {
  const WorkerFailedException(this.message);
  final String message;
  @override
  String toString() => 'WorkerFailedException: $message';
}

/// Generates a deterministic 10,000-row raw fixture (with duplicates & out-of-order rows)
/// without making network calls or passing any auth tokens.
List<Map<String, dynamic>> generateDeterministic10kFixture(String accountId) {
  final rows = <Map<String, dynamic>>[];
  for (var i = 0; i < 10000; i++) {
    // Introduce deterministic duplicates every 10th row to exercise dedup & version merge.
    final logicalIdx = (i % 10 == 9) ? i - 1 : i;
    final version = (i % 10 == 9) ? 2 : 1;
    final seq = (10000 - logicalIdx) + 1;
    rows.add({
      'id': 'fx_${accountId}_${logicalIdx.toString().padLeft(5, '0')}',
      'sequence': seq,
      'version': version,
      'status': version == 2 ? 'succeeded' : 'pending',
      'amountUnits': ((logicalIdx + 1) * 100000).toString(),
      'recipient': '0x1111111111111111111111111111111111111111',
      'chainId': 31337,
      'asset': 'TEST',
      'idempotencyKey': null,
    });
  }
  return rows;
}

class _ActiveIsolateHandle {
  _ActiveIsolateHandle({
    required this.jobId,
    required this.isolate,
    required this.resultPort,
    required this.errorPort,
    required this.exitPort,
    required this.completer,
    required this.onDisposed,
    this.barrierReachedCompleter,
  });

  final int jobId;
  final Isolate isolate;
  final ReceivePort resultPort;
  final ReceivePort errorPort;
  final ReceivePort exitPort;
  final Completer<WorkerJobResult> completer;
  final void Function() onDisposed;
  final Completer<void>? barrierReachedCompleter;
  StreamSubscription<dynamic>? resultSub;
  StreamSubscription<dynamic>? errorSub;
  StreamSubscription<dynamic>? exitSub;
  SendPort? isolateControlPort;
  bool disposed = false;

  Future<void> cleanup({bool killIsolate = false}) async {
    if (disposed) return;
    disposed = true;
    onDisposed();
    if (killIsolate) {
      isolate.kill(priority: Isolate.immediate);
    }
    await resultSub?.cancel();
    await errorSub?.cancel();
    await exitSub?.cancel();
    resultPort.close();
    errorPort.close();
    exitPort.close();
  }
}

/// Manages at most one owned background Isolate for CPU-bound history normalization.
/// Supports explicit spawn, barrier-controlled cancellation, kill-before-replace,
/// port cleanup, generation/account/job tagging, and retry-once on worker crash.
class HistoryWorkerManager {
  _ActiveIsolateHandle? _active;
  int _nextJobId = 0;
  int _activeOpenPortSets = 0;
  int _totalSpawned = 0;
  bool _isDisposed = false;

  int get activeWorkerCount => _active == null ? 0 : 1;
  int get activeOpenPortSets => _activeOpenPortSets;
  int get totalSpawned => _totalSpawned;

  /// Cancels any active worker and awaits its exit/cleanup before returning.
  Future<void> cancelActive() async {
    final current = _active;
    if (current == null) return;
    _active = null;

    final exitFuture = current.exitSub != null
        ? current.completer.future.catchError(
            (_) => const WorkerJobResult(
              accountId: '',
              sessionGeneration: -1,
              jobId: -1,
              items: [],
              rawCount: 0,
              dedupedCount: 0,
            ),
          )
        : Future<void>.value();

    if (!current.completer.isCompleted) {
      current.completer.completeError(const WorkerCancelledException());
    }
    await current.cleanup(killIsolate: true);
    await exitFuture.timeout(
      const Duration(seconds: 2),
      onTimeout: () => const WorkerJobResult(
        accountId: '',
        sessionGeneration: -1,
        jobId: -1,
        items: [],
        rawCount: 0,
        dedupedCount: 0,
      ),
    );
  }

  /// Runs 10,000-row normalization/dedup in an owned Isolate, retrying at most once on crash.
  Future<WorkerJobResult> normalize10kHistory({
    required String accountId,
    required int sessionGeneration,
    required bool Function(String accountId, int generation) isCurrentSession,
    int maxReturnRows = 500,
    List<Map<String, dynamic>>? rawRows,
    Completer<void>? onBarrierReached,
    Future<void>? releaseBarrier,
    bool simulateFirstCrash = false,
    bool simulateAlwaysCrash = false,
  }) async {
    if (_isDisposed) {
      throw const WorkerCancelledException();
    }

    var attempt = 0;
    while (true) {
      attempt++;
      final shouldCrash =
          simulateAlwaysCrash || (simulateFirstCrash && attempt == 1);
      try {
        return await _runSingleAttempt(
          accountId: accountId,
          sessionGeneration: sessionGeneration,
          isCurrentSession: isCurrentSession,
          maxReturnRows: maxReturnRows,
          rawRows: rawRows,
          onBarrierReached: onBarrierReached,
          releaseBarrier: releaseBarrier,
          simulateCrash: shouldCrash,
        );
      } on WorkerCancelledException {
        rethrow;
      } on WorkerFailedException {
        if (attempt >= 2) rethrow;
        if (!isCurrentSession(accountId, sessionGeneration)) {
          throw const WorkerCancelledException();
        }
      }
    }
  }

  Future<WorkerJobResult> _runSingleAttempt({
    required String accountId,
    required int sessionGeneration,
    required bool Function(String accountId, int generation) isCurrentSession,
    required int maxReturnRows,
    List<Map<String, dynamic>>? rawRows,
    Completer<void>? onBarrierReached,
    Future<void>? releaseBarrier,
    bool simulateCrash = false,
  }) async {
    // Bound simultaneous workers to 1: terminate/await previous before spawning replacement.
    await cancelActive();
    if (_isDisposed || !isCurrentSession(accountId, sessionGeneration)) {
      throw const WorkerCancelledException();
    }

    final jobId = ++_nextJobId;
    final resultPort = ReceivePort();
    final errorPort = ReceivePort();
    final exitPort = ReceivePort();
    _activeOpenPortSets++;

    final completer = Completer<WorkerJobResult>();
    final useBarrier = onBarrierReached != null || releaseBarrier != null;
    final rows = rawRows ?? generateDeterministic10kFixture(accountId);

    late final Isolate isolate;
    try {
      isolate = await Isolate.spawn<_IsolateRequest>(
        _isolateEntryPoint,
        _IsolateRequest(
          replyPort: resultPort.sendPort,
          accountId: accountId,
          sessionGeneration: sessionGeneration,
          jobId: jobId,
          maxReturnRows: maxReturnRows,
          rawRows: rows,
          useBarrier: useBarrier,
          simulateCrash: simulateCrash,
        ),
        onError: errorPort.sendPort,
        onExit: exitPort.sendPort,
        errorsAreFatal: true,
      );
      _totalSpawned++;
    } catch (e) {
      resultPort.close();
      errorPort.close();
      exitPort.close();
      _activeOpenPortSets--;
      throw WorkerFailedException('Failed to spawn isolate: $e');
    }

    final handle = _ActiveIsolateHandle(
      jobId: jobId,
      isolate: isolate,
      resultPort: resultPort,
      errorPort: errorPort,
      exitPort: exitPort,
      completer: completer,
      onDisposed: () => _activeOpenPortSets--,
      barrierReachedCompleter: onBarrierReached,
    );
    _active = handle;

    Future<void> finalizeAndDecrement() async {
      final wasActive = identical(_active, handle);
      if (wasActive) _active = null;
      if (!handle.disposed) {
        await handle.cleanup(killIsolate: false);
      }
    }

    handle.resultSub = resultPort.listen((message) async {
      // Discard late/stale messages if cancelled, superseded, or session changed.
      if (handle.disposed ||
          !identical(_active, handle) ||
          !isCurrentSession(accountId, sessionGeneration)) {
        return;
      }

      if (message is Map<String, dynamic>) {
        final type = message['type'] as String?;
        if (type == 'barrier') {
          handle.isolateControlPort = message['controlPort'] as SendPort?;
          if (onBarrierReached != null && !onBarrierReached.isCompleted) {
            onBarrierReached.complete();
          }
          if (releaseBarrier != null) {
            await releaseBarrier;
          }
          if (!handle.disposed && identical(_active, handle)) {
            handle.isolateControlPort?.send('proceed');
          }
          return;
        }

        if (type == 'result') {
          final msgAccount = message['accountId'] as String;
          final msgGen = message['sessionGeneration'] as int;
          final msgJobId = message['jobId'] as int;
          if (msgAccount != accountId ||
              msgGen != sessionGeneration ||
              msgJobId != jobId ||
              !isCurrentSession(msgAccount, msgGen)) {
            return;
          }

          final rawItems = message['items'] as List<dynamic>;
          final items = rawItems
              .map((e) => ActivityItem.fromJson(e as Map<String, dynamic>))
              .toList(growable: false);

          final result = WorkerJobResult(
            accountId: msgAccount,
            sessionGeneration: msgGen,
            jobId: msgJobId,
            items: items,
            rawCount: message['rawCount'] as int,
            dedupedCount: message['dedupedCount'] as int,
          );

          await finalizeAndDecrement();
          if (!completer.isCompleted) {
            completer.complete(result);
          }
        }
      }
    });

    handle.errorSub = errorPort.listen((errorData) async {
      await finalizeAndDecrement();
      if (!completer.isCompleted) {
        completer.completeError(
          WorkerFailedException('Isolate error: $errorData'),
        );
      }
    });

    handle.exitSub = exitPort.listen((_) async {
      await finalizeAndDecrement();
      if (!completer.isCompleted) {
        completer.completeError(const WorkerCancelledException());
      }
    });

    return completer.future;
  }

  Future<void> dispose() async {
    _isDisposed = true;
    await cancelActive();
  }
}

class _IsolateRequest {
  const _IsolateRequest({
    required this.replyPort,
    required this.accountId,
    required this.sessionGeneration,
    required this.jobId,
    required this.maxReturnRows,
    required this.rawRows,
    required this.useBarrier,
    required this.simulateCrash,
  });

  final SendPort replyPort;
  final String accountId;
  final int sessionGeneration;
  final int jobId;
  final int maxReturnRows;
  final List<Map<String, dynamic>> rawRows;
  final bool useBarrier;
  final bool simulateCrash;
}

/// Top-level isolate entrypoint: performs CPU-bound normalization and deduplication.
Future<void> _isolateEntryPoint(_IsolateRequest req) async {
  if (req.simulateCrash) {
    throw StateError('Simulated worker failure');
  }

  if (req.useBarrier) {
    final controlPort = ReceivePort();
    req.replyPort.send({
      'type': 'barrier',
      'controlPort': controlPort.sendPort,
    });
    await controlPort.first;
    controlPort.close();
  }

  final byId = <String, Map<String, dynamic>>{};
  for (final raw in req.rawRows) {
    final id = raw['id'] as String;
    final version = (raw['version'] as num).toInt();
    final existing = byId[id];
    if (existing == null || version > (existing['version'] as num).toInt()) {
      byId[id] = {
        'id': id,
        'sequence': (raw['sequence'] as num).toInt(),
        'version': version,
        'status': raw['status'] as String,
        'amountUnits': raw['amountUnits'] as String,
        'recipient': (raw['recipient'] as String).toLowerCase(),
        'chainId': (raw['chainId'] as num).toInt(),
        'asset': raw['asset'] as String,
        'idempotencyKey': raw['idempotencyKey'] as String?,
      };
    }
  }

  final sorted = byId.values.toList(growable: false)
    ..sort((a, b) {
      final seqCmp = (b['sequence'] as int).compareTo(a['sequence'] as int);
      if (seqCmp != 0) return seqCmp;
      return (a['id'] as String).compareTo(b['id'] as String);
    });

  final bounded = sorted.take(req.maxReturnRows).toList(growable: false);

  req.replyPort.send({
    'type': 'result',
    'accountId': req.accountId,
    'sessionGeneration': req.sessionGeneration,
    'jobId': req.jobId,
    'rawCount': req.rawRows.length,
    'dedupedCount': sorted.length,
    'items': bounded,
  });
}
