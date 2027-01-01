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

    return sendSymbolUpload(
      httpClient,
      request,
      token: token,
      fileType: 'dSYM',
    );
  }
}
