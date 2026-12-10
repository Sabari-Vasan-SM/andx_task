import 'dart:convert';

import 'indexed_priority_queue.dart';

/// Processes JSON-lines commands against an [IndexedPriorityQueue].
class DsaCommandProcessor {
  DsaCommandProcessor([IndexedPriorityQueue? queue])
    : queue = queue ?? IndexedPriorityQueue();

  final IndexedPriorityQueue queue;

  static const Map<String, Object> invalidInputResponse = <String, Object>{
    'error': InvalidDsaInputException.errorCode,
  };

  /// Executes a single JSON-encoded command line and returns the JSON-encoded response.
  String processLine(String line) {
    final Object? result = processLineToValue(line);
    return jsonEncode(result);
  }

  /// Executes a single JSON-encoded command line and returns the decoded result value.
  Object? processLineToValue(String line) {
    final Object? decoded;
    try {
      decoded = jsonDecode(line);
    } on FormatException {
      return invalidInputResponse;
    }

    if (decoded is! Map) {
      return invalidInputResponse;
    }

    return execute(decoded);
  }

  /// Executes a single decoded command map and returns the JSON-serializable result.
  Object? execute(Map<dynamic, dynamic> command) {
    final op = command['op'];
    if (op is! String) {
      return invalidInputResponse;
    }

    try {
      switch (op) {
        case 'upsert':
          final entry = ScheduleEntry.fromJson(command['entry']);
          queue.upsert(entry);
          return null;

        case 'cancel':
          final id = command['id'];
          if (id is! String) {
            return invalidInputResponse;
          }
          return queue.cancel(id);

        case 'peek':
          return queue.peek()?.toJson();

        case 'popDue':
          final nowMs = command['nowMs'];
          final limit = command['limit'];
          if (nowMs is! int || limit is! int) {
            return invalidInputResponse;
          }
          return queue
              .popDue(nowMs, limit)
              .map((entry) => entry.toJson())
              .toList(growable: false);

        case 'size':
          return queue.size;

        default:
          return invalidInputResponse;
      }
    } on InvalidDsaInputException {
      return invalidInputResponse;
    }
  }
}
