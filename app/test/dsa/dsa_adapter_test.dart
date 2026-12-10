import 'dart:convert';
import 'dart:io';

import 'package:andx_transfer/core/dsa/dsa_command_processor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DsaCommandProcessor & bin/dsa_adapter.dart', () {
    test('replays fixtures/scheduler.json via DsaCommandProcessor', () {
      final fixtureFile = File(
        '${Directory.current.path}/../../candidate-mobile/fixtures/scheduler.json',
      );
      expect(
        fixtureFile.existsSync(),
        isTrue,
        reason: 'Expected fixture at ${fixtureFile.path}',
      );

      final steps = jsonDecode(fixtureFile.readAsStringSync()) as List<dynamic>;
      final processor = DsaCommandProcessor();

      for (var i = 0; i < steps.length; i++) {
        final step = steps[i] as Map<String, dynamic>;
        final inputLine = jsonEncode(step['input']);
        final expected = step['expected'];
        final actual = jsonDecode(processor.processLine(inputLine));
        expect(actual, expected, reason: 'Mismatch at fixture step $i');
      }
    });

    test('rejects malformed JSON and invalid field types cleanly', () {
      final processor = DsaCommandProcessor();
      const err = <String, Object>{'error': 'INVALID_INPUT'};

      expect(processor.processLineToValue('not json'), err);
      expect(processor.processLineToValue('[]'), err);
      expect(processor.processLineToValue('null'), err);
      expect(processor.processLineToValue('{}'), err);
      expect(processor.processLineToValue('{"op":"unknown"}'), err);
      expect(
        processor.processLineToValue(
          '{"op":"upsert","entry":{"id":"a","dueMs":10.5,"priority":0}}',
        ),
        err,
      );
      expect(
        processor.processLineToValue(
          '{"op":"upsert","entry":{"id":"a","dueMs":10,"priority":"0"}}',
        ),
        err,
      );
      expect(
        processor.processLineToValue('{"op":"cancel","id":123}'),
        err,
      );
      expect(
        processor.processLineToValue(
          '{"op":"popDue","nowMs":"10","limit":1}',
        ),
        err,
      );
      expect(
        processor.processLineToValue(
          '{"op":"popDue","nowMs":10,"limit":1001}',
        ),
        err,
      );
      expect(processor.queue.size, 0);
    });

    test('bin/dsa_adapter.dart subprocess handles JSON-lines stdin/stdout', () async {
      final fixtureFile = File(
        '${Directory.current.path}/../../candidate-mobile/fixtures/scheduler.json',
      );
      final steps = jsonDecode(fixtureFile.readAsStringSync()) as List<dynamic>;
      final inputLines = steps
          .map((s) => jsonEncode((s as Map<String, dynamic>)['input']))
          .join('\n');

      final result = await Process.start('dart', <String>[
        'bin/dsa_adapter.dart',
      ]);
      result.stdin.writeln(inputLines);
      await result.stdin.close();

      final stdoutText = await utf8.decodeStream(result.stdout);
      final stderrText = await utf8.decodeStream(result.stderr);
      final exitCode = await result.exitCode;

      expect(exitCode, 0);
      expect(stderrText, isEmpty);

      final outputLines = const LineSplitter().convert(stdoutText);
      expect(outputLines.length, steps.length);
      for (var i = 0; i < steps.length; i++) {
        final expected = (steps[i] as Map<String, dynamic>)['expected'];
        expect(jsonDecode(outputLines[i]), expected, reason: 'Line $i');
      }
    });
  });
}
