import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:raygun_cli/src/config_file.dart';
import 'package:raygun_cli/src/core/command_input.dart';
import 'package:raygun_cli/src/environment.dart';
import 'package:raygun_cli/src/proguard/proguard_api.dart';
import 'package:raygun_cli/src/proguard/proguard.dart';
import 'package:raygun_cli/src/proguard/proguard_command.dart';
import 'package:test/test.dart';

import 'proguard_command_test.mocks.dart';

@GenerateMocks([ProguardApi])
void main() {
  group('Proguard', () {
    late MockProguardApi mockApi;
    late ProguardCommand command;
    late Proguard proguard;

    setUp(() {
      mockApi = MockProguardApi();
      command = ProguardCommand(api: mockApi);
    });

    group('upload', () {
      test(
        'upload calls uploadProguardMapping with correct parameters',
        () async {
          when(
            mockApi.uploadProguardMapping(
              appId: anyNamed('appId'),
              token: anyNamed('token'),
              path: anyNamed('path'),
              version: anyNamed('version'),
              overwrite: anyNamed('overwrite'),
            ),
          ).thenAnswer((_) async => true);

          final parser = command.buildParser();
          final results = parser.parse([
            '--app-id=test-app-id',
            '--token=test-token',
            '--path=test.txt',
            '--version=1.0.0',
            '--overwrite',
          ]);

          proguard = Proguard(command: results, verbose: false, api: mockApi);

          final success = await proguard.upload();

          expect(success, true);
          verify(
            mockApi.uploadProguardMapping(
              appId: 'test-app-id',
              token: 'test-token',
              path: 'test.txt',
              version: '1.0.0',
              overwrite: true,
            ),
          ).called(1);
        },
      );

      test(
        'upload calls uploadProguardMapping without overwrite when flag not set',
        () async {
          when(
            mockApi.uploadProguardMapping(
              appId: anyNamed('appId'),
              token: anyNamed('token'),
              path: anyNamed('path'),
              version: anyNamed('version'),
              overwrite: anyNamed('overwrite'),
            ),
          ).thenAnswer((_) async => true);

          final parser = command.buildParser();
          final results = parser.parse([
            '--app-id=test-app-id',
            '--token=test-token',
            '--path=test.txt',
            '--version=1.0.0',
          ]);

          proguard = Proguard(command: results, verbose: false, api: mockApi);

          final success = await proguard.upload();

          expect(success, true);
          verify(
            mockApi.uploadProguardMapping(
              appId: 'test-app-id',
              token: 'test-token',
              path: 'test.txt',
              version: '1.0.0',
              overwrite: false,
            ),
          ).called(1);
        },
      );

      test('upload rejects a missing path', () async {
        final parser = command.buildParser();
        final results = parser.parse([
          '--app-id=test-app-id',
          '--token=test-token',
          '--version=1.0.0',
        ]);

        proguard = Proguard(command: results, verbose: false, api: mockApi);

        await expectLater(proguard.upload(), throwsA(isA<UsageException>()));
        verifyNever(
          mockApi.uploadProguardMapping(
            appId: anyNamed('appId'),
            token: anyNamed('token'),
            path: anyNamed('path'),
            version: anyNamed('version'),
            overwrite: anyNamed('overwrite'),
          ),
        );
      });

      test('upload rejects a missing version', () async {
        final parser = command.buildParser();
        final results = parser.parse([
          '--app-id=test-app-id',
          '--token=test-token',
          '--path=test.txt',
        ]);

        proguard = Proguard(command: results, verbose: false, api: mockApi);

        await expectLater(proguard.upload(), throwsA(isA<UsageException>()));
        verifyNever(
          mockApi.uploadProguardMapping(
            appId: anyNamed('appId'),
            token: anyNamed('token'),
            path: anyNamed('path'),
            version: anyNamed('version'),
            overwrite: anyNamed('overwrite'),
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
          '--path=test.txt',
          '--version=1.0.0',
        ]);

        proguard = Proguard(command: results, verbose: false, api: mockApi);

        await expectLater(proguard.upload(), throwsA(isA<UsageException>()));
        verifyNever(
          mockApi.uploadProguardMapping(
            appId: anyNamed('appId'),
            token: anyNamed('token'),
            path: anyNamed('path'),
            version: anyNamed('version'),
            overwrite: anyNamed('overwrite'),
          ),
        );
      });
    });
  });
}
