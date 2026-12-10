import 'dart:convert';
import 'dart:io';

import 'package:andx_transfer/core/dsa/dsa_command_processor.dart';

Future<void> main() async {
  final processor = DsaCommandProcessor();

  try {
    await for (final line
        in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
      if (line.trim().isEmpty) {
        continue;
      }
      stdout.writeln(processor.processLine(line));
    }
  } catch (err, stackTrace) {
    stderr.writeln('dsa_adapter fatal error: $err');
    stderr.writeln(stackTrace);
    exitCode = 1;
  }
}
