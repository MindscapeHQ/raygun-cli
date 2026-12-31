import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:raygun_cli/src/core/raygun_api.dart';

class SymbolsApi {
  const SymbolsApi({required this.httpClient});

  /// Creates a new instance of [SymbolsApi] with the provided [httpClient].
  SymbolsApi.create() : httpClient = http.Client();

  final http.Client httpClient;

  /// Uploads a Flutter symbols file to Raygun.
  Future<bool> uploadSymbols({
    required String appId,
    required String token,
    required String path,
    required String version,
  }) async {
    requirePathSegment('app-id', appId, token);
    final request =
        RaygunMultipartRequestBuilder(
              'https://api.raygun.com/v3/applications/$appId/flutter-symbols',
              'PUT',
            )
            .addBearerToken(token)
            .addField('version', version)
            .addFile('file', path)
            .build();

    try {
      final response = await sendRaygunRequest(httpClient, request);
      final responseBody = await readResponseBody(response);
      if (response.statusCode == 200 || response.statusCode == 201) {
        // Legacy 201 responses can omit the body. The v3 200 response is JSON.
        if (response.statusCode == 200 || responseBody.isNotEmpty) {
          final symbol = requireResponseFields(jsonDecode(responseBody), const [
            'name',
            'version',
          ], appId: appId);
          if (symbol['name'] != p.basename(path) ||
              symbol['version'] != version) {
            throw const FormatException(
              'Raygun confirmed a different symbols file or version',
            );
          }
        }
        print('Symbols file uploaded successfully: ${response.statusCode}');
        return true;
      }

      print('Error uploading symbols file: ${response.statusCode}');
      printResponseError(responseBody, token);
      return false;
    } catch (e) {
      print(
        'Exception while uploading symbols file: ${safeDiagnostic(e, token)}',
      );
      return false;
    }
  }

  /// Lists all Flutter symbols files in Raygun for the given application.
  Future<bool> listSymbols({
    required String appId,
    required String token,
  }) async {
    requirePathSegment('app-id', appId, token);
    final request = RaygunMultipartRequestBuilder(
      'https://api.raygun.com/v3/applications/$appId/flutter-symbols',
      'GET',
    ).addBearerToken(token).build();

    try {
      final response = await sendRaygunRequest(httpClient, request);
      if (response.statusCode == 200) {
        final string = await readResponseBody(response);
        final listItems = jsonDecode(string) as List<dynamic>;
        for (final item in listItems) {
          requireResponseFields(item, const [
            'name',
            'identifier',
            'version',
          ], appId: appId);
        }
        print('');
        print('List of symbols:');
        print('');
        for (final item in listItems) {
          print(safeDiagnostic('Symbols File: ${item['name']}', token));
          print(safeDiagnostic('Identifier: ${item['identifier']}', token));
          print(safeDiagnostic('App Version: ${item['version']}', token));
          print('');
        }
        return true;
      } else {
        print('Error getting list. Response code: ${response.statusCode}');
        await discardResponseBody(response);
        return false;
      }
    } catch (e) {
      print('Error getting list: ${safeDiagnostic(e, token)}');
      return false;
    }
  }

  /// Deletes a Flutter symbols file in Raygun.
  Future<bool> deleteSymbols({
    required String appId,
    required String token,
    required String id,
  }) async {
    requirePathSegment('app-id', appId, token);
    requirePathSegment('id', id, token);
    final request = RaygunMultipartRequestBuilder(
      'https://api.raygun.com/v3/applications/$appId/flutter-symbols/$id',
      'DELETE',
    ).addBearerToken(token).build();

    try {
      final response = await sendRaygunRequest(httpClient, request);
      await discardResponseBody(response);
      if (response.statusCode == 204) {
        print('Deleted: $id');
        return true;
      } else {
        print('Error deleting $id. Response code: ${response.statusCode}');
        return false;
      }
    } catch (e) {
      print('Error deleting symbols: ${safeDiagnostic(e, token)}');
      return false;
    }
  }
}
