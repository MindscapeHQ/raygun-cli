import 'dart:io';

import 'package:args/args.dart';

/// Invalid command input or configuration that the caller can correct.
class UsageException implements Exception {
  const UsageException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Rejects extra arguments without echoing potentially sensitive values.
void rejectPositionalArguments(ArgResults command) {
  for (ArgResults? args = command; args != null; args = args.command) {
    if (args.rest.isNotEmpty) {
      throw const UsageException('Unexpected positional arguments');
    }
  }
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

/// Validates a hosted script URL or an absolute URI from an app runtime.
Uri requireSourcemapUri(String value) {
  const invalid = UsageException(
    'Provide a full HTTP(S) URL or absolute app URI',
  );
  final uri = Uri.tryParse(value);
  if (uri == null || !uri.hasScheme || value.contains(RegExp(r'\s'))) {
    throw invalid;
  }
  if (uri.isScheme('file')) {
    // Uri.parse normalizes even file:relative.js to an absolute path.
    if (!value.startsWith('/', 'file:'.length)) throw invalid;
  } else if (uri.host.isEmpty || uri.isScheme('ftp')) {
    throw invalid;
  }
  return uri;
}
