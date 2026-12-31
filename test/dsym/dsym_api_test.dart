import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:raygun_cli/src/core/command_input.dart';
import 'package:raygun_cli/src/dsym/dsym_api.dart';
import 'package:test/test.dart';

import 'dsym_api_test.mocks.dart';

@GenerateMocks([http.Client])
void main() {
  group('DsymApi', () {
    late MockClient mockClient;
    late DsymApi dsymApi;

    setUp(() {
      mockClient = MockClient();
      dsymApi = DsymApi(mockClient);
    });

    group('uploadDsym', () {
      test('returns true when upload is successful (200)', () async {
        // Create a temporary test file
        final testFile = File('test_dsym.zip');
        testFile.writeAsStringSync('test dsym content');

        final response = http.StreamedResponse(
          Stream.value(
            utf8.encode('{"Status":"Success","Message":"dSYM files uploaded"}'),
          ),
          200,
        );

        when(mockClient.send(any)).thenAnswer((_) async => response);

        final result = await dsymApi.uploadDsym(
          appId: 'test-app-id',
          token: 'test-token',
          path: 'test_dsym.zip',
        );

        testFile.deleteSync();
        expect(result, true);
        final request =
            verify(mockClient.send(captureAny)).captured.single
                as http.MultipartRequest;
        expect(request.method, 'POST');
        expect(
          request.url.toString(),
          'https://api.raygun.com/v3/applications/test-app-id/symbols/dsym',
        );
        expect(request.headers['Authorization'], 'Bearer test-token');
        expect(request.files.single.field, 'DsymFile');
        expect(request.fields, isEmpty);
      });

      test('returns false when upload fails', () async {
        final testFile = File('test_dsym.zip');
        testFile.writeAsStringSync('test dsym content');

        final response = http.StreamedResponse(
          Stream.value(utf8.encode('Bad request')),
          400,
        );

        when(mockClient.send(any)).thenAnswer((_) async => response);

        final result = await dsymApi.uploadDsym(
          appId: 'test-app-id',
          token: 'test-token',
          path: 'test_dsym.zip',
        );

        expect(result, false);

        testFile.deleteSync();
      });

      test('rejects a missing input file', () async {
        await expectLater(
          dsymApi.uploadDsym(
            appId: 'test-app-id',
            token: 'test-token',
            path: 'nonexistent_file.zip',
          ),
          throwsA(isA<UsageException>()),
        );
        verifyNever(mockClient.send(any));
      });

      test('handles network exceptions and returns false', () async {
        final testFile = File('test_dsym.zip');
        testFile.writeAsStringSync('test dsym content');

        when(mockClient.send(any)).thenThrow(Exception('Network error'));

        final result = await dsymApi.uploadDsym(
          appId: 'test-app-id',
          token: 'test-token',
          path: 'test_dsym.zip',
        );

        expect(result, false);

        testFile.deleteSync();
      });

      test('returns false for 401 unauthorized', () async {
        final testFile = File('test_dsym.zip');
        testFile.writeAsStringSync('test dsym content');

        final response = http.StreamedResponse(
          Stream.value(utf8.encode('{"title":"Unauthorized","status":401}')),
          401,
        );

        when(mockClient.send(any)).thenAnswer((_) async => response);

        final result = await dsymApi.uploadDsym(
          appId: 'test-app-id',
          token: 'invalid-token',
          path: 'test_dsym.zip',
        );

        expect(result, false);

        testFile.deleteSync();
      });

      test('returns false for 500 internal server error', () async {
        final testFile = File('test_dsym.zip');
        testFile.writeAsStringSync('test dsym content');

        final response = http.StreamedResponse(
          Stream.value(utf8.encode('Internal server error')),
          500,
        );

        when(mockClient.send(any)).thenAnswer((_) async => response);

        final result = await dsymApi.uploadDsym(
          appId: 'test-app-id',
          token: 'test-token',
          path: 'test_dsym.zip',
        );

        expect(result, false);

        testFile.deleteSync();
      });
    });
  });
}
