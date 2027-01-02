@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../integration_test/breakpad_live_test.dart' show checkBreakpad;
import '../integration_test/deployments_live_test.dart' show checkDeployments;

void main() {
  late Directory tempDir;
  late Directory binaries;
  late String cliBinary;
  late String controlledCliBinary;
  final cliEntry = p.absolute('bin/raygun_cli.dart');
  final controlledCliEntry = p.absolute('test/fixtures/cli_with_http.dart');

  setUpAll(() async {
    binaries = Directory.systemTemp.createTempSync('raygun_cli_binaries_');
    addTearDown(() => binaries.deleteSync(recursive: true));
    final extension = Platform.isWindows ? '.exe' : '';
    cliBinary = p.join(binaries.path, 'raygun-cli$extension');
    controlledCliBinary = p.join(binaries.path, 'controlled-cli$extension');
    for (final (source, binary) in [
      (cliEntry, cliBinary),
      (controlledCliEntry, controlledCliBinary),
    ]) {
      final result = await Process.run(Platform.resolvedExecutable, [
        'compile',
        'exe',
        if (source == controlledCliEntry) ...[
          '-Dno_default_http_client=true',
          '-Draygun.httpTimeoutSeconds=1',
        ],
        source,
        '-o',
        binary,
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    }
  });

  final invocations = <String, List<String>>{
    'sourcemap': [
      'sourcemap',
      '--app-id=test-app',
      '--token=test-token',
      '--uri=https://example.com/app.js',
      '--input-map=app.js.map',
    ],
    'flutter sourcemap': [
      'sourcemap',
      '--platform=flutter',
      '--app-id=test-app',
      '--token=test-token',
      '--base-uri=https://example.com/',
    ],
    'bulk sourcemap': [
      'sourcemap',
      'bulk-upload',
      '--app-id=test-app',
      '--token=test-token',
      '--path=sources.zip',
      '--url-map=urlmap.json',
    ],
    'symbols upload': [
      'symbols',
      'upload',
      '--app-id=test-app',
      '--token=test-token',
      '--path=app.symbols',
      '--version=1.2.3',
    ],
    'symbols list': [
      'symbols',
      'list',
      '--app-id=test-app',
      '--token=test-token',
    ],
    'symbols delete': [
      'symbols',
      'delete',
      '--app-id=test-app',
      '--token=test-token',
      '--id=symbol-123',
    ],
    'deployments': [
      'deployments',
      '--token=test-token',
      '--api-key=test-key',
      '--version=1.2.3',
    ],
    'proguard': [
      'proguard',
      '--app-id=test-app',
      '--token=test-token',
      '--path=mapping.txt',
      '--version=1.2.3',
    ],
    'dsym': [
      'dsym',
      '--app-id=test-app',
      '--token=test-token',
      '--path=dsym.zip',
    ],
    'breakpad': [
      'breakpad',
      '--app-id=test-app',
      '--token=test-token',
      '--path=app.sym',
    ],
  };

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('raygun_cli_arguments_');
    for (final name in [
      'app.js.map',
      'app.symbols',
      'mapping.txt',
      'dsym.zip',
      'app.sym',
      'build/web/main.dart.js.map',
    ]) {
      File(p.join(tempDir.path, name))
        ..createSync(recursive: true)
        ..writeAsStringSync('test input');
    }
    final archive = Archive()
      ..add(ArchiveFile.string('app.js.map', '{"version":3}'))
      ..add(ArchiveFile.string('app.js', 'console.log("source");'));
    File(
      p.join(tempDir.path, 'sources.zip'),
    ).writeAsBytesSync(ZipEncoder().encodeBytes(archive));
    File(p.join(tempDir.path, 'urlmap.json')).writeAsStringSync(
      jsonEncode([
        for (final name in ['app.js.map', 'app.js'])
          {'filename': name, 'url': 'https://example.com/$name'},
      ]),
    );
  });

  tearDown(() {
    tempDir.deleteSync(recursive: true);
  });

  Future<ProcessResult> runCli(
    List<String> args, {
    String? response,
    Map<String, String> environment = const {},
  }) => Process.run(
    response == null ? cliBinary : controlledCliBinary,
    args,
    workingDirectory: tempDir.path,
    environment: {...environment, 'CLI_TEST_RESPONSE': ?response},
    includeParentEnvironment: false,
  );

  group('E2E: argument errors', () {
    for (final option in [
      'token',
      'api-key',
      'external-access-token',
      'typo',
    ]) {
      test('never echoes a value joined to --$option', () async {
        final result = await runCli([
          'deployments',
          '--${option}Private_123-xyz',
        ]);
        expect(result.exitCode, 2);
        expect(
          '${result.stdout}${result.stderr}',
          isNot(contains('Private_123')),
        );
      });
    }

    for (final (args, diagnostic) in [
      (['not-a-command'], 'Unknown or missing command.'),
      (['--not-an-option'], 'unknown option'),
      (['sourcemap', 'bulk-upload', '--urlmap=x'], 'unknown option'),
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
      for (final name in ['symbols', 'deployments', 'proguard', 'dsym'])
        ([name, '--help'], 'Usage: raygun-cli $name'),
      for (final subcommand in ['upload', 'list', 'delete'])
        (['symbols', subcommand, '--help'], 'Usage: raygun-cli symbols'),
    ]) {
      test('exits 0 for $args', () async {
        final result = await runCli(args);

        expect(result.stdout, contains(diagnostic));
        expect(result.stdout, isNot(contains('Error:')));
        expect(result.exitCode, 0);
      });
    }
  });

  group('E2E: authenticated request safety', () {
    for (final (name, flag, key) in [
      ('symbols delete', 'id', null),
      ('dsym', 'app-id', 'RAYGUN_APP_ID'),
      ('deployments', 'api-key', 'RAYGUN_API_KEY'),
    ]) {
      for (final source in ['environment', 'file', 'argument']) {
        test('$name rejects a shadowed $source token in --$flag', () async {
          if (source == 'file') {
            File(
              p.join(tempDir.path, '.env'),
            ).writeAsStringSync('RAYGUN_TOKEN=old-marker\n');
          }
          final result = await runCli(
            [
              '-v',
              invocations[name]!.first,
              if (source == 'argument') '--token',
              if (source == 'argument') 'old-marker',
              ...invocations[name]!
                  .skip(1)
                  .where((arg) => !arg.startsWith('--$flag=')),
              '--$flag=prefix-old-marker',
            ],
            response: 'success',
            environment: {
              if (source == 'environment') 'RAYGUN_TOKEN': 'old-marker',
            },
          );
          final output = '${result.stdout}${result.stderr}';
          expect(result.exitCode, 2, reason: output);
          expect(output, isNot(contains('TEST REQUEST:')));
          expect(output, isNot(contains('old-marker')));
        });
      }
      if (key == null) continue;
      final args = invocations[name]!
          .where((arg) => !arg.startsWith('--$flag='))
          .toList();
      test(
        '$name rejects a shadowed token in the environment identifier',
        () async {
          final result = await runCli(
            args,
            response: 'success',
            environment: {key: 'old-marker', 'RAYGUN_TOKEN': 'old-marker'},
          );
          expect(result.exitCode, 2, reason: result.stdout);
          expect(result.stdout, isNot(contains('TEST REQUEST:')));
        },
      );
      test(
        '$name protects interpolated identifiers across token redefinition',
        () async {
          File(p.join(tempDir.path, '.env')).writeAsStringSync(
            'export RAYGUN_TOKEN = old-marker\n'
            'ALIAS=\${RAYGUN_TOKEN}\n$key=prefix-\$ALIAS\n'
            'RAYGUN_TOKEN=new-marker\n',
          );
          final result = await runCli(args, response: 'success');
          expect(result.exitCode, 2, reason: result.stdout);
          expect(result.stdout, isNot(contains('TEST REQUEST:')));
          expect(
            '${result.stdout}${result.stderr}',
            isNot(contains('-marker')),
          );
        },
      );
    }

    for (final name in [
      'proguard',
      'dsym',
      'breakpad',
      'deployments',
      'symbols list',
    ]) {
      test('$name rejects a redirect without following it', () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final methods = <String>[];
        server.listen((request) async {
          methods.add(request.method);
          await request.drain<void>();
          if (request.uri.path == '/next') {
            request.response.write('true');
          } else {
            request.response.statusCode = HttpStatus.seeOther;
            request.response.headers.set(HttpHeaders.locationHeader, '/next');
          }
          await request.response.close();
        });
        final result = await runCli(
          invocations[name]!,
          response: 'success',
          environment: {'CLI_TEST_SERVER': 'http://127.0.0.1:${server.port}'},
        );
        expect(methods, [name == 'symbols list' ? 'GET' : 'POST']);
        expect(result.exitCode, 1);
      });
    }

    for (final (name, scenario) in [
      for (final name in [
        'sourcemap',
        'bulk sourcemap',
        'symbols upload',
        'deployments',
        'proguard',
        'dsym',
      ])
        (name, 'echo-error'),
      ('symbols list', 'echo-malformed'),
      ('dsym', 'echo-malformed'),
      ('dsym', 'echo-success'),
    ]) {
      test('$name keeps credentials out of $scenario diagnostics', () async {
        final result = await runCli(invocations[name]!, response: scenario);
        final output = '${result.stdout}\n${result.stderr}';
        expect(result.exitCode, scenario == 'echo-success' ? 0 : 1);
        expect(output, contains('TEST REQUEST:'));
        expect(output, isNot(contains('test-token')));
        if (name == 'deployments') expect(output, isNot(contains('test-key')));
      });
    }

    test('invalid URL map does not print file contents', () async {
      File(
        p.join(tempDir.path, 'urlmap.json'),
      ).writeAsStringSync('RAYGUN_TOKEN=private-value');
      final result = await runCli(
        invocations['bulk sourcemap']!,
        response: 'success',
      );
      expect(result.exitCode, 2);
      expect(result.stdout, isNot(contains('TEST REQUEST:')));
      expect(
        '${result.stdout}\n${result.stderr}',
        isNot(contains('private-value')),
      );
    });

    for (final (name, scenario) in [
      for (final name in [
        'proguard',
        'dsym',
        'deployments',
        'symbols upload',
        'sourcemap',
        'bulk sourcemap',
      ])
        (name, 'escaped-error'),
      ('deployments', 'escaped-key'),
      ('dsym', 'dsym-escaped-error'),
      ('proguard', 'unrecognized-error'),
    ]) {
      test('$name omits sensitive response data from $scenario', () async {
        final result = await runCli(invocations[name]!, response: scenario);
        final output = '${result.stdout}\n${result.stderr}';
        expect(result.exitCode, 1, reason: output);
        expect(output, contains('TEST REQUEST:'));
        expect(
          output.replaceAll(r'\u002d', '-'),
          isNot(contains('test-token')),
        );
        expect(output.replaceAll(r'\u002d', '-'), isNot(contains('test-key')));
        expect(output, isNot(contains('private server context')));
      });
    }

    for (final name in [
      'sourcemap',
      'flutter sourcemap',
      'proguard',
      'dsym',
      'symbols list',
      'deployments',
    ]) {
      test(
        '$name rejects an interpolated token even with a CLI override',
        () async {
          final deployment = name == 'deployments';
          final key = deployment ? 'RAYGUN_API_KEY' : 'RAYGUN_APP_ID';
          final flag = deployment ? '--api-key=' : '--app-id=';
          File(
            p.join(tempDir.path, '.env'),
          ).writeAsStringSync('$key=\$RAYGUN_TOKEN');
          final result = await runCli(
            ['-v', ...invocations[name]!.where((arg) => !arg.startsWith(flag))],
            response: 'success',
            environment: {'RAYGUN_TOKEN': 'private-value'},
          );
          expect(result.exitCode, 2, reason: result.stdout);
          expect(result.stdout, isNot(contains('TEST REQUEST:')));
          expect(
            '${result.stdout}\n${result.stderr}',
            isNot(contains('private-value')),
          );
        },
      );
    }

    for (final (name, flag) in [
      ('dsym', 'app-id'),
      ('proguard', 'app-id'),
      ('symbols delete', 'id'),
      ('deployments', 'api-key'),
    ]) {
      test('$name rejects the active token as --$flag', () async {
        final result = await runCli([
          ...invocations[name]!.where((arg) => !arg.startsWith('--$flag=')),
          '--$flag=test-token',
        ], response: 'success');
        expect(result.exitCode, 2, reason: result.stdout);
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
        expect(
          '${result.stdout}\n${result.stderr}',
          isNot(contains('test-token')),
        );
      });
    }

    test(
      'rejects an interpolated file token when the environment overrides it',
      () async {
        File(p.join(tempDir.path, '.env')).writeAsStringSync(
          'RAYGUN_TOKEN=file-canary\nRAYGUN_APP_ID=prefix-\${RAYGUN_TOKEN}\n',
        );
        final result = await runCli(
          ['dsym', '--path=dsym.zip'],
          response: 'success',
          environment: {'RAYGUN_TOKEN': 'other-token'},
        );
        expect(result.exitCode, 2, reason: result.stdout);
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
        expect(
          '${result.stdout}\n${result.stderr}',
          isNot(contains('file-canary')),
        );
      },
    );

    for (final name in ['proguard', 'dsym', 'deployments']) {
      test('$name help distinguishes optional credential flags', () async {
        final result = await runCli([name, '--help']);
        expect(
          result.stdout,
          isNot(contains(RegExp(r'--(token|app-id|api-key)\s+\(mandatory\)'))),
        );
        expect(result.stdout, contains('RAYGUN_TOKEN'));
      });
    }

    test('sourcemap help only advertises implemented platforms', () async {
      final result = await runCli(['sourcemap', '--help']);
      expect(result.stdout, contains('flutter'));
      expect(result.stdout, isNot(contains('node')));
    });
  });

  test('exits 2 for ProGuard command-level validation', () async {
    final result = await runCli(['proguard']);

    expect(result.stdout, contains('Missing "--path"'));
    expect(result.exitCode, 2);
  });

  group('E2E: breakpad', () {
    for (final (name, args) in [
      (
        'different apps',
        ['--app-id', 'other', '--app-id=test-app', '--path=app.sym'],
      ),
      ('cleared target', ['--app-id=other', '--app-id=', '--path=app.sym']),
      ('different paths', ['--path=other.pdb', '--path', 'app.sym']),
    ]) {
      test('rejects $name before selecting a file or target', () async {
        final result = await runCli(
          ['breakpad', '--token=test-token', ...args],
          response: 'success',
          environment: {'RAYGUN_APP_ID': 'test-app'},
        );
        expect(result.exitCode, 2);
        expect(result.stdout, contains('Conflicting values'));
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
      });
    }

    test('allows identical repeated upload options', () async {
      final result = await runCli([
        ...invocations['breakpad']!,
        '--path',
        'app.sym',
        '--app-id',
        'test-app',
      ], response: 'success');
      expect(result.exitCode, 0, reason: result.stdout);
      expect('TEST REQUEST: POST'.allMatches(result.stdout), hasLength(1));
    });

    for (final (option, value) in [
      ('path', 'test-token.sym'),
      ('path', 'missing-test-token.pdb'),
      ('path', 'env-key.sym'),
      ('path', 'old-token.pdb'),
      ('path', 'file-token/missing.sym'),
      ('app-id', 'env-key'),
      ('app-id', 'prefix-file-key'),
    ]) {
      test('keeps credentials out of $option: $value', () async {
        File(p.join(tempDir.path, '.env')).writeAsStringSync(
          'RAYGUN_API_KEY=file-key\nRAYGUN_TOKEN=file-token\n',
        );
        if (option == 'path' && !value.contains('missing')) {
          File(p.join(tempDir.path, value)).writeAsStringSync('data');
        }
        final result = await runCli(
          [
            '-v',
            'breakpad',
            '--token',
            'old-token',
            '--token=test-token',
            if (option == 'path') '--app-id=test-app' else '--path=app.sym',
            '--$option=$value',
          ],
          response: 'success',
          environment: {'RAYGUN_API_KEY': 'env-key'},
        );
        final output = '${result.stdout}${result.stderr}';
        expect(
          output,
          isNot(
            contains(
              RegExp('test-token|old-token|file-token|env-key|file-key'),
            ),
          ),
        );
        expect(output, isNot(contains('TEST REQUEST:')));
        expect(result.exitCode, 2);
      });
    }

    test(
      'live preflight rejects oversized final sample before any upload',
      () async {
        final sym = File(p.join(tempDir.path, 'app.sym'))
          ..writeAsStringSync('MODULE sample');
        final portable = File(p.join(tempDir.path, 'portable.pdb'))
          ..writeAsStringSync('BSJB');
        final windows = File(p.join(tempDir.path, 'windows.pdb'))
          ..writeAsStringSync('Microsoft C/C++ MSF 7.00');
        final calls = <String>[];
        Future<void> runSamples() => checkBreakpad(
          cwd: tempDir,
          settings: {
            'RAYGUN_LIVE_APP_ID': 'test-app',
            'RAYGUN_LIVE_TOKEN': 'test-token',
            'RAYGUN_LIVE_SYM': sym.path,
            'RAYGUN_LIVE_PORTABLE_PDB': portable.path,
            'RAYGUN_LIVE_WINDOWS_PDB': windows.path,
          },
          runCli: (path, env) async {
            calls.add(path);
            if (p.basename(path) == 'invalid.sym') {
              return ProcessResult(
                0,
                1,
                'Error uploading Breakpad file: 200',
                '',
              );
            }
            return ProcessResult(0, 0, '', '');
          },
        );
        await runSamples();
        expect(calls, [
          sym.path,
          portable.path,
          windows.path,
          p.join(tempDir.path, 'invalid.sym'),
        ]);
        calls.clear();
        final handle = windows.openSync(mode: FileMode.append);
        try {
          handle.truncateSync(2_001_000_000 - 1);
        } finally {
          handle.closeSync();
        }
        await expectLater(runSamples(), throwsA(isA<TestFailure>()));
        expect(calls, isEmpty);
      },
      skip: Platform.isWindows,
    );

    test(
      'advertises both formats and shows help before loading config',
      () async {
        final usage = await runCli(['--help']);
        expect(usage.stdout, contains('breakpad'));
        expect(usage.stdout, contains('PDB'));
        final result = await runCli([
          '--config-file=missing.env',
          'breakpad',
          '-h',
        ]);
        expect(result.exitCode, 0);
        for (final text in [
          '.sym',
          '.pdb',
          'cr.symbols:write',
          'RAYGUN_TOKEN',
          'RAYGUN_APP_ID',
        ]) {
          expect(result.stdout, contains(text));
        }
      },
    );

    for (final path in ['app.pdb.zip', 'app.symbols', 'empty.sym']) {
      test('rejects $path before HTTP', () async {
        if (path == 'empty.sym') File(p.join(tempDir.path, path)).createSync();
        if (path == 'app.pdb.zip') {
          File(p.join(tempDir.path, path)).writeAsStringSync('data');
        }
        final result = await runCli([
          ...invocations['breakpad']!.take(3),
          '--path=$path',
        ], response: 'success');
        expect(result.exitCode, 2);
        expect(result.stdout, contains(path == 'empty.sym' ? 'empty' : '.pdb'));
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
      });
    }

    test(
      'counts multipart overhead towards the 2,001 MB request limit',
      () async {
        final file = File(
          p.join(tempDir.path, 'app.sym'),
        ).openSync(mode: FileMode.write);
        try {
          file.truncateSync(2001000000 - 1);
        } finally {
          file.closeSync();
        }
        final result = await runCli(
          invocations['breakpad']!,
          response: 'headers-only',
        );
        expect(result.exitCode, 2);
        expect(result.stdout, contains('too large'));
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
      },
      skip: Platform.isWindows, // Use a sparse file, not a 2 GB allocation.
    );

    test(
      'uploads a binary PDB with its basename and configured credentials',
      () async {
        final path = p.join('build', 'Demo App.PDB');
        const bytes = [0, 255, 128, 13, 10, 65];
        File(p.join(tempDir.path, path)).writeAsBytesSync(bytes);
        File(
          p.join(tempDir.path, '.env'),
        ).writeAsStringSync('RAYGUN_APP_ID=pdb-app\n');
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final bodies = <String>[];
        server.listen((request) async {
          expect(request.method, 'POST');
          expect(request.headers.value('Authorization'), 'Bearer test-token');
          bodies.add(await latin1.decoder.bind(request).join());
          request.response.write('{"Status":"Success","Message":"Uploaded"}');
          await request.response.close();
        });
        final result = await runCli(
          ['breakpad', '--path', path],
          response: 'success',
          environment: {
            'RAYGUN_TOKEN': 'test-token',
            'CLI_TEST_EXPECT_URL':
                'https://api.raygun.com/v3/applications/pdb-app/symbols/breakpad',
            'CLI_TEST_SERVER': 'http://127.0.0.1:${server.port}',
          },
        );
        expect(result.exitCode, 0, reason: result.stdout);
        expect(
          bodies.single,
          contains('name="SymbolFile"; filename="Demo App.PDB"'),
        );
        expect(
          bodies.single,
          contains('\r\n\r\n${latin1.decode(bytes)}\r\n--'),
        );
        expect(
          'content-disposition:'.allMatches(bodies.single.toLowerCase()),
          hasLength(1),
        );
      },
    );

    test(
      'explains a lost connection without inventing a status or retrying',
      () async {
        final result = await runCli(
          invocations['breakpad']!,
          response: 'connection',
        );
        expect(result.exitCode, 1);
        expect('TEST REQUEST: POST'.allMatches(result.stdout), hasLength(1));
        expect(result.stdout, contains('not confirmed'));
        expect(result.stdout, contains('credentials'));
        expect(result.stdout, isNot(contains('413')));
      },
    );

    for (final name in ['breakpad', 'dsym']) {
      test('$name rejects contradictory duplicate status keys', () async {
        final result = await runCli(
          invocations[name]!,
          response: 'success',
          environment: {
            'CLI_TEST_BODY':
                r'{"Status":"Failure","Message":"denied","St\u0061tus":"Success"}',
          },
        );
        expect(result.exitCode, 1);
        expect(result.stdout, isNot(contains('Success uploading')));
      });
    }

    test('allows nested status fields and quoted keys in a message', () async {
      final result = await runCli(
        invocations['breakpad']!,
        response: 'success',
        environment: {
          'CLI_TEST_BODY':
              r'{"Status":"Success","Message":"\"Status\": ok","extra":[{"Status":"ok"}]}',
        },
      );
      expect(result.exitCode, 0, reason: result.stdout);
    });

    for (final (name, body) in [
      ('failure', '{"Status":"Failure","Message":"Invalid symbols"}'),
      ('error', r'{"Status":"Error","Message":"test\u002dtoken"}'),
      ('duplicate message', '{"Status":"Success","Message":42,"Message":"ok"}'),
      ('unknown status', '{"Status":"OK","Message":"Uploaded"}'),
      ('incomplete confirmation', '{"Status":"Success"}'),
      ('invalid message', '{"Status":"Success","Message":42}'),
      ('malformed JSON', 'not JSON: test-token'),
    ]) {
      test('fails safely on HTTP 200 with $name', () async {
        final result = await runCli(
          invocations['breakpad']!,
          response: 'success',
          environment: {'CLI_TEST_BODY': body},
        );
        final output = '${result.stdout}${result.stderr}';
        expect(result.exitCode, 1, reason: output);
        expect('TEST REQUEST: POST'.allMatches(output), hasLength(1));
        if (name == 'failure') expect(output, contains('Invalid symbols'));
        expect(output, isNot(contains('Success uploading')));
        expect(
          output.replaceAll(r'\u002d', '-'),
          isNot(contains('test-token')),
        );
      });
    }
  });

  group('E2E: deployment targets', () {
    const args = ['-v', 'deployments', '--version=1.2.3', '--token=test-token'];
    const envApp = {'RAYGUN_APP_ID': 'env-app'};
    const envKey = {'RAYGUN_API_KEY': 'env-key'};
    const fileApp = 'RAYGUN_APP_ID=file-app\n';
    const fileKey = 'RAYGUN_API_KEY=file-key\n';

    for (final (key, value, file) in [
      ('RAYGUN_API_KEY', '', '$fileApp$fileKey'),
      ('RAYGUN_API_KEY', 'next-key', fileKey),
      ('RAYGUN_APP_ID', 'next-app', fileApp),
    ]) {
      test(
        'rejects duplicate $key in .env (${value.isEmpty ? 'blank' : 'populated'})',
        () async {
          File(
            p.join(tempDir.path, '.env'),
          ).writeAsStringSync('${file}export $key = $value\n');
          final result = await runCli(
            [
              ...args,
              if (key == 'RAYGUN_API_KEY') '--comment=release file-key',
            ],
            response: 'success',
            environment: {
              if (value.isEmpty) 'CLI_TEST_EXPECT_APP_ID': 'file-app',
              if (key == 'RAYGUN_APP_ID') 'CLI_TEST_EXPECT_APP_ID': value,
            },
          );
          final output = '${result.stdout}${result.stderr}';
          expect(result.exitCode, 2, reason: output);
          expect(output, contains('Define $key only once'));
          expect(output, isNot(contains('TEST REQUEST:')));
          expect(
            output,
            isNot(contains(RegExp(r'file-key|file-app|next-key|next-app'))),
          );
        },
      );
    }

    for (final (name, options, env, file, appId, key) in [
      (
        'explicit ID overrides configured keys',
        ['--app-id=cli-app'],
        {...envApp, ...envKey},
        fileKey,
        'cli-app',
        null,
      ),
      (
        'explicit key overrides configured IDs',
        ['--api-key=cli-key'],
        envApp,
        fileApp,
        null,
        'cli-key',
      ),
      (
        'identical repeated IDs still override configured keys',
        ['--app-id=cli-app', '--app-id', 'cli-app'],
        envKey,
        fileKey,
        'cli-app',
        null,
      ),
      (
        'environment ID overrides file ID',
        <String>[],
        envApp,
        fileApp,
        'env-app',
        null,
      ),
      (
        'blank values fall through to file ID',
        ['--app-id= ', '--api-key='],
        {'RAYGUN_APP_ID': ' ', 'RAYGUN_API_KEY': ' '},
        '${fileApp}RAYGUN_API_KEY=\n',
        'file-app',
        null,
      ),
      (
        'environment key wins over both IDs',
        <String>[],
        {...envApp, ...envKey},
        fileApp,
        null,
        'env-key',
      ),
      (
        'file key wins over environment ID',
        <String>[],
        envApp,
        fileKey,
        null,
        'file-key',
      ),
      (
        'file key wins over file ID',
        <String>[],
        <String, String>{},
        '$fileApp$fileKey',
        null,
        'file-key',
      ),
    ]) {
      test(name, () async {
        File(p.join(tempDir.path, '.env')).writeAsStringSync(file);
        final result = await runCli(
          [...args, ...options],
          response: 'success',
          environment: {
            ...env,
            'CLI_TEST_EXPECT_TOKEN': 'test-token',
            'CLI_TEST_EXPECT_APP_ID': ?appId,
            'CLI_TEST_EXPECT_KEY': ?key,
          },
        );
        final output = '${result.stdout}\n${result.stderr}';
        expect(result.exitCode, 0, reason: output);
        expect('TEST REQUEST: POST'.allMatches(output), hasLength(1));
        expect(
          output,
          contains('Resolved ${appId != null ? 'app-id' : 'api-key'} from'),
        );
        expect(
          output,
          isNot(contains(RegExp(r'test-token|(?:cli|env|file)-(?:key|app)'))),
        );
      });
    }

    for (final (name, options, env, diagnostic) in [
      (
        'both explicit targets',
        ['--app-id=cli-app', '--api-key=cli-key'],
        envKey,
        '--api-key',
      ),
      (
        'a repeated ID hiding a conflict',
        ['--app-id=cli-app', '--api-key=cli-key', '--app-id='],
        envKey,
        '--app-id',
      ),
      (
        'a repeated key falling back to an ID',
        ['--api-key', 'cli-key', '--api-key', ' '],
        envApp,
        '--api-key',
      ),
      (
        'a repeated ID falling back to a key',
        ['--app-id', 'cli-app', '--app-id='],
        envKey,
        '--app-id',
      ),
      (
        'two different API keys',
        ['--api-key=cli-key', '--api-key=other-key'],
        envApp,
        '--api-key',
      ),
      ('neither target', <String>[], <String, String>{}, 'RAYGUN_APP_ID'),
      (
        'malformed explicit ID with configured key',
        ['--app-id=bad/path'],
        envKey,
        '--app-id',
      ),
      (
        'invalid implicit key with valid ID',
        <String>[],
        {...envApp, 'RAYGUN_API_KEY': 'bad/path'},
        '--api-key',
      ),
      (
        'overridden token in ID',
        ['--app-id=old-token'],
        {'RAYGUN_TOKEN': 'old-token'},
        'Raygun token',
      ),
    ]) {
      test('rejects $name without a request', () async {
        final result = await runCli(
          [...args, ...options],
          response: 'success',
          environment: env,
        );
        final output = '${result.stdout}\n${result.stderr}';
        expect(result.exitCode, 2, reason: output);
        expect(output, contains(diagnostic));
        expect(output, isNot(contains('TEST REQUEST:')));
        expect(
          output,
          isNot(contains(RegExp(r'old-token|test-token|cli-key|bad/path'))),
        );
      });
    }

    for (final (source, id, response) in [
      ('environment', 'test-key', 'escaped-key'),
      ('overridden .env', 'prefix-file-key-suffix', 'success'),
    ]) {
      test('rejects an app ID containing the $source API key', () async {
        File(p.join(tempDir.path, '.env')).writeAsStringSync(fileKey);
        final result = await runCli(
          [...args.skip(1), '--app-id=$id'],
          response: response,
          environment: {'RAYGUN_API_KEY': 'test-key'},
        );
        final output = '${result.stdout}${result.stderr}';
        expect(output, isNot(contains(RegExp(r'test-key|file-key'))));
        expect(output, isNot(contains('TEST REQUEST:')));
        expect(result.exitCode, 2);
      });
    }

    for (final (field, secret) in [
      ('version', 'test-token'),
      ('comment', 'cli-key'),
      ('owner-name', 'file-key'),
      ('email-address', 'env-key'),
      ('scm-identifier', 'old-token'),
    ]) {
      test(
        'rejects a credential embedded in --$field before logging or sending',
        () async {
          File(p.join(tempDir.path, '.env')).writeAsStringSync(fileKey);
          final result = await runCli(
            [
              '-v',
              'deployments',
              '--token',
              'old-token',
              '--token=test-token',
              if (field != 'version') '--version=1.2.3',
              if (secret == 'cli-key')
                '--api-key=cli-key'
              else
                '--app-id=cli-app',
              '--$field=prefix-$secret-suffix',
            ],
            response: 'success',
            environment: envKey,
          );
          final output = '${result.stdout}${result.stderr}';
          expect(output, isNot(contains(secret)));
          expect(output, isNot(contains('TEST REQUEST:')));
          expect(result.exitCode, 2);
        },
      );
    }

    test('rejects a token in metadata without verbose logging', () async {
      final result = await runCli([
        ...args.skip(1),
        '--api-key=cli-key',
        '--comment=test-token',
      ], response: 'success');
      expect(result.exitCode, 2);
      expect(result.stdout, isNot(contains('TEST REQUEST:')));
    });

    test('a different confirmed ID fails without retrying by key', () async {
      final result = await runCli(
        [...args, '--app-id=cli-app'],
        response: 'success',
        environment: {
          ...envKey,
          'CLI_TEST_BODY':
              '{"identifier":"id","version":"1.2.3","applicationIdentifier":"other-app"}',
        },
      );
      expect(result.exitCode, 1, reason: result.stdout);
      expect(
        'TEST REQUEST: POST'.allMatches(result.stdout as String),
        hasLength(1),
      );
      expect(result.stdout, contains('different application'));
      expect(result.stdout, isNot(contains('Deployment created successfully')));
    });
  });

  group('E2E: live deployment safeguards', () {
    const lookup = '/v3/applications/api-key/test-key';
    const deployments = '/v3/applications/test-app/deployments';
    const application = '{"identifier":"test-app","apiKey":"test-key"}';
    for (final (name, path, status, body) in [
      (
        'another app',
        lookup,
        200,
        '{"identifier":"other","apiKey":"test-key"}',
      ),
      ('missing identifier', lookup, 200, '{"apiKey":"test-key"}'),
      ('missing key', lookup, 200, '{"identifier":"test-app"}'),
      (
        'wrong key',
        lookup,
        200,
        '{"identifier":"test-app","apiKey":"other-key"}',
      ),
      ('malformed lookup', lookup, 200, 'not json'),
      ('access denied', lookup, 403, application),
      ('error instead of list', deployments, 200, '{"error":"test-key"}'),
      ('malformed list', deployments, 200, 'not json: test-key'),
    ]) {
      test('no writes when preflight returns $name', () async {
        final requests = <String>[];
        final client = MockClient((request) async {
          requests.add('${request.method} ${request.url.path}');
          if (request.url.path == path) return http.Response(body, status);
          return http.Response(
            request.url.path == lookup ? application : '[]',
            200,
          );
        });
        addTearDown(client.close);
        await expectLater(
          checkDeployments(
            appId: 'test-app',
            apiKey: 'test-key',
            token: 'test-token',
            client: client,
            runCli: (_, _) => throw StateError('Unexpected deployment'),
          ),
          throwsA(
            isA<TestFailure>().having(
              (e) => e.toString(),
              'diagnostic',
              isNot(contains(RegExp(r'test-key|other-key|test-token'))),
            ),
          ),
        );
        expect(requests, [
          'GET $lookup',
          if (path == deployments) 'GET $deployments',
        ]);
      });
    }

    test(
      'each live subprocess has just its own target and cleans up',
      () async {
        final targets = <List<String>>[];
        final deleted = <String>[];
        late String version;
        final client = MockClient((request) async {
          if (request.url.path == lookup) {
            return http.Response(application, 200);
          }
          if (request.url.path == deployments) return http.Response('[]', 200);
          if (request.method == 'DELETE') {
            deleted.add(version);
            return http.Response('', 204);
          }
          return http.Response(
            jsonEncode({
              'identifier': 'deployment-123',
              'applicationIdentifier': 'test-app',
              'version': version,
            }),
            200,
          );
        });
        addTearDown(client.close);
        await checkDeployments(
          appId: 'test-app',
          apiKey: 'test-key',
          token: 'test-token',
          client: client,
          runCli: (value, env) {
            version = value;
            targets.add(env.keys.where((k) => k != 'RAYGUN_TOKEN').toList());
            return runCli(
              ['-v', 'deployments', '--version=$version'],
              response: 'success',
              environment: {
                ...env,
                'CLI_TEST_EXPECT_TOKEN': 'test-token',
                if (targets.length == 1)
                  'CLI_TEST_EXPECT_APP_ID': 'test-app'
                else
                  'CLI_TEST_EXPECT_KEY': 'test-key',
              },
            );
          },
        );
        expect(targets, [
          ['RAYGUN_APP_ID'],
          ['RAYGUN_API_KEY'],
        ]);
        expect(deleted.toSet(), hasLength(2));
      },
    );
  });

  group('E2E: targets and confirmations', () {
    for (final name in [
      'sourcemap',
      'flutter sourcemap',
      'bulk sourcemap',
      'symbols upload',
      'symbols list',
      'deployments',
    ]) {
      final option = name == 'deployments' ? 'api-key' : 'app-id';
      for (final value in ['first/../second', 'first?x', 'first%2Fsecond']) {
        test('$name rejects a malformed $option ($value)', () async {
          final result = await runCli([
            ...invocations[name]!.where((arg) => !arg.startsWith('--$option=')),
            '--$option=$value',
          ], response: 'success');
          expect(result.exitCode, 2, reason: result.stdout);
          expect(result.stdout, contains(option));
          expect(result.stdout, isNot(contains('TEST REQUEST:')));
          expect('${result.stdout}\n${result.stderr}', isNot(contains(value)));
        });
      }
    }

    for (final name in [
      'dsym',
      'breakpad',
      'sourcemap',
      'flutter sourcemap',
      'bulk sourcemap',
    ]) {
      test('$name rejects a misplaced global version flag', () async {
        final result = await runCli([
          ...invocations[name]!,
          '--version',
          '1.2',
        ], response: 'success');
        expect(result.exitCode, 2, reason: result.stdout);
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
      });
    }

    for (final (name, body) in [
      (
        'deployments',
        '{"identifier":"id","applicationIdentifier":"app","version":"9.9.9"}',
      ),
      ('symbols upload', '{"name":"app.symbols","version":"9.9.9"}'),
      ('symbols upload', '{"name":"other.symbols","version":"1.2.3"}'),
      (
        'symbols upload',
        '{"name":"app.symbols","version":"1.2.3","applicationIdentifier":"wrong"}',
      ),
      (
        'symbols list',
        '[{"name":"x","identifier":"id","version":"1","applicationIdentifier":"wrong"}]',
      ),
      ('sourcemap', '{"fileName":"other.js.map"}'),
      (
        'sourcemap',
        '{"fileName":"app.js.map","applicationIdentifier":"wrong"}',
      ),
      (
        'sourcemap',
        '{"fileName":"app.js.map","uri":"https://example.com/other.js"}',
      ),
      ('flutter sourcemap', '{"fileName":"main.dart.js.map","uri":false}'),
      (
        'bulk sourcemap',
        '{"sourceMaps":[{"fileName":"app.js.map","uri":"https://example.com/app.js"},{"fileName":"app.js"}],"failures":[]}',
      ),
      ('sourcemap', '{"error":"rejected"}'),
      ('flutter sourcemap', '{"fileName":" "}'),
      ('symbols upload', '{"error":"rejected"}'),
      ('symbols upload', '{"name":"app.symbols","version":true}'),
      ('symbols list', '[{}]'),
      (
        'symbols list',
        '[{"name":"app.symbols","version":"1.2","identifier":""}]',
      ),
      for (final files in [
        '[{"fileName":"app.js"}]',
        '[{"fileName":"app.js"},{"fileName":"app.js"}]',
        '[{"fileName":"app.js"},{"fileName":"other.js"}]',
        '[{},{}]',
      ])
        ('bulk sourcemap', '{"sourceMaps":$files,"failures":[]}'),
    ]) {
      test('$name rejects an unconfirmed result: $body', () async {
        final result = await runCli(
          invocations[name]!,
          response: 'success',
          environment: {'CLI_TEST_BODY': body},
        );
        expect(result.stdout, contains('TEST REQUEST:'));
        expect(result.exitCode, 1, reason: result.stdout);
        expect(result.stdout, isNot(contains('successfully')));
        expect(result.stdout, isNot(contains('failed: 0')));
      });
    }
  });

  group('E2E: operation outcomes', () {
    for (final entry in invocations.entries) {
      test('${entry.key} exits 0 on success', () async {
        final result = await runCli(entry.value, response: 'success');
        expect(
          result.exitCode,
          0,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, contains('TEST REQUEST:'));
        expect(result.stdout, isNot(contains('Error:')));
        if (entry.key == 'deployments') {
          expect(
            result.stdout,
            contains('Deployment identifier: deployment-123'),
          );
        }
      });

      test('${entry.key} keeps credentials out of verbose output', () async {
        final result = await runCli([
          '-v',
          ...entry.value,
        ], response: 'success');
        final output = '${result.stdout}\n${result.stderr}';
        expect(result.exitCode, 0, reason: output);
        expect(output, contains('[VERBOSE] Resolved'));
        expect(output, isNot(contains('test-token')));
        expect(output, isNot(contains('test-key')));
      });

      for (final (response, diagnostic) in [
        ('401', '401'),
        if (entry.key == 'breakpad') ...[
          ('403', '403'),
          ('404', '404'),
          ('413', 'too large'),
        ],
        if (entry.key == 'proguard') ...[
          ('proguard-duplicate', 'File 1.2.3 already exists'),
          ('proguard-extension', 'File must have .txt extension'),
        ],
        ('429', '429'),
        ('500', '500'),
        ('connection', 'Simulated connection failure'),
        ('timeout', 'Simulated timeout'),
        ('unexpected', 'Simulated unexpected failure'),
      ]) {
        test('${entry.key} exits 1 for $response', () async {
          final result = await runCli(entry.value, response: response);
          expect(
            result.exitCode,
            1,
            reason: '${result.stdout}\n${result.stderr}',
          );
          expect(result.stdout, contains('TEST REQUEST:'));
          expect(result.stdout, contains(diagnostic));
          if (response == '401' &&
              const {'proguard', 'dsym', 'breakpad'}.contains(entry.key)) {
            expect(result.stdout, contains('Unauthorized'));
          }
          expect(result.stdout, isNot(contains('Usage: raygun-cli')));
          final output = '${result.stdout}\n${result.stderr}';
          expect(output, isNot(contains('test-token')));
          expect(output, isNot(contains('test-key')));
        });
      }
    }

    test(
      'symbols list shows the ID needed to delete a specific file',
      () async {
        final result = await runCli(
          invocations['symbols list']!,
          response: 'symbols-populated',
        );
        expect(
          result.exitCode,
          0,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, contains('app.android-arm64.symbols'));
        expect(result.stdout, contains('Identifier: symbol-123'));
        expect(result.stdout, contains('App Version: 1.2.3'));
      },
    );

    test('dSYM exits 1 when HTTP 200 reports a failed upload', () async {
      final result = await runCli(
        invocations['dsym']!,
        response: 'dsym-failure',
      );
      final output = '${result.stdout}\n${result.stderr}';
      expect(result.stdout, contains('TEST REQUEST:'));
      expect(output, contains('No dSYM file found'));
      expect(result.exitCode, 1, reason: output);
      expect(output, isNot(contains('Success uploading dSYM')));
    });

    for (final (name, response) in [
      ('deployments', 'missing-identifier'),
      ('deployments', 'malformed-created'),
      ('proguard', 'proguard-false'),
      ('proguard', 'proguard-text'),
      ('proguard', 'proguard-string'),
      ('proguard', 'login-page'),
      ('symbols upload', 'malformed'),
      ('sourcemap', 'malformed'),
      ('dsym', 'malformed'),
      ('dsym', 'dsym-missing-message'),
      ('dsym', 'dsym-invalid-message'),
      for (final name in ['symbols upload', 'sourcemap', 'dsym'])
        (name, 'invalid-shape'),
    ]) {
      test('$name fails without announcing success for $response', () async {
        final result = await runCli(invocations[name]!, response: response);
        final output = '${result.stdout}\n${result.stderr}';
        expect(result.stdout, contains('TEST REQUEST:'));
        expect(result.exitCode, 1, reason: output);
        expect(
          output,
          isNot(contains(RegExp(r'\bsuccess(fully)?\b', caseSensitive: false))),
        );
        expect(output, isNot(contains('Deployment identifier: null')));
      });
    }

    for (final name in ['bulk sourcemap', 'symbols list', 'deployments']) {
      test(
        '$name exits 1 for malformed server JSON, not usage error 2',
        () async {
          final result = await runCli(
            invocations[name]!,
            response: 'malformed',
          );
          expect(
            result.exitCode,
            1,
            reason: '${result.stdout}\n${result.stderr}',
          );
          expect(result.stdout, contains('TEST REQUEST:'));
          expect(result.stdout, contains('FormatException'));
          expect(result.stdout, isNot(contains('Usage: raygun-cli')));
        },
      );

      test('$name exits 1 for the wrong server JSON shape', () async {
        final result = await runCli(
          invocations[name]!,
          response: 'invalid-shape',
        );
        expect(
          result.exitCode,
          1,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, contains('TEST REQUEST:'));
        expect(result.stdout, isNot(contains('Usage: raygun-cli')));
      });
    }

    for (final (name, response) in [
      for (final name in [
        'sourcemap',
        'bulk sourcemap',
        'symbols upload',
        'symbols list',
        'deployments',
        'proguard',
        'dsym',
        'breakpad',
      ])
        (name, 'stream-error'),
      ('symbols upload', 'stream-error-created'),
    ]) {
      test('$name exits 1 for $response while reading the response', () async {
        final result = await runCli(invocations[name]!, response: response);
        expect(
          result.exitCode,
          1,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, contains('TEST REQUEST:'));
        expect(result.stdout, contains('Simulated response stream failure'));
        expect(result.stdout, isNot(contains('Usage: raygun-cli')));
        expect(result.stdout, isNot(contains('successfully')));
      });
    }

    test('transport FormatException exits 1, not parser error 2', () async {
      final result = await runCli(
        invocations['symbols list']!,
        response: 'transport-format',
      );
      expect(result.exitCode, 1, reason: '${result.stdout}\n${result.stderr}');
      expect(result.stdout, contains('Simulated transport decoding failure'));
      expect(result.stdout, isNot(contains('Usage: raygun-cli')));
    });

    for (final (response, diagnostic) in [
      ('transport-json-unsupported', 'Infinity'),
      ('transport-stack-overflow', 'Stack Overflow'),
    ]) {
      test('bulk $response exits 1, not local-input error 2', () async {
        final result = await runCli(
          invocations['bulk sourcemap']!,
          response: response,
        );
        expect(
          result.exitCode,
          1,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, contains('TEST REQUEST:'));
        expect(result.stdout, contains(diagnostic));
        expect(result.stdout, isNot(contains('Usage: raygun-cli')));
      });
    }

    test(
      'invalid UTF-8 server response exits 1, not local-input error 2',
      () async {
        final result = await runCli(
          invocations['bulk sourcemap']!,
          response: 'invalid-utf8',
        );
        expect(
          result.exitCode,
          1,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, contains('TEST REQUEST:'));
        expect(result.stdout, isNot(contains('Usage: raygun-cli')));
      },
    );

    test('bulk upload exits 1 when the only file has no result', () async {
      final archive = Archive()
        ..add(ArchiveFile.string('app.js.map', '{"version":3}'));
      File(
        p.join(tempDir.path, 'sources.zip'),
      ).writeAsBytesSync(ZipEncoder().encodeBytes(archive));
      File(p.join(tempDir.path, 'urlmap.json')).writeAsStringSync(
        '[{"filename":"app.js.map","url":"https://example.com/app.js"}]',
      );
      final result = await runCli(
        invocations['bulk sourcemap']!,
        response: 'empty-bulk',
      );
      expect(result.stdout, contains('TEST REQUEST:'));
      expect(result.exitCode, 1, reason: '${result.stdout}\n${result.stderr}');
    });

    test(
      'partial bulk upload exits 1 and reports success and failure',
      () async {
        final result = await runCli(
          invocations['bulk sourcemap']!,
          response: 'partial',
        );
        expect(
          result.exitCode,
          1,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, contains('Uploaded: 1; failed: 1'));
        expect(result.stdout, contains('app.js: Invalid source file'));
      },
    );

    test(
      'bulk upload rejects duplicate URLs before sending any files',
      () async {
        File(p.join(tempDir.path, 'urlmap.json')).writeAsStringSync(
          '[{"filename":"app.js.map","url":"https://example.com/app.js"},'
          '{"filename":"app.js","url":"https://example.com/app.js"}]',
        );
        final result = await runCli(
          invocations['bulk sourcemap']!,
          response: 'success',
        );
        expect(result.exitCode, 2, reason: result.stdout);
        expect(result.stdout, contains('Duplicate URL'));
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
      },
    );

    test(
      'bulk upload reports both errors when Raygun detects a URL conflict',
      () async {
        final result = await runCli(
          invocations['bulk sourcemap']!,
          response: 'duplicate-url',
        );
        expect(
          result.exitCode,
          1,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, contains('Uploaded: 1; failed: 1; errors: 2'));
        expect(
          result.stdout,
          contains('app.js: urlmap contains duplicate url'),
        );
        expect(result.stdout, contains('app.js: app.js does not have a url'));
      },
    );
  });

  group('E2E: HTTP request safety', () {
    late HttpServer server;
    late List<String> bodies;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      bodies = [];
      server.listen((request) async {
        bodies.add(await utf8.decoder.bind(request).join());
        request.response.write(request.method == 'GET' ? '[]' : 'true');
        await request.response.close();
      });
    });

    test(
      'a malformed bearer token stays out of HTTP and diagnostics',
      () async {
        final result = await runCli(
          ['symbols', 'list', '--app-id=test-app'],
          response: 'success',
          environment: {
            'CLI_TEST_SERVER': 'http://127.0.0.1:${server.port}',
            'RAYGUN_TOKEN': 'CANARY\n',
          },
        );
        final output = '${result.stdout}\n${result.stderr}';
        expect(output, isNot(contains('CANARY')));
        expect(result.exitCode, 2, reason: output);
        expect(bodies, isEmpty);
      },
    );

    for (final value in ['false', 'invalid', '']) {
      test('ProGuard rejects --no-overwrite=$value before sending', () async {
        final result = await runCli([
          ...invocations['proguard']!,
          '--no-overwrite=$value',
        ], response: 'success');
        expect(result.exitCode, 2, reason: result.stdout);
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
      });
    }

    for (final (flags, overwrite) in [
      (<String>[], false),
      (['--overwrite'], true),
      (['--no-overwrite'], false),
      (['--overwrite', '--no-overwrite'], false),
    ]) {
      test('ProGuard sends overwrite only when enabled: $flags', () async {
        final result = await runCli(
          [...invocations['proguard']!, ...flags],
          response: 'success',
          environment: {'CLI_TEST_SERVER': 'http://127.0.0.1:${server.port}'},
        );
        expect(
          result.exitCode,
          0,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(bodies.single, contains('name="Version"\r\n\r\n1.2.3'));
        expect(
          bodies.single.contains('name="Overwrite"\r\n\r\ntrue'),
          overwrite,
        );
      });
    }
  });

  Future<ProcessResult> runBounded(
    List<String> args, {
    HttpServer? server,
    String? scenario,
  }) async {
    final child = await Process.start(
      controlledCliBinary,
      args,
      workingDirectory: tempDir.path,
      environment: {
        'CLI_TEST_RESPONSE': ?scenario,
        if (server != null)
          'CLI_TEST_SERVER': 'http://127.0.0.1:${server.port}',
      },
      includeParentEnvironment: false,
    );
    final output = child.stdout.transform(utf8.decoder).join();
    final errors = child.stderr.transform(utf8.decoder).join();
    try {
      final code = await child.exitCode.timeout(const Duration(seconds: 5));
      return ProcessResult(child.pid, code, await output, await errors);
    } finally {
      child.kill();
      await child.exitCode;
    }
  }

  group('E2E: natural process termination', () {
    test(
      'breakpad explains a connection closed during an early rejection',
      () async {
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(server.close);
        var requests = 0;
        server.listen((socket) async {
          requests++;
          await for (final _ in socket) {
            socket.write(
              'HTTP/1.1 413 Payload Too Large\r\nContent-Length: 0\r\nConnection: close\r\n\r\n',
            );
            await socket.flush();
            socket.destroy();
            break;
          }
        });
        final file = File(
          p.join(tempDir.path, 'app.sym'),
        ).openSync(mode: FileMode.write);
        file.truncateSync(16 * 1024 * 1024);
        file.closeSync();
        final result = await runCli(
          invocations['breakpad']!,
          response: 'success',
          environment: {'CLI_TEST_SERVER': 'http://127.0.0.1:${server.port}'},
        );
        expect(result.exitCode, 1);
        expect(requests, 1);
        expect(result.stdout, contains('too large'), reason: result.stdout);
      },
    );

    for (final (name, status) in [
      ('symbols list', 401),
      ('symbols delete', 404),
    ]) {
      test('$name releases the shared connection after HTTP $status', () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        var requests = 0;
        server.listen((request) async {
          await request.drain<void>();
          if (++requests == 1) {
            request.response.statusCode = status;
            request.response.write('denied');
          } else {
            request.response.write('[]');
          }
          await request.response.close();
        });
        final result = await runBounded(
          invocations[name]!,
          server: server,
          scenario: 'reuse-symbols',
        );
        expect(result.exitCode, 0, reason: result.stderr);
        expect(requests, 2, reason: result.stdout);
        expect(result.stdout, contains('Symbols results: false, true'));
      });
    }

    for (final scenario in ['stalled-upload', 'slow-upload']) {
      test('embedded dSYM $scenario preserves the shared client', () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        File(
          p.join(tempDir.path, 'dsym.zip'),
        ).writeAsBytesSync(Uint8List(8 * 65536));
        var uploads = 0;
        var complete = false;
        server.listen((request) async {
          if (request.method == 'GET') {
            request.response.write('available');
          } else {
            uploads++;
            try {
              await request.drain<void>();
              complete = true;
            } on IOException {
              return;
            }
            request.response.write('{"Status":"Success","Message":"Uploaded"}');
          }
          await request.response.close();
        });
        final result = await runBounded(
          invocations['dsym']!,
          server: server,
          scenario: scenario,
        );
        final output = '${result.stdout}\n${result.stderr}';
        expect(result.exitCode, 0, reason: output);
        expect(uploads, 1);
        expect(output, contains('Shared client: available'));
        final stalled = scenario == 'stalled-upload';
        expect(
          output,
          contains('Upload returned: ${!stalled}'),
          reason: output,
        );
        if (stalled) expect(output, contains('timed out'));
        expect(complete, !stalled, reason: output);
      });
    }

    for (final (name, stall) in [
      ('deployments', 'headers'),
      ('proguard', 'body'),
    ]) {
      test('$name times out on stalled $stall without retrying', () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        var requests = 0;
        server.listen((request) async {
          requests++;
          await request.drain<void>();
          if (stall == 'body') {
            request.response.write('tr');
            await request.response.flush();
          }
        });
        final result = await runBounded(invocations[name]!, server: server);
        expect(requests, 1);
        expect(
          result.exitCode,
          1,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, contains('timed out'));
        expect(result.stdout, isNot(contains('Success')));
      });
    }

    for (final (scenario, expectedCode) in [
      ('success', 0),
      ('rejected', 1),
      ('malformed', 1),
      ('usage', 2),
    ]) {
      test('$scenario exits without waiting for HTTP keep-alive', () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        var requests = 0;
        server.listen((request) async {
          requests++;
          await request.drain<void>();
          request.response.statusCode = scenario == 'rejected' ? 401 : 201;
          request.response.write(
            scenario == 'malformed'
                ? 'not JSON'
                : '{"identifier":"loopback-deployment","version":"1.2.3",'
                      '"applicationIdentifier":"test-app"}',
          );
          await request.response.close();
        });
        final result = await runBounded(
          invocations['deployments']!
              .where(
                (arg) => scenario != 'usage' || !arg.startsWith('--token='),
              )
              .toList(),
          server: server,
        );
        expect(
          result.exitCode,
          expectedCode,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(requests, scenario == 'usage' ? 0 : 1);
        if (scenario == 'success') {
          expect(result.stdout, contains('loopback-deployment'));
        }
      });
    }
  });

  group('E2E: configuration error boundaries', () {
    for (final name in ['proguard', 'dsym', 'breakpad']) {
      final args = invocations[name]!.where(
        (arg) => !arg.startsWith('--token='),
      );
      for (final source in ['environment', 'file']) {
        test('$name uses the personal access token from $source', () async {
          File(
            p.join(tempDir.path, '.env'),
          ).writeAsStringSync('RAYGUN_TOKEN=file-token\n');
          final result = await runCli(
            ['-v', ...args],
            response: 'success',
            environment: {
              if (source == 'environment') 'RAYGUN_TOKEN': 'environment-token',
              'CLI_TEST_EXPECT_TOKEN': '$source-token',
            },
          );
          final output = '${result.stdout}\n${result.stderr}';
          expect(result.exitCode, 0, reason: output);
          expect(output, contains('TEST REQUEST: POST'));
          expect(output, isNot(contains('$source-token')));
        });
      }

      test(
        '$name rejects the old token option even with a configured PAT',
        () async {
          final result = await runCli(
            ['-v', ...args, '--external-access-token=old-secret'],
            response: 'success',
            environment: {'RAYGUN_TOKEN': 'new-secret'},
          );
          final output = '${result.stdout}\n${result.stderr}';
          expect(result.exitCode, 2, reason: output);
          expect(output, contains('--token'));
          expect(output, contains('cr.symbols:write'));
          expect(output, isNot(contains('secret')));
          expect(output, isNot(contains('TEST REQUEST:')));
        },
      );

      test('$name rejects an app ID that changes the upload target', () async {
        final result = await runCli([
          ...invocations[name]!.where((arg) => !arg.startsWith('--app-id=')),
          '--app-id=other?overwrite=true',
        ], response: 'success');
        expect(result.exitCode, 2, reason: result.stdout);
        expect(result.stdout, contains('app-id'));
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
      });
    }

    for (final explicit in [false, true]) {
      test('invalid UTF-8 config exits 2 (explicit=$explicit)', () async {
        File(p.join(tempDir.path, '.env')).writeAsBytesSync([0xff]);
        final result = await runCli([
          if (explicit) '--config-file=.env',
          ...invocations['symbols list']!,
        ], response: 'success');
        expect(
          result.exitCode,
          2,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, contains('Error:'));
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
      });
    }

    for (final args in [
      ['--help'],
      ['--version'],
      ['sourcemap', 'bulk-upload', '--help'],
    ]) {
      test('$args skips invalid UTF-8 config', () async {
        File(p.join(tempDir.path, '.env')).writeAsBytesSync([0xff]);
        final result = await runCli([
          '--config-file=.env',
          ...args,
        ], response: 'success');
        expect(
          result.exitCode,
          0,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, isNot(contains('Error:')));
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
      });
    }

    for (final source in ['environment', 'file']) {
      test(
        'blank credentials fall through to $source, then rejection exits 1',
        () async {
          File(p.join(tempDir.path, '.env')).writeAsStringSync(
            'RAYGUN_TOKEN=file-token\nRAYGUN_API_KEY=file-key\n',
          );
          final result = await runCli(
            ['deployments', '--version=1.2.3', '--token= \t', '--api-key= \t'],
            response: '401',
            environment: {
              'RAYGUN_TOKEN': source == 'environment' ? 'env-token' : ' \t',
              'RAYGUN_API_KEY': source == 'environment' ? 'env-key' : ' \t',
              'CLI_TEST_EXPECT_TOKEN': source == 'file'
                  ? 'file-token'
                  : 'env-token',
              'CLI_TEST_EXPECT_KEY': source == 'file' ? 'file-key' : 'env-key',
            },
          );
          expect(
            result.exitCode,
            1,
            reason: '${result.stdout}\n${result.stderr}',
          );
          expect(result.stdout, contains('TEST REQUEST:'));
          expect(result.stdout, contains('401'));
          expect(result.stdout, isNot(contains('Usage: raygun-cli')));
        },
      );
    }
  });

  group('E2E: validation before requests', () {
    for (final (name, option) in [
      ('symbols upload', '--id=other'),
      ('symbols list', '--id=other'),
      for (final name in ['symbols delete', 'symbols list']) ...[
        (name, '--path=app.symbols'),
        (name, '--version=1.2.3'),
      ],
      ('sourcemap', '--src=app.js'),
      ('sourcemap', '--base-uri=https://other.example.com/'),
      ('flutter sourcemap', '-s'),
      ('flutter sourcemap', '--uri=https://other.example.com/app.js'),
    ]) {
      test('$name rejects incompatible $option', () async {
        final result = await runCli([
          ...invocations[name]!,
          option,
          if (option == '-s') 'app.js',
        ], response: 'success');
        expect(
          result.exitCode,
          2,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
      });
    }

    for (final (filename, name) in [
      ('.env', 'symbols list'),
      ('mapping.txt', 'proguard'),
      ('app.sym', 'breakpad'),
    ]) {
      test(
        'rejects a named pipe at $filename without waiting for a writer',
        () async {
          final file = File(p.join(tempDir.path, filename));
          if (file.existsSync()) file.deleteSync();
          final pipe = await Process.run('mkfifo', [file.path]);
          expect(pipe.exitCode, 0, reason: '${pipe.stderr}');
          final result = await runBounded(invocations[name]!);
          expect(
            result.exitCode,
            2,
            reason: '${result.stdout}\n${result.stderr}',
          );
          expect(result.stdout, isNot(contains('TEST REQUEST:')));
        },
        skip: Platform.isWindows,
      );
    }

    test('accepts a symbolic link to a regular upload file', () async {
      final path = p.join(tempDir.path, 'mapping.txt');
      File(path).renameSync('$path.real');
      Link(path).createSync('$path.real');
      final result = await runCli(
        invocations['proguard']!,
        response: 'success',
      );
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
      expect(result.stdout, contains('TEST REQUEST: POST'));
    }, skip: Platform.isWindows);

    for (final args in [
      ['symbols', 'delete', '--id', '--token=CANARY', '--app-id=test'],
      ['symbols', 'delete', '--id', '--help', '--app-id=test'],
      [
        'symbols',
        'upload',
        '--app-id=test',
        '--version=1',
        '--path',
        '--token=CANARY',
      ],
      ['deployments', '--version', '--token=CANARY', '--api-key=test'],
      [
        'deployments',
        '--scm-type',
        '--token=CANARY',
        '--version=1',
        '--api-key=test',
      ],
      [
        'sourcemap',
        '--app-id=test',
        '--uri=https://example.com/a',
        '-i',
        '--token=CANARY',
      ],
      ['--config-file', '--token=CANARY', 'symbols', 'list', '--app-id=test'],
    ]) {
      test(
        'rejects a missing value without consuming the next option: $args',
        () async {
          final result = await runCli(
            args,
            response: 'success',
            environment: {'RAYGUN_TOKEN': 'fallback'},
          );
          final output = '${result.stdout}\n${result.stderr}';
          expect(output, isNot(contains('CANARY')));
          expect(result.exitCode, 2, reason: output);
          expect(output, isNot(contains('TEST REQUEST:')));
        },
      );
    }

    test('allows explicit option-like text and separate values', () async {
      final result = await runCli([
        'deployments',
        '--version',
        '1.2.3',
        '--token',
        'test-token',
        '--api-key=test',
        '--comment=--help',
      ], response: 'success');
      expect(result.exitCode, 0, reason: result.stdout);
      expect(result.stdout, contains('TEST REQUEST: POST'));
    });

    for (final option in [
      '--id=..',
      '--id=../abc',
      '--id=abc/def',
      r'--id=abc\def',
      '--id=%2e%2e',
      '--id=abc%2Fdef',
      '--id=abc?x',
      '--id=abc#x',
      '--app-id=../other',
    ]) {
      test('rejects unsafe symbols delete target $option', () async {
        final result = await runCli([
          ...invocations['symbols delete']!,
          option,
        ], response: 'success');
        expect(result.exitCode, 2, reason: result.stdout);
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
      });
    }

    for (final (description, args) in [
      (
        'separated token',
        ['symbols', 'list', '--app-id=abc', '--token=', 'CANARY'],
      ),
      (
        'token after --',
        [...invocations['symbols list']!, '--', '--token=CANARY'],
      ),
      (
        'API key after --',
        [...invocations['deployments']!, '--', '--api-key=CANARY'],
      ),
    ]) {
      test('rejects $description without echoing the credential', () async {
        final result = await runCli(args, response: 'success');
        expect(result.exitCode, 2);
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
        expect(result.stdout, isNot(contains('CANARY')));
        expect(result.stderr, isNot(contains('CANARY')));
      });
    }

    for (final entry in invocations.entries) {
      for (final option in entry.value.where((arg) => arg.startsWith('--'))) {
        if (option.startsWith('--platform=')) continue;
        final name = option.split('=').first;
        for (final replacement in [null, '$name=', '$name= \t']) {
          test(
            '${entry.key} rejects ${replacement ?? 'missing $name'}',
            () async {
              final args = [...entry.value]..remove(option);
              if (replacement != null) args.add(replacement);
              final result = await runCli(args, response: 'success');
              expect(
                result.exitCode,
                2,
                reason: '${result.stdout}\n${result.stderr}',
              );
              expect(result.stdout, contains('Error:'));
              expect(result.stdout, contains(name.substring(2)));
              expect(result.stdout, isNot(contains('TEST REQUEST:')));
            },
          );
        }
      }

      test('${entry.key} rejects unexpected positional arguments', () async {
        final result = await runCli([
          ...entry.value,
          'extra',
        ], response: 'success');
        expect(
          result.exitCode,
          2,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, contains('Unexpected positional arguments'));
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
      });

      final fileOption = entry.value.where(
        (arg) => arg.startsWith('--path=') || arg.startsWith('--input-map='),
      );
      if (fileOption.isNotEmpty || entry.key == 'flutter sourcemap') {
        test('${entry.key} rejects a missing input file', () async {
          final path = entry.key == 'flutter sourcemap'
              ? 'build/web/main.dart.js.map'
              : fileOption.single.split('=').last;
          File(p.join(tempDir.path, path)).deleteSync();
          final result = await runCli(entry.value, response: 'success');
          expect(
            result.exitCode,
            2,
            reason: '${result.stdout}\n${result.stderr}',
          );
          expect(result.stdout, contains('File not found'));
          expect(result.stdout, isNot(contains('TEST REQUEST:')));
        });
      }
    }

    for (final (filename, args) in [
      ('app.js.map', invocations['sourcemap']!),
      ('urlmap.json', invocations['bulk sourcemap']!),
    ]) {
      test('rejects a directory in place of $filename', () async {
        final path = p.join(tempDir.path, filename);
        File(path).deleteSync();
        Directory(path).createSync();
        final result = await runCli(args, response: 'success');
        expect(
          result.exitCode,
          2,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
      });
    }

    test(
      'rejects a missing symbols subcommand before sending a request',
      () async {
        final result = await runCli([
          'symbols',
          '--app-id=test-app',
          '--token=test-token',
        ], response: 'success');
        expect(
          result.exitCode,
          2,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, contains('Specify a symbols subcommand'));
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
      },
    );

    test('rejects single-file options combined with bulk-upload', () async {
      final result = await runCli([
        ...invocations['bulk sourcemap']!,
        '--platform=flutter',
      ], response: 'success');
      expect(result.exitCode, 2, reason: '${result.stdout}\n${result.stderr}');
      expect(result.stdout, contains('cannot be used with bulk-upload'));
      expect(result.stdout, isNot(contains('TEST REQUEST:')));
    });

    for (final (filename, args) in [
      ('app.js.map', invocations['sourcemap']!),
      ('sources.zip', invocations['bulk sourcemap']!),
      ('urlmap.json', invocations['bulk sourcemap']!),
      ('.env', invocations['symbols list']!),
      (
        'explicit.env',
        ['--config-file=explicit.env', ...invocations['symbols list']!],
      ),
    ]) {
      test('rejects unreadable $filename with exit 2', () async {
        final file = File(p.join(tempDir.path, filename));
        if (!file.existsSync()) file.writeAsStringSync('RAYGUN_APP_ID=test');
        final permissions = await Process.run('chmod', ['000', file.path]);
        expect(permissions.exitCode, 0, reason: '${permissions.stderr}');
        try {
          try {
            file.openSync().closeSync();
            markTestSkipped('This user can read files without read permission');
            return;
          } on FileSystemException {
            // The CLI must classify the same access failure as invalid input.
          }
          final result = await runCli(args, response: 'success');
          expect(
            result.exitCode,
            2,
            reason: '${result.stdout}\n${result.stderr}',
          );
          expect(result.stdout, contains('Cannot read input file'));
          expect(result.stdout, isNot(contains('TEST REQUEST:')));
        } finally {
          final restored = await Process.run('chmod', ['600', file.path]);
          expect(restored.exitCode, 0, reason: '${restored.stderr}');
        }
      }, skip: Platform.isWindows ? 'Requires POSIX file permissions' : false);
    }

    test('invalid UTF-8 URL map exits 2 without sending a request', () async {
      File(p.join(tempDir.path, 'urlmap.json')).writeAsBytesSync([0xff]);
      final result = await runCli(
        invocations['bulk sourcemap']!,
        response: 'success',
      );
      expect(result.exitCode, 2, reason: '${result.stdout}\n${result.stderr}');
      expect(result.stdout, contains('Error:'));
      expect(result.stdout, isNot(contains('TEST REQUEST:')));
    });

    for (final (name, value, diagnostic) in [
      ('non-finite number', '1e400', 'cannot be encoded as JSON'),
      (
        'excessive nesting',
        '${'[' * 20000}0${']' * 20000}',
        'nesting is too deep',
      ),
    ]) {
      test('URL map with $name exits 2 before sending a request', () async {
        File(p.join(tempDir.path, 'urlmap.json')).writeAsStringSync(
          '[{"filename":"app.js.map","url":"https://example.com/app.js.map",'
          '"extra":$value},'
          '{"filename":"app.js","url":"https://example.com/app.js"}]',
        );
        final result = await runCli(
          invocations['bulk sourcemap']!,
          response: 'success',
        );
        expect(
          result.exitCode,
          2,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, contains(diagnostic));
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
      });
    }

    test('serializable extra URL-map fields remain accepted', () async {
      File(p.join(tempDir.path, 'urlmap.json')).writeAsStringSync(
        '[{"filename":"app.js.map","url":"https://example.com/app.js.map",'
        '"extra":{"finite":1e308,"nested":[[0]]}},'
        '{"filename":"app.js","url":"https://example.com/app.js"}]',
      );
      final result = await runCli(
        invocations['bulk sourcemap']!,
        response: 'success',
      );
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
      expect(result.stdout, contains('TEST REQUEST:'));
      expect(result.stdout, contains('Uploaded: 2; failed: 0'));
    });

    test('rejects a macOS ZIP symlink before upload', () async {
      final archive = Archive()
        ..add(ArchiveFile.symlink('app.js', 'other.js'))
        ..add(ArchiveFile.string('app.js.map', '{}'));
      final bytes = ZipEncoder().encodeBytes(archive);
      // The last six bytes contain the central directory offset and empty comment length.
      final directory = ByteData.sublistView(
        bytes,
      ).getUint32(bytes.length - 6, Endian.little);
      expect(bytes[directory + 5], 3);
      bytes[directory + 5] = 19; // macOS creator, same POSIX mode bits.
      File(p.join(tempDir.path, 'sources.zip')).writeAsBytesSync(bytes);
      final result = await runCli(
        invocations['bulk sourcemap']!,
        response: 'success',
      );
      expect(result.exitCode, 2, reason: '${result.stdout}\n${result.stderr}');
      expect(result.stdout, contains('symbolic links'));
      expect(result.stdout, isNot(contains('TEST REQUEST:')));
    });

    test('rejects truncated ZIP64 metadata with exit 2', () async {
      File(p.join(tempDir.path, 'sources.zip')).writeAsBytesSync(
        base64Decode(
          'UEsDBBQAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAYS5qc1BLAQIUABQAAAAAAAAA'
          'AAAAAAAAAAAAAP////8EAAQAAAAAAAAAAAAAAAAAAABhLmpzAQAIAFBLBQYAAAAA'
          'AQABADYAAAAiAAAAAAA=',
        ),
      );
      File(p.join(tempDir.path, 'urlmap.json')).writeAsStringSync(
        jsonEncode([
          {'filename': 'a.js', 'url': 'https://example.com/a.js'},
        ]),
      );
      final result = await runCli(
        invocations['bulk sourcemap']!,
        response: 'success',
      );
      expect(result.exitCode, 2, reason: '${result.stdout}\n${result.stderr}');
      expect(result.stdout, contains('ZIP'));
      expect(result.stdout, isNot(contains('TEST REQUEST:')));
    });

    for (final (filename, content, diagnostic) in [
      ('sources.zip', 'not a zip', 'ZIP is invalid'),
      ('urlmap.json', 'not JSON', 'Invalid bulk upload input'),
      ('urlmap.json', '[]', 'nonempty JSON array'),
    ]) {
      test('rejects malformed $filename ($content) with exit 2', () async {
        File(p.join(tempDir.path, filename)).writeAsStringSync(content);
        final result = await runCli(
          invocations['bulk sourcemap']!,
          response: 'success',
        );
        expect(
          result.exitCode,
          2,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, contains(diagnostic));
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
      });
    }

    for (final uri in [
      'https://<host>/app.js',
      'https://bad host/app.js',
      'https://example.com:99999/app.js',
      'https://example.com/%zz',
      'app:///app.js',
    ]) {
      test('bulk rejects invalid HTTP(S) URL $uri before upload', () async {
        File(p.join(tempDir.path, 'urlmap.json')).writeAsStringSync(
          jsonEncode([
            {'filename': 'app.js.map', 'url': 'https://example.com/app.js.map'},
            {'filename': 'app.js', 'url': uri},
          ]),
        );
        final result = await runCli(
          invocations['bulk sourcemap']!,
          response: 'success',
        );
        expect(result.exitCode, 2, reason: result.stdout);
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
      });
    }

    for (final uri in [
      'https://<host>/app.js',
      r'https://${HOST}/app.js',
      'https://foo|bar/app.js',
      'https://%20/app.js',
      'https://example%2Fcom/app.js',
      'https://%3Chost%3E/app.js',
      'https://%2Dhost.example/app.js',
      'https://bad-.example/app.js',
      'https://127.0.0.256/app.js',
      'https://example.com:/app.js',
      'https://example.com:+443/app.js',
      'https://[::1]:0x1bb/app.js',
      'https://',
      'ftp://example.com/app.js',
      'file:relative.js',
      'app:relative.js',
      'https:///app.js',
      'https://example.com:99999/app.js',
      'https://example.com/%zz',
      'https://bad host/app.js',
    ]) {
      test(
        'rejects invalid public URL $uri before sending a request',
        () async {
          final result = await runCli(
            invocations['sourcemap']!
                .map((arg) => arg.startsWith('--uri=') ? '--uri=$uri' : arg)
                .toList(),
            response: 'success',
          );
          expect(
            result.exitCode,
            2,
            reason: '${result.stdout}\n${result.stderr}',
          );
          expect(result.stdout, contains('full HTTP(S) URL'));
          expect(result.stdout, isNot(contains('TEST REQUEST:')));
        },
      );
    }

    for (final base in ['https://', 'https://<host>/']) {
      test(
        'Flutter rejects invalid base URI $base before sending a request',
        () async {
          final result = await runCli([
            'sourcemap',
            '--platform=flutter',
            '--app-id=test-app',
            '--token=test-token',
            '--base-uri=$base',
          ], response: 'success');
          expect(
            result.exitCode,
            2,
            reason: '${result.stdout}\n${result.stderr}',
          );
          expect(result.stdout, isNot(contains('TEST REQUEST:')));
        },
      );
    }

    for (final host in [
      'localhost:8080',
      '127.0.0.1',
      '[::1]:8080',
      '[2001:db8::1]',
      'cdn-1.example.',
      'bücher.example',
    ]) {
      test('accepts valid sourcemap host $host with escaped path', () async {
        final result = await runCli([
          ...invocations['sourcemap']!,
          '--uri=https://$host/a%20b.js',
        ], response: 'success');
        expect(result.exitCode, 0, reason: result.stdout);
      });
    }

    test('accepts equivalent URI spelling in a sourcemap confirmation', () async {
      final result = await runCli(
        invocations['sourcemap']!,
        response: 'success',
        environment: {
          'CLI_TEST_BODY':
              '{"fileName":"app.js.map","uri":"https://EXAMPLE.com:443/app.js"}',
        },
      );
      expect(result.exitCode, 0, reason: result.stdout);
    });

    test('Flutter accepts an explicit HTTP URI and custom input map', () async {
      File(p.join(tempDir.path, 'build/web/main.dart.js.map')).deleteSync();
      final result = await runCli([
        'sourcemap',
        '--platform=flutter',
        '--app-id=test-app',
        '--token=test-token',
        '--uri=http://example.com/custom.js',
        '--input-map=app.js.map',
      ], response: 'success');
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
      expect(result.stdout, contains('TEST REQUEST:'));
    });

    for (final name in ['sourcemap', 'flutter sourcemap']) {
      test('$name rejects a relative public URL with exit 2', () async {
        final args = invocations[name]!
            .map(
              (arg) => arg.startsWith('--uri=') || arg.startsWith('--base-uri=')
                  ? '${arg.split('=').first}=/relative/'
                  : arg,
            )
            .toList();
        final result = await runCli(args, response: 'success');
        expect(
          result.exitCode,
          2,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, contains('full HTTP(S) URL'));
        expect(result.stdout, isNot(contains('TEST REQUEST:')));
      });
    }

    for (final name in ['symbols', 'deployments', 'proguard', 'dsym']) {
      test('$name help skips a missing explicit config file', () async {
        final result = await runCli([
          '--config-file=missing.env',
          name,
          '--help',
        ]);
        expect(
          result.exitCode,
          0,
          reason: '${result.stdout}\n${result.stderr}',
        );
        expect(result.stdout, contains('Usage: raygun-cli $name'));
        expect(result.stdout, isNot(contains('Error:')));
      });
    }
  });
}
