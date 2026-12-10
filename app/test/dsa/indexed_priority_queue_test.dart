import 'dart:math';

import 'package:andx_transfer/core/dsa/indexed_priority_queue.dart';
import 'package:flutter_test/flutter_test.dart';

/// Simple independent reference model backed by a Map and on-demand sorting.
class _ReferenceModel {
  final Map<String, ScheduleEntry> _entries = <String, ScheduleEntry>{};

  int get size => _entries.length;

  void upsert(ScheduleEntry entry) {
    _entries[entry.id] = entry;
  }

  bool cancel(String id) => _entries.remove(id) != null;

  List<ScheduleEntry> _sorted() {
    final list = _entries.values.toList()
      ..sort((a, b) {
        final due = a.dueMs.compareTo(b.dueMs);
        if (due != 0) return due;
        final prio = a.priority.compareTo(b.priority);
        if (prio != 0) return prio;
        return a.id.compareTo(b.id);
      });
    return list;
  }

  ScheduleEntry? peek() {
    if (_entries.isEmpty) return null;
    return _sorted().first;
  }

  List<ScheduleEntry> popDue(int nowMs, int limit) {
    if (limit == 0 || _entries.isEmpty) return const <ScheduleEntry>[];
    final sorted = _sorted();
    final out = <ScheduleEntry>[];
    for (final entry in sorted) {
      if (entry.dueMs > nowMs || out.length >= limit) break;
      out.add(entry);
      _entries.remove(entry.id);
    }
    return out;
  }
}

void main() {
  group('IndexedPriorityQueue edge cases & invariants', () {
    test('empty queue operations', () {
      final q = IndexedPriorityQueue();
      expect(q.size, 0);
      expect(q.isEmpty, isTrue);
      expect(q.isNotEmpty, isFalse);
      expect(q.peek(), isNull);
      expect(q.cancel('missing'), isFalse);
      expect(q.popDue(1000, 10), isEmpty);
      expect(q.popDue(0, 0), isEmpty);
      q.debugAssertInvariants();
    });

    test('ordering by dueMs, then priority, then ASCII lexical id', () {
      final q = IndexedPriorityQueue();
      final entries = <ScheduleEntry>[
        ScheduleEntry(id: 'b', dueMs: 100, priority: 1),
        ScheduleEntry(id: 'A', dueMs: 100, priority: 1),
        ScheduleEntry(id: 'a', dueMs: 100, priority: 1),
        ScheduleEntry(id: 'z', dueMs: 100, priority: 0),
        ScheduleEntry(id: 'early', dueMs: 50, priority: 9),
      ];
      for (final e in entries) {
        q.upsert(e);
        q.debugAssertInvariants();
      }

      expect(q.size, 5);
      // ASCII order: 'A' (65) < 'a' (97) < 'b' (98)
      final popped = q.popDue(100, 10);
      expect(popped.map((e) => e.id).toList(), <String>[
        'early',
        'z',
        'A',
        'a',
        'b',
      ]);
      expect(q.size, 0);
      q.debugAssertInvariants();
    });

    test('upsert moves entry both earlier (siftUp) and later (siftDown)', () {
      final q = IndexedPriorityQueue();
      q.upsert(ScheduleEntry(id: 'root', dueMs: 10, priority: 0));
      q.upsert(ScheduleEntry(id: 'mid', dueMs: 50, priority: 5));
      q.upsert(ScheduleEntry(id: 'late', dueMs: 100, priority: 5));
      q.debugAssertInvariants();

      // Move 'late' earlier than 'root' (siftUp)
      q.upsert(ScheduleEntry(id: 'late', dueMs: 5, priority: 0));
      q.debugAssertInvariants();
      expect(q.peek()?.id, 'late');
      expect(q.size, 3);

      // Move 'late' later than 'mid' (siftDown)
      q.upsert(ScheduleEntry(id: 'late', dueMs: 200, priority: 9));
      q.debugAssertInvariants();
      expect(q.peek()?.id, 'root');
      expect(q.size, 3);

      // Priority-only change on same dueMs
      q.upsert(ScheduleEntry(id: 'mid', dueMs: 10, priority: 0));
      q.debugAssertInvariants();
      // 'mid' < 'root' lexically at same (10, 0)
      expect(q.peek()?.id, 'mid');

      q.upsert(ScheduleEntry(id: 'mid', dueMs: 10, priority: 2));
      q.debugAssertInvariants();
      expect(q.peek()?.id, 'root');
    });

    test('repeated upsert of one id keeps size 1 and updates value', () {
      final q = IndexedPriorityQueue();
      for (var i = 0; i < 50; i++) {
        q.upsert(ScheduleEntry(id: 'solo', dueMs: 1000 - i, priority: i % 10));
        q.debugAssertInvariants();
        expect(q.size, 1);
      }
      expect(q.peek(), ScheduleEntry(id: 'solo', dueMs: 951, priority: 9));
    });

    test('cancel root, middle, last, and reinsertion', () {
      final q = IndexedPriorityQueue();
      for (var i = 0; i < 7; i++) {
        q.upsert(ScheduleEntry(id: 'n$i', dueMs: (i + 1) * 10, priority: 0));
      }
      q.debugAssertInvariants();

      // Cancel root
      expect(q.cancel('n0'), isTrue);
      q.debugAssertInvariants();
      expect(q.peek()?.id, 'n1');
      expect(q.cancel('n0'), isFalse);

      // Cancel middle
      expect(q.cancel('n3'), isTrue);
      q.debugAssertInvariants();

      // Cancel last
      expect(q.cancel('n6'), isTrue);
      q.debugAssertInvariants();

      expect(q.size, 4);

      // Reinsert previously cancelled id
      q.upsert(ScheduleEntry(id: 'n0', dueMs: 1, priority: 9));
      q.debugAssertInvariants();
      expect(q.peek()?.id, 'n0');
      expect(q.size, 5);
    });

    test('inclusive dueMs boundary and limit=0 behavior', () {
      final q = IndexedPriorityQueue();
      q.upsert(ScheduleEntry(id: 'a', dueMs: 100, priority: 0));
      q.upsert(ScheduleEntry(id: 'b', dueMs: 101, priority: 0));
      q.debugAssertInvariants();

      expect(q.popDue(100, 0), isEmpty);
      expect(q.size, 2);

      final due = q.popDue(100, 10);
      expect(due.map((e) => e.id).toList(), <String>['a']);
      expect(q.size, 1);
      expect(q.peek()?.id, 'b');

      // Reinsert after popDue
      q.upsert(ScheduleEntry(id: 'a', dueMs: 50, priority: 1));
      expect(q.peek()?.id, 'a');
      q.debugAssertInvariants();
    });

    test('input validation rejects invalid inputs without mutating state', () {
      final q = IndexedPriorityQueue();
      q.upsert(ScheduleEntry(id: 'valid', dueMs: 50, priority: 3));

      expect(
        () => ScheduleEntry(id: '', dueMs: 10, priority: 0),
        throwsA(isA<InvalidDsaInputException>()),
      );
      expect(
        () => ScheduleEntry(id: 'a' * 81, dueMs: 10, priority: 0),
        throwsA(isA<InvalidDsaInputException>()),
      );
      expect(
        () => ScheduleEntry(id: 'bad id', dueMs: 10, priority: 0),
        throwsA(isA<InvalidDsaInputException>()),
      );
      expect(
        () => ScheduleEntry(id: 'ok', dueMs: -1, priority: 0),
        throwsA(isA<InvalidDsaInputException>()),
      );
      expect(
        () => ScheduleEntry(
          id: 'ok',
          dueMs: ScheduleEntry.maxDueMs + 1,
          priority: 0,
        ),
        throwsA(isA<InvalidDsaInputException>()),
      );
      expect(
        () => ScheduleEntry(id: 'ok', dueMs: 10, priority: -1),
        throwsA(isA<InvalidDsaInputException>()),
      );
      expect(
        () => ScheduleEntry(id: 'ok', dueMs: 10, priority: 10),
        throwsA(isA<InvalidDsaInputException>()),
      );
      expect(
        () => q.cancel('bad/id'),
        throwsA(isA<InvalidDsaInputException>()),
      );
      expect(
        () => q.popDue(-1, 1),
        throwsA(isA<InvalidDsaInputException>()),
      );
      expect(
        () => q.popDue(ScheduleEntry.maxDueMs + 1, 1),
        throwsA(isA<InvalidDsaInputException>()),
      );
      expect(
        () => q.popDue(100, -1),
        throwsA(isA<InvalidDsaInputException>()),
      );
      expect(
        () => q.popDue(100, 1001),
        throwsA(isA<InvalidDsaInputException>()),
      );

      // State remains completely intact
      expect(q.size, 1);
      expect(q.peek(), ScheduleEntry(id: 'valid', dueMs: 50, priority: 3));
      q.debugAssertInvariants();
    });

    test('15,000 seeded random operations match independent reference model', () {
      const seed = 20261210;
      const opCount = 15000;
      final rng = Random(seed);
      final q = IndexedPriorityQueue();
      final ref = _ReferenceModel();
      final idPool = List<String>.generate(250, (i) => 'job_${i}_x');

      for (var step = 0; step < opCount; step++) {
        final roll = rng.nextInt(100);
        if (roll < 45) {
          // upsert (new or existing)
          final id = idPool[rng.nextInt(idPool.length)];
          final dueMs = rng.nextInt(500);
          final priority = rng.nextInt(10);
          final entry = ScheduleEntry(id: id, dueMs: dueMs, priority: priority);
          q.upsert(entry);
          ref.upsert(entry);
        } else if (roll < 65) {
          // cancel
          final id = idPool[rng.nextInt(idPool.length)];
          expect(q.cancel(id), ref.cancel(id), reason: 'cancel($id) at $step');
        } else if (roll < 80) {
          // peek
          expect(q.peek(), ref.peek(), reason: 'peek() at $step');
        } else {
          // popDue
          final nowMs = rng.nextInt(520);
          final limit = rng.nextInt(15);
          expect(
            q.popDue(nowMs, limit),
            ref.popDue(nowMs, limit),
            reason: 'popDue($nowMs, $limit) at $step',
          );
        }

        expect(q.size, ref.size, reason: 'size at $step');
        q.debugAssertInvariants();
      }
    });
  });
}
