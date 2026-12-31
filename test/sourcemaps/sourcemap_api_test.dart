import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:path/path.dart' as p;
import 'package:raygun_cli/src/core/command_input.dart';
import 'package:raygun_cli/src/sourcemap/sourcemap_api.dart';
import 'package:test/test.dart';

import 'sourcemap_api_test.mocks.dart';

@GenerateMocks([http.Client])
void main() {
  group('SourcemapApi', () {
    late MockClient mockClient;
    late SourcemapApi sourcemapApi;
    late Directory fixtureDirectory;
    late File testFile;

    setUp(() {
      mockClient = MockClient();
      sourcemapApi = SourcemapApi(httpClient: mockClient);
      fixtureDirectory = Directory.systemTemp.createTempSync('sourcemap_api_');
      testFile = File(p.join(fixtureDirectory.path, 'test_sourcemap.js.map'));
      testFile.writeAsStringSync('{"version": 3, "sources": ["test.js"]}');
    });

    tearDown(() {
      fixtureDirectory.deleteSync(recursive: true);
    });

    group('uploadSourcemap', () {
      test('returns true when upload is successful (200)', () async {
        final response = http.StreamedResponse(
          Stream.value(utf8.encode('{"fileName":"test_sourcemap.js.map"}')),
          200,
        );

        when(mockClient.send(any)).thenAnswer((_) async => response);

        final result = await sourcemapApi.uploadSourcemap(
          appId: 'test-app-id',
          token: 'test-token',
          path: testFile.path,
          uri: 'https://example.com/app.js',
        );

        expect(result, true);
        verify(mockClient.send(any)).called(1);
      });

      test('returns false when upload fails', () async {
        final response = http.StreamedResponse(
          Stream.value(utf8.encode('Bad request')),
          400,
        );

        when(mockClient.send(any)).thenAnswer((_) async => response);

        final result = await sourcemapApi.uploadSourcemap(
          appId: 'test-app-id',
          token: 'test-token',
          path: testFile.path,
          uri: 'https://example.com/app.js',
        );

        expect(result, false);
      });

      test('rejects a missing input file', () async {
        await expectLater(
          sourcemapApi.uploadSourcemap(
            appId: 'test-app-id',
            token: 'test-token',
            path: 'nonexistent_sourcemap.js.map',
            uri: 'https://example.com/app.js',
          ),
          throwsA(isA<UsageException>()),
        );
        verifyNever(mockClient.send(any));
      });
    });

    group('uploadBulkSourcemaps', () {
      late Directory directory;
      late File zip;
      late File urlMap;
      late List<String> output;

      void writeInputs(Map<String, List<int>> files, {int folders = 0}) {
        final archive = Archive();
        for (var i = 0; i < folders; i++) {
          archive.add(ArchiveFile.directory('folder$i/'));
        }
        for (final entry in files.entries) {
          archive.add(ArchiveFile.bytes(entry.key, entry.value));
        }
        zip.writeAsBytesSync(ZipEncoder().encodeBytes(archive));
        urlMap.writeAsStringSync(
          jsonEncode([
            for (final name in files.keys)
              {
                'filename': name.replaceAll('\\', '/').split('/').last,
                'url': 'https://example.com/assets/${name.split('/').last}',
              },
          ]),
        );
      }

      Future<bool> upload() => runZoned(
        () => sourcemapApi.uploadBulkSourcemaps(
          appId: 'test-app-id',
          token: 'test-token',
          path: zip.path,
          urlMapPath: urlMap.path,
        ),
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => output.add(line),
        ),
      );

      void respond(Object body, {int status = 200}) {
        when(mockClient.send(any)).thenAnswer(
          (_) async => http.StreamedResponse(
            Stream.value(utf8.encode(jsonEncode(body))),
            status,
          ),
        );
      }

      void confirmFiles(List<String> names) => respond({
        'sourceMaps': [
          for (final name in names) {'fileName': name},
        ],
        'failures': [],
      });

      Future<void> expectRejected(String message) async {
        await expectLater(
          upload(),
          throwsA(
            isA<UsageException>().having(
              (e) => e.message,
              'message',
              contains(message),
            ),
          ),
        );
        verifyNever(mockClient.send(any));
      }

      setUp(() {
        directory = Directory.systemTemp.createTempSync('sourcemap_bulk_');
        zip = File(p.join(directory.path, 'sources.zip'));
        urlMap = File(p.join(directory.path, 'urlmap.json'));
        output = [];
        writeInputs({
          'nested/app.js.map': utf8.encode('{"version":3}'),
          'other/app.js': utf8.encode('console.log("source");'),
        });
        confirmFiles(['app.js.map', 'app.js']);
      });

      tearDown(() => directory.deleteSync(recursive: true));

      test(
        'sends a streamed PUT with bearer auth, ZIP and JSON form field',
        () async {
          late http.MultipartRequest sent;
          late List<int> body;
          when(mockClient.send(any)).thenAnswer((invocation) async {
            sent =
                invocation.positionalArguments.single as http.MultipartRequest;
            body = await sent.finalize().toBytes();
            return http.StreamedResponse(
              Stream.value(
                utf8.encode(
                  '{"sourceMaps":[{"fileName":"app.js.map"},{"fileName":"app.js"}],"failures":[]}',
                ),
              ),
              200,
            );
          });
          expect(await upload(), isTrue);
          expect(sent.method, 'PUT');
          expect(
            sent.url.toString(),
            'https://api.raygun.com/v3/applications/test-app-id/source-maps/bulk',
          );
          expect(sent.headers['Authorization'], 'Bearer test-token');
          expect(
            sent.headers['content-type'],
            startsWith('multipart/form-data; boundary='),
          );
          expect(jsonDecode(sent.fields['urlmap']!), [
            {
              'filename': 'app.js.map',
              'url': 'https://example.com/assets/app.js.map',
            },
            {'filename': 'app.js', 'url': 'https://example.com/assets/app.js'},
          ]);
          expect(sent.files.single.field, 'file');
          expect(sent.files.single.filename, 'sources.zip');
          expect(body.length, sent.contentLength);
          expect(
            latin1.decode(body),
            contains(latin1.decode(zip.readAsBytesSync())),
          );
          expect(latin1.decode(body), contains('name="urlmap"'));
          expect(output, contains('Uploaded: 2; failed: 0'));
        },
      );

      test(
        'HTTP 200 partial failure returns false and reports all failures',
        () async {
          respond({
            'sourceMaps': [
              {'fileName': 'app.js.map'},
            ],
            'failures': [
              {'fileName': 'other/app.js', 'reason': 'Invalid source file'},
              {'fileName': null, 'reason': 'Missing URL'},
              {'reason': 'Unspecified entry'},
            ],
          });
          expect(await upload(), isFalse);
          expect(
            output,
            containsAll([
              'Uploaded: 1; failed (named files): 1; errors: 3',
              'other/app.js: Invalid source file',
              '(unspecified file): Missing URL',
              '(unspecified file): Unspecified entry',
            ]),
          );
        },
      );

      test('counts ZIP paths and URL map basenames as the same file', () async {
        respond({
          'sourceMaps': [],
          'failures': [
            {'fileName': 'other/app.js', 'reason': 'Missing URL'},
            {'fileName': 'app.js.map', 'reason': 'Missing URL'},
            {'fileName': 'app.js', 'reason': 'Duplicate URL'},
          ],
        });
        expect(await upload(), isFalse);
        expect(output, contains('Uploaded: 0; failed: 2; errors: 3'));
      });

      for (final status in [400, 401, 403, 404, 413, 422, 429, 500]) {
        test('HTTP $status is a failure', () async {
          respond({'detail': 'Upload rejected'}, status: status);
          expect(await upload(), isFalse);
          expect(output.join('\n'), contains('Response code: $status'));
          expect(output.join('\n'), contains('Upload rejected'));
        });
      }

      for (final body in [
        'not JSON',
        'null',
        '{}',
        '{"sourceMaps":[]}',
        '{"failures":[]}',
        '{"sourceMaps":[],"failures":null}',
        '{"sourceMaps":[1],"failures":[]}',
        '{"sourceMaps":[],"failures":[{}]}',
        '{"sourceMaps":[],"failures":[{"reason":1}]}',
      ]) {
        test('does not report success for malformed response $body', () async {
          when(mockClient.send(any)).thenAnswer(
            (_) async =>
                http.StreamedResponse(Stream.value(utf8.encode(body)), 200),
          );
          expect(await upload(), isFalse);
          expect(output.join('\n'), contains('Error uploading'));
        });
      }

      test('reports network errors', () async {
        when(
          mockClient.send(any),
        ).thenThrow(http.ClientException('Connection closed'));
        expect(await upload(), isFalse);
        expect(output.join('\n'), contains('Connection closed'));
      });

      test('rejects missing files', () async {
        urlMap.deleteSync();
        await expectRejected('File not found: ${urlMap.path}');
        zip.deleteSync();
        await expectRejected('File not found: ${zip.path}');
      });

      test('rejects non-ZIP data and empty ZIPs', () async {
        zip.writeAsStringSync('not a zip');
        await expectRejected('ZIP is invalid');
        writeInputs({});
        await expectRejected('contains no source maps/source files');
      });

      test('rejects a ZIP with a damaged local header', () async {
        final bytes = zip.readAsBytesSync()..[0] = 0;
        zip.writeAsBytesSync(bytes);
        await expectRejected('local header');
      });

      test('rejects duplicate basenames across ZIP folders', () async {
        writeInputs({
          'a/app.js': [1],
          'b/app.js': [2],
        });
        await expectRejected('Duplicate ZIP filename');
        writeInputs({
          'a\\app.js': [1],
          'b/app.js': [2],
        });
        await expectRejected('Duplicate ZIP filename');
      });

      test('rejects unsupported source files', () async {
        writeInputs({
          'notes.txt': [1],
        });
        await expectRejected('Unsupported source map/source file');
      });

      test('rejects encrypted files and symbolic links', () async {
        final encrypted = Archive()
          ..add(ArchiveFile.string('app.js', 'source'));
        zip.writeAsBytesSync(
          ZipEncoder(password: 'secret').encodeBytes(encrypted),
        );
        await expectRejected('Encrypted entries and symbolic links');
        final linked = Archive()
          ..add(ArchiveFile.symlink('app.js', 'other.js'));
        zip.writeAsBytesSync(ZipEncoder().encodeBytes(linked));
        await expectRejected('Encrypted entries and symbolic links');
      });

      for (final manifest in [
        'not JSON',
        '{}',
        '[]',
        '[null]',
        '[{"filename":"app.js"}]',
        '[{"filename":1,"url":"https://example.com/app.js"}]',
        '[{"filename":"app.js","url":1}]',
        '[{"filename":" ","url":"https://example.com/app.js"}]',
        '[{"filename":"nested/app.js","url":"https://example.com/app.js"}]',
        '[{"filename":"app.js","url":"/assets/app.js"}]',
        '[{"filename":"app.js","url":"ftp://example.com/app.js"}]',
        '[{"filename":"app.js","url":"https:///"}]',
      ]) {
        test('rejects invalid URL map $manifest', () async {
          urlMap.writeAsStringSync(manifest);
          await expectRejected('Invalid bulk upload input');
        });
      }

      test('rejects duplicate URL map filenames', () async {
        final entries = jsonDecode(urlMap.readAsStringSync()) as List;
        urlMap.writeAsStringSync(jsonEncode([...entries, entries.first]));
        await expectRejected('Duplicate URL map filename');
      });

      test(
        'requires a mapping for every file and a file for every mapping',
        () async {
          final entries = jsonDecode(urlMap.readAsStringSync()) as List;
          urlMap.writeAsStringSync(jsonEncode([entries.first]));
          await expectRejected('ZIP files missing from URL map: app.js');
          urlMap.writeAsStringSync(
            jsonEncode([
              ...entries,
              {
                'filename': 'missing.js',
                'url': 'https://example.com/missing.js',
              },
            ]),
          );
          await expectRejected('URL map filename not found in ZIP: missing.js');
        },
      );

      test(
        'allows 1,000 ZIP entries including folders, but not 1,001',
        () async {
          writeInputs({
            'app.js': [1],
          }, folders: 999);
          confirmFiles(['app.js']);
          expect(await upload(), isTrue);
          clearInteractions(mockClient);
          writeInputs({
            'app.js': [1],
          }, folders: 1000);
          await expectRejected('1,000 entries');
        },
      );

      test('allows a 65 MB file but rejects one byte more', () async {
        final bytes = Uint8List(65000001);
        writeInputs({'app.js': Uint8List.sublistView(bytes, 0, 65000000)});
        confirmFiles(['app.js']);
        expect(await upload(), isTrue);
        clearInteractions(mockClient);
        writeInputs({'app.js': bytes});
        await expectRejected('65 MB');
      });

      test('allows 128 MB uncompressed but rejects one byte more', () async {
        final bytes = Uint8List(64000000);
        writeInputs({'a.js': bytes, 'b.js': bytes});
        confirmFiles(['b.js', 'a.js']);
        expect(await upload(), isTrue);
        clearInteractions(mockClient);
        writeInputs({
          'a.js': bytes,
          'b.js': bytes,
          'c.js': [1],
        });
        await expectRejected('128 MB uncompressed');
      });

      test('100 MB request limit includes multipart overhead', () async {
        final original = zip.readAsBytesSync();
        final request =
            http.MultipartRequest('PUT', Uri.parse('https://example.com'))
              ..fields['urlmap'] = jsonEncode(
                jsonDecode(urlMap.readAsStringSync()),
              )
              ..files.add(
                http.MultipartFile(
                  'file',
                  const Stream.empty(),
                  0,
                  filename: 'sources.zip',
                ),
              );
        final maxZipSize = 100000000 - request.contentLength;
        final handle = zip.openSync(mode: FileMode.write);
        handle.writeFromSync(original);
        handle.truncateSync(maxZipSize);
        handle.closeSync();
        expect(await upload(), isTrue);
        clearInteractions(mockClient);
        final expanded = zip.openSync(mode: FileMode.append);
        expanded.writeByteSync(0);
        expanded.closeSync();
        await expectRejected('Multipart request exceeds 100 MB');
      });
    });
  });
}
