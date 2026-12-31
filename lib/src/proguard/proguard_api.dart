import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:raygun_cli/src/core/raygun_api.dart';

class ProguardApi {
  const ProguardApi(this.httpClient);

  final http.Client httpClient;

  ProguardApi.create() : httpClient = http.Client();

  /// Uploads a Proguard/R8 mapping file to Raygun.
  /// Returns true if the upload was successful.
  Future<bool> uploadProguardMapping({
    required String appId,
    required String token,
    required String path,
    required String version,
    required bool overwrite,
  }) async {
    print('Uploading: $path');

    final builder = RaygunMultipartRequestBuilder.nativeSymbol(
      appId: appId,
      token: token,
      type: 'proguard',
    ).addFile('File', path).addField('Version', version);

    if (overwrite) {
      builder.addField('Overwrite', 'true');
    }

    final request = builder.build();

    try {
      final response = await sendRaygunRequest(httpClient, request);
      final responseBody = await readResponseBody(response);

      if (response.statusCode == 200) {
        try {
          if (jsonDecode(responseBody) != true) {
            print('Proguard/R8 upload was not confirmed by Raygun.');
            return false;
          }
        } on FormatException {
          print('Raygun returned invalid JSON for the Proguard/R8 upload.');
          return false;
        }
        print(
          'Success uploading Proguard/R8 mapping file: ${response.statusCode}',
        );
        print('Result: true');
        return true;
      }

      print('Error uploading Proguard/R8 mapping file: ${response.statusCode}');
      if (response.statusCode == 400 &&
          responseBody == 'File must have .txt extension') {
        print('Response: File must have .txt extension');
      } else if (response.statusCode == 400 &&
          responseBody.startsWith('File $version already exists.')) {
        print(
          safeDiagnostic(
            'File $version already exists. Use --overwrite to replace it.',
            token,
          ),
        );
      } else {
        printResponseError(responseBody, token);
      }
      return false;
    } catch (e) {
      print(
        'Exception while uploading Proguard/R8 mapping file: ${safeDiagnostic(e, token)}',
      );
      return false;
    }
  }
}
