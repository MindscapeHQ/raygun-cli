import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:raygun_cli/src/core/command_input.dart';
import 'package:raygun_cli/src/core/raygun_api.dart';

/// Uploads Breakpad and PDB symbols to the Raygun v3 API.
class BreakpadApi {
  const BreakpadApi(this.httpClient);

  final http.Client httpClient;

  BreakpadApi.create() : httpClient = http.Client();

  /// Validates the entire multipart request without sending or reading its body.
  static RaygunMultipartRequest buildRequest({
    required String appId,
    required String token,
    required String path,
  }) {
    rejectCredentials('--path', [path], [token]);
    final extension = p.extension(path).toLowerCase();
    if (extension != '.sym' && extension != '.pdb') {
      throw const UsageException('Provide a .sym or .pdb file with --path.');
    }

    final request = RaygunMultipartRequestBuilder.nativeSymbol(
      appId: appId,
      token: token,
      type: 'breakpad',
    ).addFile('SymbolFile', path).build();
    if (request.files.single.length == 0) {
      throw const UsageException('The symbol file is empty.');
    }
    if (request.contentLength > 2_001_000_000) {
      throw const UsageException(
        'The upload is too large. The entire request must fit within 2,001 MB.',
      );
    }
    return request;
  }

  /// Streams one symbol file. Raygun validates the contents.
  Future<bool> upload({
    required String appId,
    required String token,
    required String path,
  }) async {
    final request = buildRequest(appId: appId, token: token, path: path);
    return sendSymbolUpload(
      httpClient,
      request,
      token: token,
      fileType: p.extension(path).toLowerCase() == '.sym' ? 'Breakpad' : 'PDB',
    );
  }
}
