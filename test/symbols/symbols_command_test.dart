import 'package:args/args.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:raygun_cli/src/core/command_input.dart';
import 'package:raygun_cli/src/symbols/symbols_api.dart';
import 'package:raygun_cli/src/symbols/symbols_command.dart';
import 'package:test/test.dart';

import 'symbols_command_test.mocks.dart';

@GenerateMocks([SymbolsApi])
void main() {
  group('SymbolsCommand', () {
    late MockSymbolsApi mockApi;
    late SymbolsCommand command;

    setUp(() {
      mockApi = MockSymbolsApi();
      command = SymbolsCommand(api: mockApi);
    });

    test('execute rejects extra arguments before deleting symbols', () async {
      when(
        mockApi.deleteSymbols(appId: 'test', token: 'fake', id: 'one'),
      ).thenAnswer((_) async => true);
      final results = command.buildParser().parse([
        'delete',
        '--id=one',
        '--app-id=test',
        '--token=fake',
        'extra',
      ]);

      await expectLater(
        command.execute(results, false),
        throwsA(isA<UsageException>()),
      );
      verifyZeroInteractions(mockApi);
    });

    group('run', () {
      test(
        'rejects an overridden argument token in an explicit app ID',
        () async {
          final args = command.buildParser().parse([
            'list',
            '--token=previous',
          ]);
          await expectLater(
            command.run(command: args, appId: 'previous', token: 'current'),
            throwsA(isA<UsageException>()),
          );
          verifyZeroInteractions(mockApi);
        },
      );

      test(
        'upload command calls uploadSymbols with correct parameters',
        () async {
          when(
            mockApi.uploadSymbols(
              appId: anyNamed('appId'),
              token: anyNamed('token'),
              path: anyNamed('path'),
              version: anyNamed('version'),
            ),
          ).thenAnswer((_) async => true);

          final parser = ArgParser();
          parser.addCommand('upload');
          parser.addOption('path');
          parser.addOption('version');

          final results = parser.parse([
            'upload',
            '--path=test.txt',
            '--version=1.0.0',
          ]);

          final success = await command.run(
            command: results,
            appId: 'test-app-id',
            token: 'test-token',
          );

          expect(success, true);
          verify(
            mockApi.uploadSymbols(
              appId: 'test-app-id',
              token: 'test-token',
              path: 'test.txt',
              version: '1.0.0',
            ),
          ).called(1);
        },
      );

      test('upload command rejects a missing path', () async {
        final parser = ArgParser();
        parser.addCommand('upload');
        parser.addOption('path');
        parser.addOption('version');

        final results = parser.parse(['upload', '--version=1.0.0']);

        await expectLater(
          command.run(
            command: results,
            appId: 'test-app-id',
            token: 'test-token',
          ),
          throwsA(isA<UsageException>()),
        );
        verifyNever(
          mockApi.uploadSymbols(
            appId: anyNamed('appId'),
            token: anyNamed('token'),
            path: anyNamed('path'),
            version: anyNamed('version'),
          ),
        );
      });

      test('upload command rejects a missing version', () async {
        final parser = ArgParser();
        parser.addCommand('upload');
        parser.addOption('path');
        parser.addOption('version');

        final results = parser.parse(['upload', '--path=test.txt']);

        await expectLater(
          command.run(
            command: results,
            appId: 'test-app-id',
            token: 'test-token',
          ),
          throwsA(isA<UsageException>()),
        );
        verifyNever(
          mockApi.uploadSymbols(
            appId: anyNamed('appId'),
            token: anyNamed('token'),
            path: anyNamed('path'),
            version: anyNamed('version'),
          ),
        );
      });

      test('list command calls listSymbols with correct parameters', () async {
        when(
          mockApi.listSymbols(
            appId: anyNamed('appId'),
            token: anyNamed('token'),
          ),
        ).thenAnswer((_) async => true);

        final parser = ArgParser();
        parser.addCommand('list');

        final results = parser.parse(['list']);

        final success = await command.run(
          command: results,
          appId: 'test-app-id',
          token: 'test-token',
        );

        expect(success, true);
        verify(
          mockApi.listSymbols(appId: 'test-app-id', token: 'test-token'),
        ).called(1);
      });

      test(
        'delete command calls deleteSymbols with correct parameters',
        () async {
          when(
            mockApi.deleteSymbols(
              appId: anyNamed('appId'),
              token: anyNamed('token'),
              id: anyNamed('id'),
            ),
          ).thenAnswer((_) async => true);

          final parser = ArgParser();
          parser.addCommand('delete');
          parser.addOption('id');

          final results = parser.parse(['delete', '--id=symbol-id']);

          final success = await command.run(
            command: results,
            appId: 'test-app-id',
            token: 'test-token',
          );

          expect(success, true);
          verify(
            mockApi.deleteSymbols(
              appId: 'test-app-id',
              token: 'test-token',
              id: 'symbol-id',
            ),
          ).called(1);
        },
      );

      test('delete command rejects a missing id', () async {
        final parser = ArgParser();
        parser.addCommand('delete');
        parser.addOption('id');

        final results = parser.parse(['delete']);

        await expectLater(
          command.run(
            command: results,
            appId: 'test-app-id',
            token: 'test-token',
          ),
          throwsA(isA<UsageException>()),
        );
        verifyNever(
          mockApi.deleteSymbols(
            appId: anyNamed('appId'),
            token: anyNamed('token'),
            id: anyNamed('id'),
          ),
        );
      });

      test('rejects an unknown command', () async {
        final parser = ArgParser();
        parser.addCommand('unknown');

        final results = parser.parse(['unknown']);

        await expectLater(
          command.run(
            command: results,
            appId: 'test-app-id',
            token: 'test-token',
          ),
          throwsA(isA<UsageException>()),
        );
      });

      test('rejects a missing command', () async {
        final parser = ArgParser();

        final results = parser.parse([]);

        await expectLater(
          command.run(
            command: results,
            appId: 'test-app-id',
            token: 'test-token',
          ),
          throwsA(isA<UsageException>()),
        );
      });
    });
  });
}
