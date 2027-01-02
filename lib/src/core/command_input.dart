import 'dart:io';

import 'package:args/args.dart';

/// Invalid command input or configuration that the caller can correct.
class UsageException implements Exception {
  const UsageException(this.message);

  final String message;

  @override
  String toString() => message;
}

final _optionPrefix = RegExp(r'^-(?:-|[a-zA-Z])');

/// Includes earlier occurrences that ArgResults.option would discard.
Iterable<String> optionValues(ArgResults args, String name) sync* {
  final flag = '--$name';
  final argv = args.arguments;
  for (var i = 0; i < argv.length; i++) {
    final arg = argv[i];
    if (arg == flag && i + 1 < argv.length) {
      yield argv[i + 1];
    } else if (arg.startsWith('$flag=')) {
      yield arg.substring(flag.length + 1);
    }
  }
}

/// Reject conflicting selectors before a blank value can trigger a fallback.
void requireConsistentOption(ArgResults args, String name) {
  final selected = args.option(name);
  if (optionValues(args, name).any((value) => value != selected)) {
    throw UsageException('Conflicting values for --$name');
  }
}

/// Reject credentials before logging or sending user-supplied metadata.
void rejectCredentials(
  String label,
  Iterable<String?> fields,
  Iterable<String?> credentials,
) {
  for (final credential in credentials) {
    final secret = credential?.trim();
    if (secret == null || secret.isEmpty) continue;
    if (fields.any((field) => field?.contains(secret) ?? false)) {
      throw UsageException('$label contains a Raygun token or API key');
    }
  }
}

/// Identifiers become part of the URL and can appear in proxy logs.
void rejectTokenInIdentifier(String value, String? token) {
  final candidate = token?.trim();
  if (candidate != null && candidate.isNotEmpty && value.contains(candidate)) {
    throw const UsageException('A URL identifier contains a Raygun token');
  }
}

/// Rejects values consumed from the next option, before using or logging them.
/// Use `--name=value` for literal values that look like options.
void validateOptionValues(ArgResults args) {
  final options = {
    for (final name in args.options)
      if (args[name] is String) '--$name',
  };
  final argv = args.arguments;
  // A bare `--` can itself be a consumed value. Only args.rest reliably
  // identifies positional arguments in a nested command.
  for (var i = 0; i + 1 < argv.length; i++) {
    final option = argv[i];
    if ((options.contains(option) ||
            const {'-p', '-i', '-s'}.contains(option)) &&
        _optionPrefix.hasMatch(argv[i + 1])) {
      throw UsageException('Missing value for "$option"');
    }
  }
}

/// Checks options and positional arguments for the command and subcommand.
void validateArguments(ArgResults command) {
  for (ArgResults? args = command; args != null; args = args.command) {
    if (args.rest.isNotEmpty) {
      throw const UsageException('Unexpected positional arguments');
    }
    validateOptionValues(args);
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
  final type = FileSystemEntity.typeSync(path);
  if (type == FileSystemEntityType.notFound) {
    throw UsageException('File not found: $path');
  }
  if (type != FileSystemEntityType.file) {
    throw UsageException('Expected a regular file: $path');
  }
  try {
    file.openSync().closeSync();
  } on FileSystemException catch (e) {
    throw UsageException('Cannot read input file "$path": ${e.message}');
  }
  return file;
}

final _invalidUriText = RegExp(r'[\s\x00-\x1f\x7f\\]|%(?![0-9a-fA-F]{2})');
// Uri.parse normalizes empty, signed and hexadecimal ports. Require decimal
// digits after a port separator, ignoring colons in user info and IPv6.
final _httpAuthority = RegExp(
  r'^https?://(?:[^@/?#]*@)?(?:\[[^\]]+\]|[^:@/?#]+)(?::[0-9]+)?(?:[/?#]|$)',
  caseSensitive: false,
);
final _invalidHostCharacter = RegExp(r'[^\p{L}\p{M}\p{N}._-]', unicode: true);
final _dottedQuad = RegExp(r'^[0-9]+(?:\.[0-9]+){3}$');

/// Checks the original text before Dart can normalize a malformed URL.
Uri? parseSourcemapUri(String value) {
  if (_invalidUriText.hasMatch(value)) return null;
  try {
    final uri = Uri.parse(value);
    if (!uri.hasScheme || uri.isScheme('ftp')) return null;
    // Some Dart URIs parse the port lazily, including overflowing integers.
    if (uri.hasPort && (uri.port < 1 || uri.port > 65535)) return null;
    if (uri.isScheme('http') || uri.isScheme('https')) {
      if (!_httpAuthority.hasMatch(value)) return null;
      // Dart validates bracketed IPv6 literals, but escapes invalid characters
      // in ordinary hosts. Check the decoded host, not the path or query.
      if (uri.host.contains(':')) return uri;
      var host = Uri.decodeComponent(uri.host);
      if (host.endsWith('.')) host = host.substring(0, host.length - 1);
      if (_invalidHostCharacter.hasMatch(host)) return null;
      for (final label in host.split('.')) {
        if (label.isEmpty || label.startsWith('-') || label.endsWith('-')) {
          return null;
        }
      }
      if (_dottedQuad.hasMatch(host)) Uri.parseIPv4Address(host);
      return uri;
    }
    // App runtimes can use hostless paths. Check the raw slash because Dart
    // normalizes file:relative.js to an absolute path.
    if (!value.startsWith('/', uri.scheme.length + 1)) return null;
    return uri.host.isNotEmpty || uri.hasAbsolutePath ? uri : null;
  } on FormatException {
    return null;
  }
}

/// Validates a hosted script URL or an absolute URI from an app runtime.
Uri requireSourcemapUri(String value) =>
    parseSourcemapUri(value) ??
    (throw const UsageException(
      'Provide a full HTTP(S) URL or absolute app URI',
    ));
