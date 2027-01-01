import 'package:http/http.dart' as http;
import 'package:raygun_cli/src/core/command_input.dart';
import 'package:raygun_cli/src/core/raygun_api.dart';

/// Reject credentials before logging or publishing deployment metadata.
void validateDeploymentMetadata(
  Iterable<String?> fields,
  Iterable<String?> credentials,
) {
  for (final credential in credentials) {
    final secret = credential?.trim();
    if (secret == null || secret.isEmpty) continue;
    if (fields.any((field) => field?.contains(secret) ?? false)) {
      throw const UsageException(
        'Deployment metadata contains a Raygun token or API key',
      );
    }
  }
}

class DeploymentsApi {
  const DeploymentsApi(this.httpClient);

  final http.Client httpClient;

  DeploymentsApi.create() : httpClient = http.Client();

  /// Creates a deployment using exactly one of [appId] and [apiKey].
  /// Returns true if the deployment was created successfully.
  Future<bool> createDeployment({
    required String token,
    required String version,
    String? appId,
    String? apiKey,
    String? ownerName,
    String? emailAddress,
    String? comment,
    String? scmIdentifier,
    String? scmType,
  }) async {
    final String target;
    if (appId != null && apiKey == null) {
      requirePathSegment('app-id', appId, token);
      target = appId;
    } else if (apiKey != null && appId == null) {
      requirePathSegment('api-key', apiKey, token);
      target = 'api-key/$apiKey';
    } else {
      throw const UsageException(
        'Provide exactly one of --app-id or --api-key',
      );
    }
    final url = 'https://api.raygun.com/v3/applications/$target/deployments';

    final payload = {
      'version': version,
      'ownerName': ?ownerName,
      'emailAddress': ?emailAddress,
      'comment': ?comment,
      'scmIdentifier': ?scmIdentifier,
      'scmType': ?scmType,
    };
    validateDeploymentMetadata(payload.values, [token, apiKey]);
    payload['deployedAt'] = DateTime.now().toUtc().toIso8601String();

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
        ], appId: appId);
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
