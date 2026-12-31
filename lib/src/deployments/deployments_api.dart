import 'package:http/http.dart' as http;
import 'package:raygun_cli/src/core/raygun_api.dart';

class DeploymentsApi {
  const DeploymentsApi(this.httpClient);

  final http.Client httpClient;

  DeploymentsApi.create() : httpClient = http.Client();

  /// Creates a deployment in Raygun.
  /// Returns true if the deployment was created successfully.
  Future<bool> createDeployment({
    required String token,
    required String apiKey,
    required String version,
    String? ownerName,
    String? emailAddress,
    String? comment,
    String? scmIdentifier,
    String? scmType,
  }) async {
    requirePathSegment('api-key', apiKey, token);
    final url =
        'https://api.raygun.com/v3/applications/api-key/$apiKey/deployments';

    final payload = {
      'version': version,
      'ownerName': ?ownerName,
      'emailAddress': ?emailAddress,
      'comment': ?comment,
      'scmIdentifier': ?scmIdentifier,
      'scmType': ?scmType,
      'deployedAt': DateTime.now().toUtc().toIso8601String(),
    };

    final request = RaygunPostRequestBuilder(
      url,
    ).addBearerToken(token).addJsonBody(payload).build();

    try {
      final response = await sendRaygunRequest(httpClient, request);
      final responseBody = await readResponseBody(response);

      if (response.statusCode == 200 || response.statusCode == 201) {
        final deployment = decodeResponseObject(responseBody);
        requireResponseFields(deployment, const [
          'identifier',
          'applicationIdentifier',
          'version',
        ]);
        if (deployment['version'] != version) {
          throw const FormatException(
            'Raygun confirmed a different deployment version',
          );
        }
        print('Success creating deployment: ${response.statusCode}');
        print(
          'Deployment identifier: ${safeDiagnostic(deployment['identifier'], token, apiKey: apiKey)}',
        );
        return true;
      }

      print('Error creating deployment: ${response.statusCode}');
      printResponseError(responseBody, token, apiKey: apiKey);
      return false;
    } catch (e) {
      print(
        'Exception while creating deployment: ${safeDiagnostic(e, token, apiKey: apiKey)}',
      );
      return false;
    }
  }
}
