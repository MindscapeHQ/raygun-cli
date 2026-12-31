import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:raygun_cli/src/core/command_input.dart';
import 'package:raygun_cli/src/proguard/proguard_api.dart';
import 'package:test/test.dart';

import 'proguard_api_test.mocks.dart';

@GenerateMocks([http.Client])
void main() {
  group('ProguardApi', () {
    late MockClient mockClient;
    late ProguardApi proguardApi;

    setUp(() {
      mockClient = MockClient();
      proguardApi = ProguardApi(mockClient);
    });

    group('uploadProguardMapping', () {
      test('returns true when upload is successful (200)', () async {
        // Create a temporary test file
        final testFile = File('test_mapping.txt');
        testFile.writeAsStringSync('test proguard mapping content');

        final response = http.StreamedResponse(
          Stream.value(utf8.encode('true')),
          200,
        );

        when(mockClient.send(any)).thenAnswer((_) async => response);

        final result = await proguardApi.uploadProguardMapping(
          appId: 'test-app-id',
          token: 'test-token',
          path: 'test_mapping.txt',
          version: '1.0.0',
          overwrite: false,
        );

        testFile.deleteSync();
        expect(result, true);
        final request =
            verify(mockClient.send(captureAny)).captured.single
                as http.MultipartRequest;
        expect(request.method, 'POST');
        expect(
          request.url.toString(),
          'https://api.raygun.com/v3/applications/test-app-id/symbols/proguard',
        );
        expect(request.headers['Authorization'], 'Bearer test-token');
        expect(request.files.single.field, 'File');
        expect(request.fields, {'Version': '1.0.0'});
      });

      test(
        'returns true when upload is successful with overwrite flag',
        () async {
          final testFile = File('test_mapping.txt');
          testFile.writeAsStringSync('test proguard mapping content');

          final response = http.StreamedResponse(
            Stream.value(utf8.encode('true')),
            200,
          );

          when(mockClient.send(any)).thenAnswer((_) async => response);

          final result = await proguardApi.uploadProguardMapping(
            appId: 'test-app-id',
            token: 'test-token',
            path: 'test_mapping.txt',
            version: '1.0.0',
            overwrite: true,
          );

          expect(result, true);

          testFile.deleteSync();
        },
      );

      test('returns false when upload fails', () async {
        final testFile = File('test_mapping.txt');
        testFile.writeAsStringSync('test proguard mapping content');

        final response = http.StreamedResponse(
          Stream.value(utf8.encode('File must have .txt extension')),
          400,
        );

        when(mockClient.send(any)).thenAnswer((_) async => response);

        final result = await proguardApi.uploadProguardMapping(
          appId: 'test-app-id',
          token: 'test-token',
          path: 'test_mapping.txt',
          version: '1.0.0',
          overwrite: false,
        );

        expect(result, false);

        testFile.deleteSync();
      });

      test('rejects a missing input file', () async {
        await expectLater(
          proguardApi.uploadProguardMapping(
            appId: 'test-app-id',
            token: 'test-token',
            path: 'nonexistent_file.txt',
            version: '1.0.0',
            overwrite: false,
          ),
          throwsA(isA<UsageException>()),
        );
        verifyNever(mockClient.send(any));
      });

      test('handles network exceptions and returns false', () async {
        final testFile = File('test_mapping.txt');
        testFile.writeAsStringSync('test proguard mapping content');

        when(mockClient.send(any)).thenThrow(Exception('Network error'));

        final result = await proguardApi.uploadProguardMapping(
          appId: 'test-app-id',
          token: 'test-token',
          path: 'test_mapping.txt',
          version: '1.0.0',
          overwrite: false,
        );

        expect(result, false);

        testFile.deleteSync();
      });

      test('returns false for 401 unauthorized', () async {
        final testFile = File('test_mapping.txt');
        testFile.writeAsStringSync('test proguard mapping content');

        final response = http.StreamedResponse(
          Stream.value(utf8.encode('{"title":"Unauthorized","status":401}')),
          401,
        );

        when(mockClient.send(any)).thenAnswer((_) async => response);

        final result = await proguardApi.uploadProguardMapping(
          appId: 'test-app-id',
          token: 'invalid-token',
          path: 'test_mapping.txt',
          version: '1.0.0',
          overwrite: false,
        );

        expect(result, false);

        testFile.deleteSync();
      });

      test('returns false for 500 internal server error', () async {
        final testFile = File('test_mapping.txt');
        testFile.writeAsStringSync('test proguard mapping content');

        final response = http.StreamedResponse(
          Stream.value(utf8.encode('Internal server error')),
          500,
        );

        when(mockClient.send(any)).thenAnswer((_) async => response);

        final result = await proguardApi.uploadProguardMapping(
          appId: 'test-app-id',
          token: 'test-token',
          path: 'test_mapping.txt',
          version: '1.0.0',
          overwrite: false,
        );

        expect(result, false);

        testFile.deleteSync();
      });
    });
  });
}
