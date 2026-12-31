import 'dart:io';

import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:path/path.dart' as p;
import 'package:raygun_cli/src/config_file.dart';
import 'package:raygun_cli/src/core/command_input.dart';
import 'package:raygun_cli/src/environment.dart';
import 'package:raygun_cli/src/sourcemap/sourcemap_api.dart';
import 'package:raygun_cli/src/sourcemap/sourcemap_command.dart';
import 'package:test/test.dart';

import 'sourcemap_command_test.mocks.dart';

@GenerateMocks([SourcemapApi])
void main() {
  group('SourcemapCommand', () {
    late MockSourcemapApi mockApi;
    late SourcemapCommand command;
    late Directory fixtureDirectory;
    late File testFile;

    setUp(() {
      mockApi = MockSourcemapApi();
      command = SourcemapCommand(api: mockApi);
      fixtureDirectory = Directory.systemTemp.createTempSync(
        'sourcemap_command_',
      );
      testFile = File(p.join(fixtureDirectory.path, 'test_sourcemap.js.map'));
      testFile.writeAsStringSync('{"version": 3, "sources": ["test.js"]}');
    });

    tearDown(() {
      fixtureDirectory.deleteSync(recursive: true);
    });

    group('run', () {
      test('handles single file upload (platform null)', () async {
        when(
          mockApi.uploadSourcemap(
            appId: anyNamed('appId'),
            token: anyNamed('token'),
            path: anyNamed('path'),
            uri: anyNamed('uri'),
          ),
        ).thenAnswer((_) async => true);

        final parser = command.buildParser();

        // "platform" is not specified, so it defaults to "single-file" upload
        // "input-map" is required for single file upload
        final results = parser.parse([
          '--app-id=test-app-id',
          '--token=test-token',
          '--uri=http://test.com/app.js',
          '--input-map=${testFile.path}',
        ]);

        final result = await command.run(command: results, verbose: false);

        expect(result, true);
        verify(
          mockApi.uploadSourcemap(
            appId: 'test-app-id',
            token: 'test-token',
            path: testFile.path,
            uri: 'http://test.com/app.js',
          ),
        ).called(1);
      });

      test('handles flutter platform upload', () async {
        when(
          mockApi.uploadSourcemap(
            appId: anyNamed('appId'),
            token: anyNamed('token'),
            path: anyNamed('path'),
            uri: anyNamed('uri'),
          ),
        ).thenAnswer((_) async => true);

        final parser = command.buildParser();

        // path is optional for flutter,
        // so we use default 'build/web/main.dart.js.map'
        final results = parser.parse([
          '--platform=flutter',
          '--app-id=test-app-id',
          '--token=test-token',
          '--base-uri=http://test.com/',
        ]);

        final result = await command.run(command: results, verbose: false);

        expect(result, true);
        verify(
          mockApi.uploadSourcemap(
            appId: 'test-app-id',
            token: 'test-token',
            path: 'build/web/main.dart.js.map',
            uri: 'http://test.com/main.dart.js',
          ),
        ).called(1);
      });

      for (final (options, expectedUri) in [
        for (final base in ['https://example.com/', 'https://example.com'])
          (
            ['--platform=flutter', '--base-uri=$base'],
            'https://example.com/main.dart.js',
          ),
        (
          [
            '--platform=flutter',
            '--base-uri=https://example.com:8443/web/app?v=2',
          ],
          'https://example.com:8443/web/app/main.dart.js?v=2',
        ),
        for (final uri in [
          'app://localhost/app.js',
          'file:///app/main.js',
          'app:///app.js',
          'app:/app.js',
          'webpack:///src/index.js',
          'https://example.com:65535/a%20b.js',
        ])
          (['--uri=$uri'], uri),
        (
          ['--platform=flutter', '--base-uri=app:///web'],
          'app:///web/main.dart.js',
        ),
        (
          ['--platform=flutter', '--uri=capacitor://localhost/app.js'],
          'capacitor://localhost/app.js',
        ),
      ]) {
        test('forwards the correct sourcemap URI for $options', () async {
          when(
            mockApi.uploadSourcemap(
              appId: 'test-app-id',
              token: 'test-token',
              path: testFile.path,
              uri: anyNamed('uri'),
            ),
          ).thenAnswer((_) async => true);
          final results = command.buildParser().parse([
            '--app-id=test-app-id',
            '--token=test-token',
            '--input-map=${testFile.path}',
            ...options,
          ]);

          expect(await command.execute(results, false), isTrue);
          final sent = verify(
            mockApi.uploadSourcemap(
              appId: 'test-app-id',
              token: 'test-token',
              path: testFile.path,
              uri: captureAnyNamed('uri'),
            ),
          );
          expect(sent.captured, [expectedUri]);
        });
      }

      test('handles node platform (returns false - not implemented)', () async {
        final parser = command.buildParser();
        final results = parser.parse([
          '--platform=node',
          '--app-id=test-app-id',
          '--token=test-token',
          '--base-uri=http://test.com/',
        ]);

        final result = await command.run(command: results, verbose: false);

        // The "node" platform is not implemented, so it should return false
        expect(result, false);
        verifyNever(
          mockApi.uploadSourcemap(
            appId: anyNamed('appId'),
            token: anyNamed('token'),
            path: anyNamed('path'),
            uri: anyNamed('uri'),
          ),
        );
      });

      test('rejects an unsupported platform', () async {
        final parser = command.buildParser();
        final results = parser.parse([
          '--platform=unsupported',
          '--app-id=test-app-id',
          '--token=test-token',
        ]);

        await expectLater(
          command.run(command: results, verbose: false),
          throwsA(isA<UsageException>()),
        );
      });

      test('returns true when help is parsed', () async {
        final parser = command.buildParser();
        final results = parser.parse(['--help']);

        final result = await command.run(command: results, verbose: false);

        expect(result, true);
      });
    });

    group('bulk-upload', () {
      late Directory directory;

      setUp(() {
        directory = Directory.systemTemp.createTempSync('sourcemap_command_');
        Environment.setInstance(
          Environment(
            raygunAppId: 'env-app',
            raygunToken: 'env-token',
            raygunApiKey: null,
          ),
        );
        ConfigFile.setInstance(ConfigFile.empty());
      });

      tearDown(() {
        directory.deleteSync(recursive: true);
        ConfigFile.resetForTest();
      });

      for (final success in [true, false]) {
        test(
          'accepts credentials after subcommand and returns $success',
          () async {
            when(
              mockApi.uploadBulkSourcemaps(
                appId: 'cli-app',
                token: 'cli-token',
                path: 'sources.zip',
                urlMapPath: 'urlmap.json',
              ),
            ).thenAnswer((_) async => success);
            final results = command.buildParser().parse([
              'bulk-upload',
              '--path=sources.zip',
              '--url-map=urlmap.json',
              '--app-id=cli-app',
              '--token=cli-token',
            ]);
            expect(
              await command.run(command: results, verbose: false),
              success,
            );
          },
        );
      }

      test('accepts credentials before subcommand', () async {
        when(
          mockApi.uploadBulkSourcemaps(
            appId: 'cli-app',
            token: 'cli-token',
            path: 'sources.zip',
            urlMapPath: 'urlmap.json',
          ),
        ).thenAnswer((_) async => true);
        final results = command.buildParser().parse([
          '--app-id=cli-app',
          '--token=cli-token',
          'bulk-upload',
          '--path=sources.zip',
          '--url-map=urlmap.json',
        ]);
        expect(await command.run(command: results, verbose: false), isTrue);
      });

      test('resolves credentials from environment and .env', () async {
        when(
          mockApi.uploadBulkSourcemaps(
            appId: 'env-app',
            token: 'env-token',
            path: 'sources.zip',
            urlMapPath: 'urlmap.json',
          ),
        ).thenAnswer((_) async => true);
        final results = command.buildParser().parse([
          'bulk-upload',
          '--path=sources.zip',
          '--url-map=urlmap.json',
        ]);
        expect(await command.run(command: results, verbose: false), isTrue);

        Environment.setInstance(
          Environment(raygunAppId: null, raygunToken: null, raygunApiKey: null),
        );
        File(p.join(directory.path, '.env')).writeAsStringSync(
          'RAYGUN_APP_ID=file-app\nRAYGUN_TOKEN=file-token\n',
        );
        ConfigFile.setInstance(
          ConfigFile.load(startDir: directory.path, stopDir: directory.path),
        );
        when(
          mockApi.uploadBulkSourcemaps(
            appId: 'file-app',
            token: 'file-token',
            path: 'sources.zip',
            urlMapPath: 'urlmap.json',
          ),
        ).thenAnswer((_) async => true);
        expect(await command.run(command: results, verbose: false), isTrue);
      });

      for (final args in [
        <String>[],
        ['--path=sources.zip'],
        ['--url-map=urlmap.json'],
        ['--path=', '--url-map=urlmap.json'],
        ['--path=sources.zip', '--url-map= '],
      ]) {
        test('rejects missing or blank bulk arguments $args', () async {
          final results = command.buildParser().parse(['bulk-upload', ...args]);
          await expectLater(
            command.run(command: results, verbose: false),
            throwsA(isA<UsageException>()),
          );
          verifyZeroInteractions(mockApi);
        });
      }

      for (final args in [
        ['second.zip'],
        ['dry-run'],
        ['--', '--dry-run'],
      ]) {
        test('rejects unexpected positional arguments $args', () async {
          when(
            mockApi.uploadBulkSourcemaps(
              appId: 'cli-app',
              token: 'cli-token',
              path: 'sources.zip',
              urlMapPath: 'urlmap.json',
            ),
          ).thenAnswer((_) async => true);
          final results = command.buildParser().parse([
            'bulk-upload',
            '--path=sources.zip',
            '--url-map=urlmap.json',
            '--app-id=cli-app',
            '--token=cli-token',
            ...args,
          ]);
          await expectLater(
            command.run(command: results, verbose: false),
            throwsA(isA<UsageException>()),
          );
          verifyZeroInteractions(mockApi);
        });
      }

      for (final option in [
        'platform',
        'uri',
        'base-uri',
        'input-map',
        'src',
      ]) {
        test('rejects --$option rather than ignoring it', () async {
          final results = command.buildParser().parse([
            'bulk-upload',
            '--path=sources.zip',
            '--url-map=urlmap.json',
            '--$option=value',
          ]);
          await expectLater(
            command.run(command: results, verbose: false),
            throwsA(isA<UsageException>()),
          );
          verifyZeroInteractions(mockApi);
        });
      }

      test('CLI help exits 0 without credentials or input files', () async {
        final result = await Process.run(
          Platform.resolvedExecutable,
          [
            'run',
            p.absolute('bin/raygun_cli.dart'),
            'sourcemap',
            'bulk-upload',
            '--help',
          ],
          workingDirectory: directory.path,
          environment: {},
          includeParentEnvironment: false,
        );
        expect(result.exitCode, 0);
        expect(result.stdout, contains('sourcemap bulk-upload'));
        expect(result.stdout, contains('--url-map'));
        expect(result.stdout, contains('cr.source-maps:write'));
      });

      test('CLI missing arguments exits 2', () async {
        final result = await Process.run(
          Platform.resolvedExecutable,
          [
            'run',
            p.absolute('bin/raygun_cli.dart'),
            'sourcemap',
            'bulk-upload',
          ],
          workingDirectory: directory.path,
          environment: {},
          includeParentEnvironment: false,
        );
        expect(result.exitCode, 2);
        expect(result.stdout, contains('requires --path and --url-map'));
      });
    });
  });
}
