import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';
import 'package:raygun_cli/src/dsym/dsym_api.dart';
import 'package:raygun_cli/src/dsym/dsym_command.dart';
import 'package:raygun_cli/src/symbols/symbols_api.dart';
import 'package:raygun_cli/src/symbols/symbols_command.dart';

import '../../bin/raygun_cli.dart' as cli;

/// Runs the real CLI with a controlled transport, never the live Raygun API.
Future<void> main(List<String> arguments) async {
  final scenario = Platform.environment['CLI_TEST_RESPONSE'] ?? 'success';
  if (scenario == 'reuse-symbols') {
    final client = _LocalClient(
      Uri.parse(Platform.environment['CLI_TEST_SERVER']!),
    );
    try {
      final command = SymbolsCommand(api: SymbolsApi(httpClient: client));
      final parser = command.buildParser();
      final first = await command.execute(
        parser.parse(arguments.skip(1)),
        false,
      );
      final second = await command.execute(
        parser.parse(['list', '--app-id=test-app', '--token=test-token']),
        false,
      );
      print('Symbols results: $first, $second');
    } finally {
      client.close();
    }
    return;
  }
  if (scenario == 'stalled-upload' || scenario == 'slow-upload') {
    final uri = Uri.parse(Platform.environment['CLI_TEST_SERVER']!);
    final client = _LocalClient(uri, scenario: scenario);
    try {
      final command = DsymCommand(api: DsymApi(client));
      final args = command.buildParser().parse(arguments.skip(1));
      final uploaded = await command.execute(args, false);
      print('Upload returned: $uploaded');
      // Keep the shared client alive until the underlying send settles.
      await client.finished.future;
      print('Shared client: ${await client.read(uri)}');
    } finally {
      client.close();
    }
    return;
  }
  await http.runWithClient(() => cli.main(arguments), () {
    final server = Platform.environment['CLI_TEST_SERVER'];
    if (server != null) return _LocalClient(Uri.parse(server));
    if (scenario == 'headers-only') {
      return MockClient.streaming((request, body) async {
        print('TEST REQUEST: ${request.method}');
        return http.StreamedResponse(const Stream.empty(), 413);
      });
    }
    if (scenario == 'stream-error' || scenario == 'stream-error-created') {
      return MockClient.streaming((request, body) async {
        await body.drain<void>();
        print('TEST REQUEST: ${request.method}');
        return http.StreamedResponse(
          Stream<List<int>>.multi((controller) {
            controller.add(utf8.encode('{"partial":'));
            controller.addError(
              http.ClientException('Simulated response stream failure'),
            );
            controller.close();
          }),
          scenario == 'stream-error-created' ? 201 : 200,
        );
      });
    }
    return MockClient((request) async {
      print('TEST REQUEST: ${request.method}');
      final body = Platform.environment['CLI_TEST_BODY'];
      if (body != null) return http.Response(body, 200);
      final token = Platform.environment['CLI_TEST_EXPECT_TOKEN'];
      final key = Platform.environment['CLI_TEST_EXPECT_KEY'];
      final appId = Platform.environment['CLI_TEST_EXPECT_APP_ID'];
      if (token != null &&
          request.headers['Authorization'] != 'Bearer $token') {
        throw StateError('Unexpected bearer token');
      }
      if (key != null || appId != null) {
        final target = appId ?? 'api-key/$key';
        if (request.url.toString() !=
            'https://api.raygun.com/v3/applications/$target/deployments') {
          throw StateError('Unexpected deployment target');
        }
      }
      switch (scenario) {
        case 'echo-error':
          return http.Response('Rejected test-token test-key', 401);
        case 'escaped-error':
          return http.Response(
            r'{"title":"test\u002dtoken","detail":"test\u002dkey"}',
            401,
          );
        case 'escaped-key':
          return http.Response(r'{"title":"test\u002dkey"}', 403);
        case 'unrecognized-error':
          return http.Response('private server context', 500);
        case 'dsym-missing-message':
          return http.Response('{"Status":"Success"}', 200);
        case 'dsym-invalid-message':
          return http.Response('{"Status":"Success","Message":42}', 200);
        case 'dsym-escaped-error':
          return http.Response(
            r'{"Status":"Failure","Message":"test\u002dtoken"}',
            200,
          );
        case 'echo-malformed':
          return http.Response('not JSON: test-token', 200);
        case 'echo-success':
          return http.Response(
            '{"Status":"Success","Message":"test-token"}',
            200,
          );
        case 'connection':
          throw http.ClientException(
            'Simulated connection failure',
            request.url,
          );
        case 'timeout':
          throw TimeoutException('Simulated timeout');
        case 'unexpected':
          throw RangeError('Simulated unexpected failure');
        case 'transport-format':
          throw const FormatException('Simulated transport decoding failure');
        case 'transport-json-unsupported':
          throw JsonUnsupportedObjectError(double.infinity);
        case 'transport-stack-overflow':
          throw StackOverflowError();
        case 'malformed':
          return http.Response('not JSON', 200);
        case 'proguard-false':
          return http.Response('false', 200);
        case 'proguard-text':
          return http.Response('Upload successful', 200);
        case 'proguard-string':
          return http.Response('"true"', 200);
        case 'login-page':
          return http.Response('<html>Sign in</html>', 200);
        case 'malformed-created':
          return http.Response('not JSON', 201);
        case 'missing-identifier':
          return http.Response(
            '{"version":"1.2.3","applicationIdentifier":"test-app"}',
            201,
          );
        case 'dsym-failure':
          return http.Response(
            '{"Status":"Failure","Message":"No dSYM file found"}',
            200,
          );
        case 'empty-bulk':
          return http.Response('{"sourceMaps":[],"failures":[]}', 200);
        case 'invalid-utf8':
          return http.Response.bytes([0xff], 200);
        case 'invalid-shape':
          return http.Response('true', 200);
        case 'symbols-populated':
          return http.Response(
            '[{"identifier":"symbol-123","applicationIdentifier":"test-app",'
            '"name":"app.android-arm64.symbols","version":"1.2.3"}]',
            200,
          );
        case 'duplicate-url':
          return http.Response(
            '{"sourceMaps":[{"fileName":"app.js.map"}],"failures":['
            '{"fileName":"app.js","reason":"urlmap contains duplicate url '
            'https://example.com/app.js. Mapping from app.js will be ignored."},'
            '{"fileName":"app.js","reason":"app.js does not have a url in the urlmap."}]}',
            200,
          );
        case 'partial':
          return http.Response(
            '{"sourceMaps":[{"fileName":"app.js.map"}],'
            '"failures":[{"fileName":"app.js","reason":"Invalid source file"}]}',
            200,
          );
      }
      if (request.url.path.endsWith('/symbols/proguard')) {
        switch (scenario) {
          case 'success':
            return http.Response('true', 200);
          case 'proguard-duplicate':
            return http.Response(
              'File 1.2.3 already exists. Please set overwrite=true if you really want to overwrite it.',
              400,
            );
          case 'proguard-extension':
            return http.Response('File must have .txt extension', 400);
        }
      }
      final status = int.tryParse(scenario);
      if (status == 401 && request.url.path.contains('/symbols/')) {
        return http.Response('{"title":"Unauthorized","status":401}', 401);
      }
      if (status != null) {
        return http.Response('Simulated rejection', status);
      }
      if (request.url.path.endsWith('/bulk')) {
        return http.Response(
          '{"sourceMaps":[{"fileName":"app.js.map"},{"fileName":"app.js"}],'
          '"failures":[]}',
          200,
        );
      }
      if (request.url.path.endsWith('/deployments')) {
        return http.Response(
          jsonEncode({
            'identifier': 'deployment-123',
            'version': jsonDecode(request.body)['version'],
            'applicationIdentifier': appId ?? 'test-app',
          }),
          201,
        );
      }
      if (request.method == 'DELETE') {
        return http.Response('', 204);
      }
      if (request.method == 'GET') {
        return http.Response('[]', 200);
      }
      if (request.url.toString() ==
          'https://api.raygun.com/v3/applications/test-app/symbols/breakpad') {
        return http.Response(
          '{"Status":"Success","Message":"Symbol file uploaded"}',
          200,
        );
      }
      if (arguments.contains('dsym') &&
          request.url.path.endsWith('/symbols/dsym')) {
        return http.Response(
          '{"Status":"Success","Message":"dSYM files uploaded"}',
          200,
        );
      }
      if (request.url.path.endsWith('/flutter-symbols')) {
        return http.Response('{"name":"app.symbols","version":"1.2.3"}', 200);
      }
      if (request.url.path.endsWith('/source-maps')) {
        final name = RegExp(
          r'filename="([^"]+)"',
        ).firstMatch(latin1.decode(request.bodyBytes))?.group(1);
        return http.Response(jsonEncode({'fileName': name}), 200);
      }
      throw StateError('Unexpected test request');
    });
  });
}

/// Forwards the real CLI's requests to a loopback server with persistent sockets.
class _LocalClient extends http.BaseClient {
  _LocalClient(this.uri, {this.scenario});

  final Uri uri;
  final String? scenario;
  final finished = Completer<void>();
  final IOClient client = IOClient(
    HttpClient()
      ..maxConnectionsPerHost = 1
      ..idleTimeout = const Duration(minutes: 1),
  );

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    try {
      final expectedUrl = Platform.environment['CLI_TEST_EXPECT_URL'];
      if (expectedUrl != null && request.url.toString() != expectedUrl) {
        throw StateError('Unexpected upload URL');
      }
      return await client.send(_ForwardedRequest(request, uri, scenario));
    } finally {
      if (!finished.isCompleted) finished.complete();
    }
  }

  @override
  void close() => client.close();
}

/// Change only the destination and the rate at which the transport reads.
class _ForwardedRequest extends http.BaseRequest with http.Abortable {
  _ForwardedRequest(this.source, Uri uri, this.scenario)
    : super(source.method, uri) {
    followRedirects = source.followRedirects;
    contentLength = source.contentLength;
  }

  final http.BaseRequest source;
  final String? scenario;

  @override
  Future<void>? get abortTrigger => switch (source) {
    http.Abortable(:final abortTrigger) => abortTrigger,
    _ => null,
  };

  @override
  http.ByteStream finalize() {
    final stream = source.finalize();
    headers.addAll(source.headers);
    super.finalize();
    if (scenario == null || method != 'POST') return stream;
    return http.ByteStream(_throttle(stream));
  }

  Stream<List<int>> _throttle(http.ByteStream stream) async* {
    var bytes = 0;
    var paused = false;
    await for (final chunk in stream) {
      yield chunk;
      bytes += chunk.length;
      if (bytes >= 65536) {
        bytes = 0;
        if (scenario == 'slow-upload') {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        } else if (!paused) {
          paused = true;
          await Future<void>.delayed(const Duration(milliseconds: 1500));
        }
      }
    }
  }
}
