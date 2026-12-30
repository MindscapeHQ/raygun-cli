import 'dart:io';

import 'package:args/args.dart';

/// Invalid command input or configuration that the caller can correct.
class UsageException implements Exception {
  const UsageException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Reads a required option, rejecting missing and whitespace-only values.
String requireOption(ArgResults command, String name) {
  final value = command.wasParsed(name) ? command.option(name) : null;
  if (value == null || value.trim().isEmpty) {
    throw UsageException('Missing "--$name"');
  }
  return value;
}

/// Checks that a local input file exists and can be read before sending it.
File requireInputFile(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    throw UsageException('File not found: $path');
  }
  try {
    file.openSync().closeSync();
  } on FileSystemException catch (e) {
    throw UsageException('Cannot read input file "$path": ${e.message}');
  }
  return file;
}

/// Checks a sourcemap's public URL before attempting an upload.
void requireHttpUrl(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !['http', 'https'].contains(uri.scheme) ||
      uri.host.isEmpty) {
    throw const UsageException('Provide a full HTTP(S) URL for "--uri"');
  }
}
