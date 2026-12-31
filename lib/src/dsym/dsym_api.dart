import 'package:http/http.dart' as http;
import 'package:raygun_cli/src/core/raygun_api.dart';

class DsymApi {
  const DsymApi(this.httpClient);

  final http.Client httpClient;

  DsymApi.create() : httpClient = http.Client();

  /// Uploads a dSYM zip file to Raygun.
  /// Returns true if the upload was successful.
  Future<bool> uploadDsym({
    required String appId,
    required String token,
    required String path,
  }) async {
    print('Uploading: $path');

    final request = RaygunMultipartRequestBuilder.nativeSymbol(
      appId: appId,
      token: token,
      type: 'dsym',
    ).addFile('DsymFile', path).build();

    try {
      final response = await sendRaygunRequest(httpClient, request);
      final responseBody = await readResponseBody(response);

      final result = response.statusCode == 200
          ? decodeResponseObject(responseBody)
          : null;
      if (result?['Status'] == 'Success' && result?['Message'] is String) {
        print('Success uploading dSYM file: ${response.statusCode}');
        return true;
      }

      print('Error uploading dSYM file: ${response.statusCode}');
      if (result == null) {
        printResponseError(responseBody, token);
      } else if (result['Status'] == 'Failure' && result['Message'] is String) {
        print(safeDiagnostic(result['Message'], token));
      }
      return false;
    } catch (e) {
      print('Exception while uploading dSYM file: ${safeDiagnostic(e, token)}');
      return false;
    }
  }
}
