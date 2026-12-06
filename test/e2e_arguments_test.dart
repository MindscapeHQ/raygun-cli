import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  final cliEntry = p.absolute('bin/raygun_cli.dart');

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('raygun_cli_arguments_');
  });

  tearDown(() {
    tempDir.deleteSync(recursive: true);
  });

  Future<ProcessResult> runCli(List<String> args) => Process.run(
    Platform.resolvedExecutable,
    ['run', cliEntry, ...args],
    workingDirectory: tempDir.path,
    environment: {},
    includeParentEnvironment: false,
  );

  group('E2E: argument errors', () {
    for (final (args, diagnostic) in [
      (['not-a-command'], 'Unknown or missing command.'),
      (['--not-an-option'], 'not-an-option'),
      (['sourcemap', 'bulk-upload', '--urlmap=x'], 'urlmap'),
      (['--config-file'], 'config-file'),
      (
        [
          'deployments',
          '--token=test-token',
          '--api-key=test-key',
          '--version=1.0.0',
          '--scm-type=Unsupported',
        ],
        'scm-type',
      ),
    ]) {
      test('exits 2 for ${args.join(' ')}', () async {
        final result = await runCli(args);

        expect(result.stdout, contains('Error:'));
        expect(result.stdout, contains(diagnostic));
        expect(result.stdout, contains('Usage: raygun-cli'));
        expect(result.exitCode, 2);
      });
    }
  });

  group('E2E: informational arguments', () {
    for (final (args, diagnostic) in [
      (<String>[], 'Usage: raygun-cli'),
      (['--help'], 'Usage: raygun-cli'),
      (['--version'], 'raygun-cli version:'),
      (['sourcemap', '--help'], 'Usage: raygun-cli sourcemap'),
      (
        ['sourcemap', 'bulk-upload', '--help'],
        'Usage: raygun-cli sourcemap bulk-upload',
      ),
    ]) {
      test('exits 0 for $args', () async {
        final result = await runCli(args);

        expect(result.stdout, contains(diagnostic));
        expect(result.stdout, isNot(contains('Error:')));
        expect(result.exitCode, 0);
      });
    }
  });

  test('preserves exit 1 for ProGuard command-level validation', () async {
    final result = await runCli(['proguard']);

    expect(result.stdout, contains('Missing "--path"'));
    expect(result.exitCode, 1);
  });
}
