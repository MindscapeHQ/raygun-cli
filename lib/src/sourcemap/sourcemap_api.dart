import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:raygun_cli/src/core/command_input.dart';
import 'package:raygun_cli/src/core/raygun_api.dart';

class SourcemapApi {
  const SourcemapApi({required this.httpClient});

  /// Creates a new instance of [SourcemapApi] with the provided [httpClient].
  SourcemapApi.create() : httpClient = http.Client();

  final http.Client httpClient;

  /// Uploads a ZIP and JSON URL map, returning false for any partial failure.
  /// Throws [UsageException] for invalid local input, before sending a request.
  Future<bool> uploadBulkSourcemaps({
    required String appId,
    required String token,
    required String path,
    required String urlMapPath,
  }) async {
    requirePathSegment('app-id', appId);
    final Set<String> filenames;
    final http.MultipartRequest request;
    try {
      filenames = _bulkFilenames(path);
      final urlMap = _readBulkUrlMap(urlMapPath, filenames);
      request =
          RaygunMultipartRequestBuilder(
                'https://api.raygun.com/v3/applications/$appId/source-maps/bulk',
                'PUT',
              )
              .addBearerToken(token)
              .addField('urlmap', urlMap)
              .addFile('file', path)
              .build();
      if (request.contentLength > 100000000) {
        throw const FormatException('Multipart request exceeds 100 MB');
      }
    } catch (e) {
      if (e is FormatException ||
          e is ArchiveException ||
          e is FileSystemException) {
        throw UsageException(
          'Invalid bulk upload input: ${safeDiagnostic(e, token)}',
        );
      }
      rethrow;
    }

    try {
      print('Uploading ${filenames.length} files from: $path');
      final response = await sendRaygunRequest(httpClient, request);
      final body = await readResponseBody(response);
      if (response.statusCode != 200) {
        print('Error uploading files. Response code: ${response.statusCode}');
        print('Response: ${safeDiagnostic(body, token)}');
        return false;
      }

      final result = decodeResponseObject(body);
      if (result['sourceMaps'] is! List || result['failures'] is! List) {
        throw const FormatException('Invalid bulk upload response');
      }
      final uploaded = result['sourceMaps'] as List;
      final failures = result['failures'] as List;
      for (final entry in uploaded) {
        requireResponseFields(entry, const ['fileName']);
        final name = entry['fileName'] as String;
        if (!filenames.remove(p.posix.basename(name.replaceAll('\\', '/')))) {
          throw const FormatException(
            'Unexpected or duplicate bulk upload result',
          );
        }
      }
      if (failures.isEmpty && filenames.isNotEmpty) {
        throw const FormatException('Incomplete bulk upload response');
      }
      final failedFiles = <String>{};
      var hasUnnamedErrors = false;
      for (final failure in failures) {
        if (failure is! Map<String, dynamic> ||
            failure['reason'] is! String ||
            failure['fileName'] is! String?) {
          throw const FormatException('Invalid bulk upload response');
        }
        final name = failure['fileName'] as String?;
        if (name == null || name.trim().isEmpty) {
          hasUnnamedErrors = true;
        } else {
          // Raygun can report both the ZIP path and the URL map basename.
          failedFiles.add(p.posix.basename(name.replaceAll('\\', '/')));
        }
      }
      final label = hasUnnamedErrors ? 'failed (named files)' : 'failed';
      final errors = failures.length == failedFiles.length
          ? ''
          : '; errors: ${failures.length}';
      print(
        'Uploaded: ${uploaded.length}; $label: ${failedFiles.length}$errors',
      );
      for (final failure in failures) {
        final name = failure['fileName'] as String?;
        final file = name == null || name.trim().isEmpty
            ? '(unspecified file)'
            : name;
        print(safeDiagnostic('$file: ${failure['reason']}', token));
      }
      return failures.isEmpty;
    } catch (e) {
      print('Error uploading source maps in bulk: ${safeDiagnostic(e, token)}');
      return false;
    }
  }

  Set<String> _bulkFilenames(String path) {
    final file = requireInputFile(path);
    if (file.lengthSync() > 100000000) {
      throw const FormatException('ZIP exceeds the 100 MB request limit');
    }

    final input = InputFileStream(path);
    try {
      final directory = ZipDirectory();
      final filenames = <String>{};
      var entries = 0;
      var totalSize = 0;
      for (final header in directory.headers(input, verify: true)) {
        if (++entries > 1000) {
          throw const FormatException(
            'ZIP exceeds 1,000 entries (including folders)',
          );
        }
        final name = header.file!.filename.replaceAll('\\', '/');
        final creator = header.versionMadeBy >> 8;
        final hasUnixMode = creator == 3 || creator == 19; // Unix or macOS.
        final mode = header.externalFileAttributes >> 16;
        final isDirectory =
            name.endsWith('/') ||
            (creator == 0 && header.externalFileAttributes & 0x10 != 0) ||
            (hasUnixMode && mode & 0xf000 == 0x4000);
        if (header.uncompressedSize < 0 || header.uncompressedSize > 65000000) {
          throw FormatException('ZIP entry exceeds 65 MB: $name');
        }
        totalSize += header.uncompressedSize;
        if (totalSize > 128000000) {
          throw const FormatException('ZIP exceeds 128 MB uncompressed');
        }
        if (header.generalPurposeBitFlag & 1 != 0 ||
            (hasUnixMode && mode & 0xf000 == 0xa000)) {
          throw FormatException(
            'Encrypted entries and symbolic links are not supported: $name',
          );
        }
        if (isDirectory) continue;
        final filename = p.posix.basename(name);
        if (!filenames.add(filename)) {
          throw FormatException(
            'Duplicate ZIP filename (folders are ignored): $filename',
          );
        }
        if (!const [
          '.map',
          '.js',
          '.jsx',
          '.mjs',
          '.cjs',
          '.ts',
          '.tsx',
        ].contains(p.posix.extension(filename))) {
          throw FormatException('Unsupported source map/source file: $name');
        }
      }
      if (directory.filePosition < 0 || filenames.isEmpty) {
        throw const FormatException(
          'ZIP is invalid or contains no source maps/source files',
        );
      }
      return filenames;
    } on RangeError {
      throw const FormatException('ZIP contains invalid or truncated metadata');
    } finally {
      input.closeSync();
    }
  }

  String _readBulkUrlMap(String path, Set<String> filenames) {
    final file = requireInputFile(path);
    if (file.lengthSync() > 100000000) {
      throw const FormatException('URL map exceeds the 100 MB request limit');
    }
    final entries = jsonDecode(file.readAsStringSync());
    if (entries is! List || entries.isEmpty) {
      throw const FormatException('URL map must be a nonempty JSON array');
    }
    final mapped = <String>{};
    for (final entry in entries) {
      if (entry is! Map<String, dynamic> ||
          entry['filename'] is! String ||
          entry['url'] is! String) {
        throw const FormatException(
          'Each URL map entry needs filename and url strings',
        );
      }
      final filename = entry['filename'] as String;
      final url = parseSourcemapUri(entry['url'] as String);
      if (filename.trim().isEmpty ||
          filename.contains('/') ||
          filename.contains('\\')) {
        throw FormatException('URL map filename must be a basename: $filename');
      }
      if (url == null || !(url.isScheme('http') || url.isScheme('https'))) {
        throw FormatException(
          'URL map needs a full HTTP(S) URL for: $filename',
        );
      }
      if (!mapped.add(filename)) {
        throw FormatException('Duplicate URL map filename: $filename');
      }
      if (!filenames.contains(filename)) {
        throw FormatException('URL map filename not found in ZIP: $filename');
      }
    }
    final missing = filenames.difference(mapped);
    if (missing.isNotEmpty) {
      throw FormatException(
        'ZIP files missing from URL map: ${missing.join(', ')}',
      );
    }
    try {
      return jsonEncode(entries);
    } on JsonUnsupportedObjectError {
      throw const FormatException('URL map cannot be encoded as JSON');
    } on StackOverflowError {
      throw const FormatException('URL map nesting is too deep');
    }
  }

  /// Uploads a sourcemap file to Raygun.
  /// returns true if the upload was successful.
  Future<bool> uploadSourcemap({
    required String appId,
    required String token,
    required String path,
    required String uri,
  }) async {
    requirePathSegment('app-id', appId);
    print('Uploading: $path');

    final request = RaygunMultipartRequestBuilder(
      'https://api.raygun.com/v3/applications/$appId/source-maps',
      'PUT',
    ).addBearerToken(token).addField('uri', uri).addFile('file', path).build();

    try {
      final response = await sendRaygunRequest(httpClient, request);
      final responseBody = await readResponseBody(response);

      if (response.statusCode == 200) {
        requireResponseFields(jsonDecode(responseBody), const ['fileName']);
        print('File uploaded successfully!');
        return true;
      }

      print('Error uploading file. Response code: ${response.statusCode}');
      print('Response: ${safeDiagnostic(responseBody, token)}');
      return false;
    } catch (e) {
      print(
        'Exception while uploading sourcemap file: ${safeDiagnostic(e, token)}',
      );
      return false;
    }
  }
}
