import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  final enabled = Platform.environment['RAYGUN_LIVE_BREAKPAD'] == '1';

  test(
    'upload Breakpad and both PDB formats and reject invalid symbols',
    () async {
      final cwd = Directory.systemTemp.createTempSync('raygun_breakpad_');
      addTearDown(() => cwd.deleteSync(recursive: true));
      await checkBreakpad(
        settings: Platform.environment,
        cwd: cwd,
        runCli: (path, environment) => Process.run(
          Platform.resolvedExecutable,
          [p.absolute('bin/raygun_cli.dart'), 'breakpad', '--path=$path'],
          workingDirectory: cwd.path,
          includeParentEnvironment: false,
          environment: environment,
        ),
      );
    },
    skip: enabled ? false : 'Set RAYGUN_LIVE_BREAKPAD=1 for a disposable app',
    timeout: const Timeout(Duration(minutes: 10)),
  );
}

/// Exercises the live preflight with either real or offline CLI invocations.
Future<void> checkBreakpad({
  required Map<String, String> settings,
  required Directory cwd,
  required Future<ProcessResult> Function(String, Map<String, String>) runCli,
}) async {
  String setting(String name) {
    final value = settings[name];
    if (value == null || value.trim().isEmpty) fail('Missing $name');
    return value;
  }

  final appId = setting('RAYGUN_LIVE_APP_ID');
  final token = setting('RAYGUN_LIVE_TOKEN');
  final samples = <String, String>{};
  // Check all three samples before making any persistent uploads.
  for (final (name, extension, signature) in [
    ('RAYGUN_LIVE_SYM', '.sym', 'MODULE '),
    ('RAYGUN_LIVE_PORTABLE_PDB', '.pdb', 'BSJB'),
    ('RAYGUN_LIVE_WINDOWS_PDB', '.pdb', 'Microsoft C/C++ MSF'),
  ]) {
    final path = p.absolute(setting(name));
    if (p.extension(path).toLowerCase() != extension ||
        FileSystemEntity.typeSync(path) != FileSystemEntityType.file) {
      fail('Expected a regular $extension file for $name');
    }
    final header = await File(
      path,
    ).openRead(0, signature.length).expand((chunk) => chunk).toList();
    if (String.fromCharCodes(header) != signature) {
      fail('Wrong format for $name');
    }
    samples[name] = path;
  }

  final invalid = File(p.join(cwd.path, 'invalid.sym'))
    ..writeAsStringSync('Not a symbol file');
  samples['invalid'] = invalid.path;

  for (final MapEntry(:key, :value) in samples.entries) {
    final result = await runCli(value, {
      'RAYGUN_APP_ID': appId,
      'RAYGUN_TOKEN': token,
    });
    // Never print raw server output or credentials in test failures.
    final output = '${result.stdout}\n${result.stderr}';
    expect(output.contains(token), isFalse, reason: key);
    expect(result.exitCode, key == 'invalid' ? 1 : 0, reason: key);
    if (key == 'invalid') {
      expect(
        output.contains('Error uploading Breakpad file: 200'),
        isTrue,
        reason: 'Expected a rejection from Raygun, not a transport error',
      );
    }
  }
}
