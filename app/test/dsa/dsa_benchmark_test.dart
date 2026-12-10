import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:andx_transfer/core/dsa/indexed_priority_queue.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object> _runLiveEntriesBenchmark({
  required int count,
  required int seed,
}) {
  final rng = Random(seed);
  final q = IndexedPriorityQueue();
  final entries = List<ScheduleEntry>.generate(
    count,
    (i) => ScheduleEntry(
      id: 'item_$i',
      dueMs: rng.nextInt(1000000),
      priority: rng.nextInt(10),
    ),
    growable: false,
  );

  final insertSw = Stopwatch()..start();
  for (final entry in entries) {
    q.upsert(entry);
  }
  insertSw.stop();
  expect(q.size, count);

  final peekSw = Stopwatch()..start();
  final minEntry = q.peek();
  peekSw.stop();
  expect(minEntry, isNotNull);

  final popSw = Stopwatch()..start();
  var poppedTotal = 0;
  while (q.isNotEmpty) {
    final batch = q.popDue(ScheduleEntry.maxDueMs, 1000);
    poppedTotal += batch.length;
  }
  popSw.stop();
  expect(poppedTotal, count);
  expect(q.size, 0);

  return <String, Object>{
    'liveEntries': count,
    'seed': seed,
    'insertOps': count,
    'insertMs': insertSw.elapsedMicroseconds / 1000.0,
    'peekUs': peekSw.elapsedMicroseconds,
    'popDueAllOps': count,
    'popDueAllMs': popSw.elapsedMicroseconds / 1000.0,
    'currentRssBytes': ProcessInfo.currentRss,
    'maxRssBytes': ProcessInfo.maxRss,
  };
}

void main() {
  test('DSA benchmarks (10k, 100k, 100k reschedules/cancels, 10-id churn)', () {
    const seed = 20261210;
    final bench10k = _runLiveEntriesBenchmark(count: 10000, seed: seed);
    final bench100k = _runLiveEntriesBenchmark(count: 100000, seed: seed + 1);

    // 100,000 reschedules + 100,000 cancels on 100,000 live entries
    final rng = Random(seed + 2);
    final q = IndexedPriorityQueue();
    const baseCount = 100000;
    for (var i = 0; i < baseCount; i++) {
      q.upsert(
        ScheduleEntry(
          id: 'job_$i',
          dueMs: rng.nextInt(1000000),
          priority: rng.nextInt(10),
        ),
      );
    }

    const rescheduleCount = 100000;
    final rescheduleSw = Stopwatch()..start();
    for (var i = 0; i < rescheduleCount; i++) {
      final idx = rng.nextInt(baseCount);
      q.upsert(
        ScheduleEntry(
          id: 'job_$idx',
          dueMs: rng.nextInt(1000000),
          priority: rng.nextInt(10),
        ),
      );
    }
    rescheduleSw.stop();
    expect(q.size, baseCount);

    const cancelCount = 100000;
    final cancelSw = Stopwatch()..start();
    var cancelled = 0;
    for (var i = 0; i < cancelCount; i++) {
      if (q.cancel('job_$i')) {
        cancelled++;
      }
    }
    cancelSw.stop();
    expect(cancelled, baseCount);
    expect(q.size, 0);

    // 10-id churn test: 100,000 upserts across only 10 IDs
    const churnOps = 100000;
    final churnQueue = IndexedPriorityQueue();
    final churnRng = Random(seed + 3);
    for (var i = 0; i < 10; i++) {
      churnQueue.upsert(
        ScheduleEntry(id: 'churn_$i', dueMs: 1000 + i, priority: i % 10),
      );
    }
    final rssBeforeChurn = ProcessInfo.currentRss;
    final churnSw = Stopwatch()..start();
    for (var i = 0; i < churnOps; i++) {
      final idNum = i % 10;
      churnQueue.upsert(
        ScheduleEntry(
          id: 'churn_$idNum',
          dueMs: churnRng.nextInt(100000),
          priority: churnRng.nextInt(10),
        ),
      );
    }
    churnSw.stop();
    final rssAfterChurn = ProcessInfo.currentRss;

    expect(churnQueue.size, 10);
    churnQueue.debugAssertInvariants();
    // RSS growth over 100k updates on 10 IDs must stay bounded (O(n) in live entries).
    expect(rssAfterChurn - rssBeforeChurn, lessThan(16 * 1024 * 1024));

    final unameResult = Process.runSync('uname', <String>['-m']);
    final arch = unameResult.exitCode == 0
        ? (unameResult.stdout as String).trim()
        : 'unknown';

    final report = <String, Object>{
      'timestamp': DateTime.now().toUtc().toIso8601String(),
      'hardware': <String, Object>{
        'os': Platform.operatingSystem,
        'osVersion': Platform.operatingSystemVersion,
        'arch': arch,
        'processors': Platform.numberOfProcessors,
        'dartVersion': Platform.version,
      },
      'seed': seed,
      'benchmarks': <String, Object>{
        'live_10k': bench10k,
        'live_100k': bench100k,
        'reschedules_and_cancels_100k': <String, Object>{
          'initialLiveEntries': baseCount,
          'rescheduleOps': rescheduleCount,
          'rescheduleMs': rescheduleSw.elapsedMicroseconds / 1000.0,
          'cancelOps': cancelCount,
          'cancelledCount': cancelled,
          'cancelMs': cancelSw.elapsedMicroseconds / 1000.0,
          'maxRssBytes': ProcessInfo.maxRss,
        },
        'churn_10_ids': <String, Object>{
          'distinctIds': 10,
          'upsertOps': churnOps,
          'elapsedMs': churnSw.elapsedMicroseconds / 1000.0,
          'finalQueueSize': churnQueue.size,
          'rssBeforeBytes': rssBeforeChurn,
          'rssAfterBytes': rssAfterChurn,
          'rssDeltaBytes': rssAfterChurn - rssBeforeChurn,
          'maxRssBytes': ProcessInfo.maxRss,
        },
      },
      'peakMemoryBytes': ProcessInfo.maxRss,
    };

    final evidenceFile = File(
      '${Directory.current.path}/../evidence/dsa_benchmark.json',
    );
    evidenceFile.parent.createSync(recursive: true);
    evidenceFile.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(report),
    );
  });
}
