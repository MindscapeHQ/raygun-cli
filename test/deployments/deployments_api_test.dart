import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:raygun_cli/src/core/command_input.dart';
import 'package:raygun_cli/src/deployments/deployments_api.dart';
import 'package:test/test.dart';

import 'deployments_api_test.mocks.dart';

@GenerateMocks([http.Client])
void main() {
  group('DeploymentsApi', () {
    late MockClient mockClient;
    late DeploymentsApi deploymentsApi;

    setUp(() {
      mockClient = MockClient();
      deploymentsApi = DeploymentsApi(mockClient);
    });

    group('createDeployment', () {
      const deployment = {
        'identifier': 'test-deployment-id',
        'applicationIdentifier': 'test-app-id',
        'version': '1.0.0',
      };

      for (final (appId, apiKey) in [(null, null), ('app', 'key')]) {
        test('requires one target (appId: $appId, apiKey: $apiKey)', () async {
          await expectLater(
            deploymentsApi.createDeployment(
              token: 'test-token',
              appId: appId,
              apiKey: apiKey,
              version: '1.0.0',
            ),
            throwsA(isA<UsageException>()),
          );
          verifyZeroInteractions(mockClient);
        });
      }

      for (final secret in ['test-token', 'test-api-key']) {
        test('rejects $secret in metadata before sending', () async {
          await expectLater(
            deploymentsApi.createDeployment(
              token: 'test-token',
              apiKey: 'test-api-key',
              version: '1.0.0',
              comment: 'Release $secret',
            ),
            throwsA(isA<UsageException>()),
          );
          verifyZeroInteractions(mockClient);
        });
      }

      test(
        'returns true when deployment creation is successful (201)',
        () async {
          final responseBody = jsonEncode(deployment);
          final response = http.StreamedResponse(
            Stream.value(utf8.encode(responseBody)),
            201,
          );

          when(mockClient.send(any)).thenAnswer((_) async => response);

          final result = await deploymentsApi.createDeployment(
            token: 'test-token',
            apiKey: 'test-api-key',
            version: '1.0.0',
          );

          expect(result, true);
          verify(mockClient.send(any)).called(1);
        },
      );

      test('sends deployment metadata unchanged on the app ID route', () async {
        final responseBody = jsonEncode(deployment);
        final response = http.StreamedResponse(
          Stream.value(utf8.encode(responseBody)),
          200,
        );

        when(mockClient.send(any)).thenAnswer((_) async => response);

        final result = await deploymentsApi.createDeployment(
          token: 'test-token',
          appId: 'test-app-id',
          version: '1.0.0',
          ownerName: 'John Doe',
          emailAddress: 'john@example.com',
          comment: 'Test deployment',
          scmIdentifier: 'abc123',
          scmType: 'GitHub',
        );

        expect(result, true);
        final request =
            verify(mockClient.send(captureAny)).captured.single as http.Request;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(
          DateTime.parse(body.remove('deployedAt') as String).isUtc,
          isTrue,
        );
        expect(body, {
          'version': '1.0.0',
          'ownerName': 'John Doe',
          'emailAddress': 'john@example.com',
          'comment': 'Test deployment',
          'scmIdentifier': 'abc123',
          'scmType': 'GitHub',
        });
      });

      for (final (field, value) in [
        ('identifier', '  '),
        ('applicationIdentifier', null),
        ('version', 1),
      ]) {
        test('rejects an invalid $field in a created deployment', () async {
          final body = jsonEncode({...deployment, field: value});
          when(mockClient.send(any)).thenAnswer(
            (_) async =>
                http.StreamedResponse(Stream.value(utf8.encode(body)), 201),
          );
          expect(
            await deploymentsApi.createDeployment(
              token: 'test-token',
              apiKey: 'test-api-key',
              version: '1.0.0',
            ),
            isFalse,
          );
        });
      }

      test('returns false when deployment creation fails (400)', () async {
        final response = http.StreamedResponse(
          Stream.value(utf8.encode('Bad request')),
          400,
        );

        when(mockClient.send(any)).thenAnswer((_) async => response);

        final result = await deploymentsApi.createDeployment(
          token: 'test-token',
          apiKey: 'test-api-key',
          version: '1.0.0',
        );

        expect(result, false);
        verify(mockClient.send(any)).called(1);
      });

      test('handles network exceptions and returns false', () async {
        when(mockClient.send(any)).thenThrow(Exception('Network error'));

        final result = await deploymentsApi.createDeployment(
          token: 'test-token',
          apiKey: 'test-api-key',
          version: '1.0.0',
        );

        expect(result, false);
        verify(mockClient.send(any)).called(1);
      });

      test('handles JSON decode error and returns false', () async {
        final response = http.StreamedResponse(
          Stream.value(utf8.encode('invalid json')),
          200,
        );

        when(mockClient.send(any)).thenAnswer((_) async => response);

        final result = await deploymentsApi.createDeployment(
          token: 'test-token',
          apiKey: 'test-api-key',
          version: '1.0.0',
        );

        expect(result, false);
        verify(mockClient.send(any)).called(1);
      });
    });
  });
}
