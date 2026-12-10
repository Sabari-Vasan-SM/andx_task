/// Custom exception thrown when an operation receives invalid input.
class InvalidDsaInputException implements Exception {
  InvalidDsaInputException(this.message);

  static const String errorCode = 'INVALID_INPUT';

  final String message;

  @override
  String toString() => 'InvalidDsaInputException($errorCode): $message';
}

/// Immutable scheduling metadata entry stored in [IndexedPriorityQueue].
class ScheduleEntry {
  ScheduleEntry({
    required this.id,
    required this.dueMs,
    required this.priority,
  }) {
    validateId(id);
    validateDueMs(dueMs);
    validatePriority(priority);
  }

  /// Maximum allowed timestamp in milliseconds (`2^53 - 1`).
  static const int maxDueMs = 9007199254740991;

  /// Minimum and maximum allowed priority values.
  static const int minPriority = 0;
  static const int maxPriority = 9;

  /// Allowed ASCII ID pattern: 1 to 80 chars of `[A-Za-z0-9:_-]`.
  static final RegExp validIdPattern = RegExp(r'^[A-Za-z0-9:_-]{1,80}$');

  final String id;
  final int dueMs;
  final int priority;

  static void validateId(String id) {
    if (!validIdPattern.hasMatch(id)) {
      throw InvalidDsaInputException(
        'Invalid id "$id": must match [A-Za-z0-9:_-]{1,80}.',
      );
    }
  }

  static void validateDueMs(int dueMs) {
    if (dueMs < 0 || dueMs > maxDueMs) {
      throw InvalidDsaInputException(
        'Invalid dueMs $dueMs: must be in 0..$maxDueMs.',
      );
    }
  }

  static void validatePriority(int priority) {
    if (priority < minPriority || priority > maxPriority) {
      throw InvalidDsaInputException(
        'Invalid priority $priority: must be in $minPriority..$maxPriority.',
      );
    }
  }

  factory ScheduleEntry.fromJson(Object? raw) {
    if (raw is! Map) {
      throw InvalidDsaInputException('Entry must be a JSON object.');
    }
    final id = raw['id'];
    final dueMs = raw['dueMs'];
    final priority = raw['priority'];
    if (id is! String || dueMs is! int || priority is! int) {
      throw InvalidDsaInputException(
        'Entry requires String id, int dueMs, and int priority.',
      );
    }
    return ScheduleEntry(id: id, dueMs: dueMs, priority: priority);
  }

  Map<String, Object> toJson() => <String, Object>{
    'id': id,
    'dueMs': dueMs,
    'priority': priority,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScheduleEntry &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          dueMs == other.dueMs &&
          priority == other.priority;

  @override
  int get hashCode => Object.hash(id, dueMs, priority);

  @override
  String toString() =>
      'ScheduleEntry(id: $id, dueMs: $dueMs, priority: $priority)';
}

/// Array-backed binary min-heap with an ID-to-position hash map.
///
/// Orders entries ascending by `(dueMs, priority, id)` using ASCII lexical
/// comparison for `id`. Maintains `O(n)` memory in live entries.
class IndexedPriorityQueue {
  static const int maxPopLimit = 1000;

  final List<ScheduleEntry> _heap = <ScheduleEntry>[];
  final Map<String, int> _indexById = <String, int>{};

  /// Number of live entries in the queue. O(1).
  int get size => _heap.length;

  /// Whether the queue is empty. O(1).
  bool get isEmpty => _heap.isEmpty;

  /// Whether the queue has at least one entry. O(1).
  bool get isNotEmpty => _heap.isNotEmpty;

  /// Whether [id] is currently present in the queue. O(1).
  bool containsId(String id) => _indexById.containsKey(id);

  /// Returns the live entry for [id], or `null` if absent. O(1).
  ScheduleEntry? getById(String id) {
    final idx = _indexById[id];
    return idx == null ? null : _heap[idx];
  }

  /// Inserts or replaces [entry], adjusting heap position in O(log n).
  void upsert(ScheduleEntry entry) {
    // Re-validate in case a subclass or external instance is passed.
    ScheduleEntry.validateId(entry.id);
    ScheduleEntry.validateDueMs(entry.dueMs);
    ScheduleEntry.validatePriority(entry.priority);

    final existingIdx = _indexById[entry.id];
    if (existingIdx != null) {
      final previous = _heap[existingIdx];
      _heap[existingIdx] = entry;
      final cmp = _compare(entry, previous);
      if (cmp < 0) {
        _siftUp(existingIdx);
      } else if (cmp > 0) {
        _siftDown(existingIdx);
      }
      return;
    }

    final insertIdx = _heap.length;
    _heap.add(entry);
    _indexById[entry.id] = insertIdx;
    _siftUp(insertIdx);
  }

  /// Removes [id] if present. Returns `true` if removed, `false` otherwise. O(log n).
  bool cancel(String id) {
    ScheduleEntry.validateId(id);

    final idx = _indexById.remove(id);
    if (idx == null) {
      return false;
    }

    final lastIdx = _heap.length - 1;
    if (idx == lastIdx) {
      _heap.removeLast();
      return true;
    }

    final moved = _heap.removeLast();
    _heap[idx] = moved;
    _indexById[moved.id] = idx;

    if (idx > 0 && _compare(_heap[idx], _heap[(idx - 1) >> 1]) < 0) {
      _siftUp(idx);
    } else {
      _siftDown(idx);
    }
    return true;
  }

  /// Returns the minimum entry without removing it, or `null` if empty. O(1).
  ScheduleEntry? peek() => _heap.isEmpty ? null : _heap[0];

  /// Removes and returns up to [limit] entries with `dueMs <= nowMs`, in order.
  ///
  /// O(k log n) for `k` returned entries, and O(1) when none are returned.
  List<ScheduleEntry> popDue(int nowMs, int limit) {
    ScheduleEntry.validateDueMs(nowMs);
    if (limit < 0 || limit > maxPopLimit) {
      throw InvalidDsaInputException(
        'Invalid limit $limit: must be in 0..$maxPopLimit.',
      );
    }

    if (limit == 0 || _heap.isEmpty || _heap[0].dueMs > nowMs) {
      return const <ScheduleEntry>[];
    }

    final result = <ScheduleEntry>[];
    while (_heap.isNotEmpty &&
        result.length < limit &&
        _heap[0].dueMs <= nowMs) {
      result.add(_popRoot());
    }
    return result;
  }

  /// Removes all entries from the queue.
  void clear() {
    _heap.clear();
    _indexById.clear();
  }

  /// Verifies both heap-order and index-map invariants. Throws [StateError] on violation.
  void debugAssertInvariants() {
    if (_heap.length != _indexById.length) {
      throw StateError(
        'Size mismatch: heap=${_heap.length}, indexMap=${_indexById.length}',
      );
    }

    for (var i = 0; i < _heap.length; i++) {
      final entry = _heap[i];
      final mappedIdx = _indexById[entry.id];
      if (mappedIdx != i) {
        throw StateError(
          'Index invariant broken for ${entry.id}: expected $i, got $mappedIdx',
        );
      }

      final left = (i << 1) + 1;
      if (left < _heap.length && _compare(_heap[i], _heap[left]) > 0) {
        throw StateError(
          'Heap invariant broken: parent ${_heap[i]} > left ${_heap[left]}',
        );
      }

      final right = left + 1;
      if (right < _heap.length && _compare(_heap[i], _heap[right]) > 0) {
        throw StateError(
          'Heap invariant broken: parent ${_heap[i]} > right ${_heap[right]}',
        );
      }
    }
  }

  ScheduleEntry _popRoot() {
    final root = _heap[0];
    _indexById.remove(root.id);

    final lastIdx = _heap.length - 1;
    if (lastIdx == 0) {
      _heap.removeLast();
      return root;
    }

    final moved = _heap.removeLast();
    _heap[0] = moved;
    _indexById[moved.id] = 0;
    _siftDown(0);
    return root;
  }

  void _siftUp(int index) {
    var i = index;
    while (i > 0) {
      final parent = (i - 1) >> 1;
      if (_compare(_heap[i], _heap[parent]) >= 0) {
        break;
      }
      _swap(i, parent);
      i = parent;
    }
  }

  void _siftDown(int index) {
    var i = index;
    final n = _heap.length;
    while (true) {
      final left = (i << 1) + 1;
      if (left >= n) {
        break;
      }
      var smallest = left;
      final right = left + 1;
      if (right < n && _compare(_heap[right], _heap[left]) < 0) {
        smallest = right;
      }
      if (_compare(_heap[i], _heap[smallest]) <= 0) {
        break;
      }
      _swap(i, smallest);
      i = smallest;
    }
  }

  void _swap(int i, int j) {
    final temp = _heap[i];
    _heap[i] = _heap[j];
    _heap[j] = temp;
    _indexById[_heap[i].id] = i;
    _indexById[_heap[j].id] = j;
  }

  static int _compare(ScheduleEntry a, ScheduleEntry b) {
    final dueCmp = a.dueMs.compareTo(b.dueMs);
    if (dueCmp != 0) return dueCmp;

    final prioCmp = a.priority.compareTo(b.priority);
    if (prioCmp != 0) return prioCmp;

    // ScheduleEntry IDs are validated ASCII, so UTF-16 code unit comparison
    // matches ASCII lexical order.
    return a.id.compareTo(b.id);
  }
}
