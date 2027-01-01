import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:raygun_cli/src/core/raygun_api.dart';
import 'package:test/test.dart';

void main() {
  final enabled = Platform.environment['RAYGUN_LIVE_DEPLOYMENTS'] == '1';

  test(
    'record and remove live deployments by app ID and API key',
    () async {
      String credential(String name) {
        final value = Platform.environment[name];
        if (value == null || value.trim().isEmpty) fail('Missing $name');
        return value;
      }

      final client = http.Client();
      addTearDown(client.close);
      final cwd = Directory.systemTemp.createTempSync('raygun_deployments_');
      addTearDown(() => cwd.deleteSync(recursive: true));
      await checkDeployments(
        appId: credential('RAYGUN_LIVE_APP_ID'),
        apiKey: credential('RAYGUN_LIVE_API_KEY'),
        token: credential('RAYGUN_LIVE_TOKEN'),
        client: client,
        runCli: (version, environment) => Process.run(
          Platform.resolvedExecutable,
          [
            p.absolute('bin/raygun_cli.dart'),
            '-v',
            'deployments',
            '--version=$version',
          ],
          workingDirectory: cwd.path,
          includeParentEnvironment: false,
          environment: environment,
        ),
      );
    },
    skip: enabled
        ? false
        : 'Set RAYGUN_LIVE_DEPLOYMENTS=1 for a disposable app',
    timeout: const Timeout(Duration(minutes: 6)),
  );
}

/// Runs the same safety checks with real or offline HTTP and CLI transports.
Future<void> checkDeployments({
  required String appId,
  required String apiKey,
  required String token,
  required http.Client client,
  required Future<ProcessResult> Function(String, Map<String, String>) runCli,
}) async {
  requirePathSegment('app-id', appId, token);
  requirePathSegment('api-key', apiKey, token);
  final base = Uri.https(
    'api.raygun.com',
    '/v3/applications/$appId/deployments',
  );

  Future<http.Response> request(String method, Uri uri, int expected) async {
    final request = http.Request(method, uri)..followRedirects = false;
    request.headers['Authorization'] = 'Bearer $token';
    final http.Response response;
    try {
      response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      fail('$method failed before receiving a complete response');
    }
    expect(response.statusCode, expected, reason: method);
    return response;
  }

  Future<T> readJson<T>(Uri uri, String description) async {
    final response = await request('GET', uri, 200);
    try {
      final value = jsonDecode(utf8.decode(response.bodyBytes));
      if (value is T) return value;
    } on FormatException {
      // Decoder errors can contain credentials from the response body.
    }
    fail('Invalid response for $description');
  }

  // Verify both targets before the first write, not during cleanup.
  final application = await readJson<Map<String, dynamic>>(
    base.replace(pathSegments: ['v3', 'applications', 'api-key', apiKey]),
    'application lookup',
  );
  if (application['identifier'] != appId || application['apiKey'] != apiKey) {
    fail('The application lookup did not confirm the expected ID and API key.');
  }
  await readJson<List<dynamic>>(
    base.replace(queryParameters: {'count': '1'}),
    'deployment list',
  );
  for (final byId in [true, false]) {
    final route = byId ? 'app-id' : 'api-key';
    final version = 'cli-live-$route-${DateTime.now().microsecondsSinceEpoch}';
    print('Testing $route with version $version');
    final result = await runCli(version, {
      'RAYGUN_TOKEN': token,
      if (byId) 'RAYGUN_APP_ID': appId else 'RAYGUN_API_KEY': apiKey,
    });
    final output = '${result.stdout}\n${result.stderr}';
    // Never include captured CLI output or Raygun response bodies in failures.
    final match = RegExp(
      r'^Deployment identifier: ([a-zA-Z0-9._~-]+)\r?$',
      multiLine: true,
    ).firstMatch(output);
    if (match == null) {
      fail('No deployment ID for $version (exit ${result.exitCode})');
    }
    final id = match[1]!;
    requirePathSegment('deployment-id', id, token);
    final uri = base.replace(pathSegments: [...base.pathSegments, id]);
    final deployment = await readJson<Map<String, dynamic>>(uri, version);
    if (deployment['identifier'] != id ||
        deployment['applicationIdentifier'] != appId ||
        deployment['version'] != version) {
      fail('Cannot verify ownership of $version. Refusing to delete it.');
    }
    await request('DELETE', uri, 204);
    expect(result.exitCode, 0);
    expect(
      output.contains('Resolved $route from environment variable'),
      isTrue,
    );
    expect(output.contains(token) || output.contains(apiKey), isFalse);
  }
}
