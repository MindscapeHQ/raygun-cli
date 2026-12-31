import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:raygun_cli/src/config_file.dart';
import 'package:raygun_cli/src/core/command_input.dart';
import 'package:raygun_cli/src/dsym/dsym_api.dart';
import 'package:raygun_cli/src/dsym/dsym.dart';
import 'package:raygun_cli/src/dsym/dsym_command.dart';
import 'package:raygun_cli/src/environment.dart';
import 'package:test/test.dart';

import 'dsym_command_test.mocks.dart';

@GenerateMocks([DsymApi])
void main() {
  group('Dsym', () {
    late MockDsymApi mockApi;
    late DsymCommand command;
    late Dsym dsym;

    setUp(() {
      mockApi = MockDsymApi();
      command = DsymCommand(api: mockApi);
    });

    group('upload', () {
      test('upload calls uploadDsym with correct parameters', () async {
        when(
          mockApi.uploadDsym(
            appId: anyNamed('appId'),
            token: anyNamed('token'),
            path: anyNamed('path'),
          ),
        ).thenAnswer((_) async => true);

        final parser = command.buildParser();
        final results = parser.parse([
          '--app-id=test-app-id',
          '--token=test-token',
          '--path=test.zip',
        ]);

        dsym = Dsym(command: results, verbose: false, api: mockApi);

        final success = await dsym.upload();

        expect(success, true);
        verify(
          mockApi.uploadDsym(
            appId: 'test-app-id',
            token: 'test-token',
            path: 'test.zip',
          ),
        ).called(1);
      });

      test('upload rejects a missing path', () async {
        final parser = command.buildParser();
        final results = parser.parse([
          '--app-id=test-app-id',
          '--token=test-token',
        ]);

        dsym = Dsym(command: results, verbose: false, api: mockApi);

        await expectLater(dsym.upload(), throwsA(isA<UsageException>()));
        verifyNever(
          mockApi.uploadDsym(
            appId: anyNamed('appId'),
            token: anyNamed('token'),
            path: anyNamed('path'),
          ),
        );
      });

      test('upload rejects a missing personal access token', () async {
        Environment.setInstance(
          Environment(raygunAppId: null, raygunToken: null, raygunApiKey: null),
        );
        ConfigFile.setInstance(ConfigFile.empty());
        final parser = command.buildParser();
        final results = parser.parse([
          '--app-id=test-app-id',
          '--path=test.zip',
        ]);

        dsym = Dsym(command: results, verbose: false, api: mockApi);

        await expectLater(dsym.upload(), throwsA(isA<UsageException>()));
        verifyNever(
          mockApi.uploadDsym(
            appId: anyNamed('appId'),
            token: anyNamed('token'),
            path: anyNamed('path'),
          ),
        );
      });
    });
  });
}
