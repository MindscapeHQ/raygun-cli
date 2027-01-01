import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart';
import 'package:path/path.dart' as p;
import 'package:raygun_cli/src/core/command_input.dart';

const _httpTimeout = Duration(
  seconds: int.fromEnvironment('raygun.httpTimeoutSeconds', defaultValue: 60),
);
const _uploadTimeout = Duration(
  seconds: int.fromEnvironment('raygun.httpTimeoutSeconds', defaultValue: 900),
);

/// Tracks progress as the transport consumes the body, without buffering it.
mixin RaygunRequest on BaseRequest implements Abortable {
  final _abort = Completer<void>();
  final _idle = Stopwatch();

  @override
  Future<void> get abortTrigger => _abort.future;

  @override
  ByteStream finalize() => ByteStream(
    super.finalize().takeWhile((chunk) {
      if (_abort.isCompleted) return false;
      if (chunk.isNotEmpty) _idle.reset();
      return true;
    }),
  );
}

class RaygunMultipartRequest = MultipartRequest with RaygunRequest;
class RaygunPostRequest = Request with RaygunRequest;

/// Abort only this request on inactivity. Bound the caller's wait even if a
/// custom client ignores the abort signal or is still opening the connection.
Future<StreamedResponse> sendRaygunRequest(
  Client client,
  RaygunRequest request,
) async {
  final limit = request is RaygunMultipartRequest && request.files.isNotEmpty
      ? _uploadTimeout
      : _httpTimeout;
  final timeout = Completer<StreamedResponse>();
  late Timer timer;
  void checkProgress() {
    final remaining = limit - request._idle.elapsed;
    if (remaining > Duration.zero) {
      timer = Timer(remaining, checkProgress);
      return;
    }
    timeout.completeError(
      TimeoutException('Request timed out waiting for Raygun'),
    );
    request._abort.complete();
  }

  request._idle.start();
  timer = Timer(limit, checkProgress);
  try {
    return await Future.any([client.send(request), timeout.future]);
  } finally {
    timer.cancel();
    request._idle.stop();
  }
}

/// Allows a slow response to keep streaming as long as data keeps arriving.
Future<String> readResponseBody(StreamedResponse response) => response.stream
    .timeout(
      _httpTimeout,
      onTimeout: (sink) {
        sink.addError(
          TimeoutException('Request timed out reading the response'),
        );
      },
    )
    .transform(utf8.decoder)
    .join();

/// Release the connection without buffering or decoding an unused body.
Future<void> discardResponseBody(StreamedResponse response) =>
    response.stream.timeout(_httpTimeout).drain<void>();

/// Omits request URLs, parser source excerpts and reflected credentials.
String safeDiagnostic(Object value, String token, {String? apiKey}) {
  final message = switch (value) {
    ClientException e => e.message,
    FormatException e => 'FormatException: ${e.message}',
    _ => value.toString(),
  };
  if (message.contains(token) || (apiKey != null && message.contains(apiKey))) {
    return '[redacted]';
  }
  return message;
}

/// Decode JSON escapes before redacting. For unknown bodies, keep only the
/// HTTP status already reported by the caller.
void printResponseError(String body, String token, {String? apiKey}) {
  try {
    final error = decodeResponseObject(body);
    final message = error['title'] ?? error['detail'];
    if (message is String) {
      print('Response: ${safeDiagnostic(message, token, apiKey: apiKey)}');
    }
  } on FormatException {
    return;
  }
}

// Dart's HTTP header error includes the entire field, including the token.
String _bearerHeader(String token) {
  if (token.isEmpty || token.codeUnits.any((c) => c < 0x21 || c > 0x7e)) {
    throw const UsageException('Invalid characters in bearer token');
  }
  return 'Bearer $token';
}

/// Rejects identifiers that would expose a token or change the URL target.
void requirePathSegment(String option, String value, String token) {
  rejectTokenInIdentifier(value, token);
  final invalid = option == 'api-key'
      ? RegExp(r'[^a-zA-Z0-9._~+=-]')
      : RegExp(r'[^a-zA-Z0-9._~-]');
  if (value.isEmpty ||
      value == '.' ||
      value == '..' ||
      invalid.hasMatch(value)) {
    throw UsageException('Invalid "--$option"');
  }
}

/// Checks required text fields and any application ID returned by Raygun.
Map<String, dynamic> requireResponseFields(
  Object? result,
  List<String> fields, {
  String? appId,
}) {
  if (result is! Map<String, dynamic>) {
    throw const FormatException('Expected a JSON object from Raygun');
  }
  for (final field in fields) {
    final value = result[field];
    if (value is! String || value.trim().isEmpty) {
      throw FormatException('Missing or invalid $field in Raygun response');
    }
  }
  if (appId != null &&
      result.containsKey('applicationIdentifier') &&
      result['applicationIdentifier'] != appId) {
    throw const FormatException('Raygun returned a different application');
  }
  return result;
}

/// Decodes a Raygun response that must be a JSON object.
Map<String, dynamic> decodeResponseObject(String body) {
  final result = jsonDecode(body);
  if (result is! Map<String, dynamic>) {
    throw const FormatException('Expected a JSON object from Raygun');
  }
  return result;
}

/// dSYM and Breakpad uploads can report a failure even on HTTP 200.
Future<bool> sendSymbolUpload(
  Client client,
  RaygunMultipartRequest request, {
  required String token,
  required String fileType,
}) async {
  int? status;
  try {
    final response = await sendRaygunRequest(client, request);
    status = response.statusCode;
    if (status == 413) {
      print('Error uploading $fileType file: 413 (request too large)');
      await discardResponseBody(response);
      return false;
    }
    final body = await readResponseBody(response);
    if (status != 200) {
      print('Error uploading $fileType file: $status');
      printResponseError(body, token);
      return false;
    }

    // The reviver sees every decoded key before a Map collapses duplicates.
    // Each completed object accounts for its unique keys, including nested ones.
    var unmatchedKeys = 0;
    final result = jsonDecode(
      body,
      reviver: (key, value) {
        if (key is String) unmatchedKeys++;
        if (value is Map) unmatchedKeys -= value.length;
        return value;
      },
    );
    if (result is! Map<String, dynamic> || unmatchedKeys != 0) {
      throw const FormatException(
        'Invalid or ambiguous symbol upload response',
      );
    }
    final message = result['Message'];
    if (message is! String ||
        !const {'Success', 'Failure', 'Error'}.contains(result['Status'])) {
      print('Raygun did not confirm the $fileType upload.');
      return false;
    }
    if (result['Status'] == 'Success') {
      print('Success uploading $fileType file: $status');
      return true;
    }

    print('Error uploading $fileType file: $status');
    print(safeDiagnostic(message, token));
    return false;
  } catch (e) {
    print(
      'Exception while uploading $fileType file: ${safeDiagnostic(e, token)}',
    );
    if (status == null && e is ClientException) {
      print(
        'Upload not confirmed. The request may be too large. '
        'Check the file size, credentials and network connection.',
      );
    }
    return false;
  }
}

class RaygunMultipartRequestBuilder {
  late final RaygunMultipartRequest _request;

  RaygunMultipartRequestBuilder(String url, String requestType) {
    _request = RaygunMultipartRequest(requestType, Uri.parse(url))
      ..followRedirects = false;
  }

  /// Builds a v3 symbol upload with the application ID in a single path segment.
  factory RaygunMultipartRequestBuilder.nativeSymbol({
    required String appId,
    required String token,
    required String type,
  }) {
    requirePathSegment('app-id', appId, token);
    return RaygunMultipartRequestBuilder(
      'https://api.raygun.com/v3/applications/$appId/symbols/$type',
      'POST',
    ).addBearerToken(token);
  }

  RaygunMultipartRequestBuilder addBearerToken(String token) {
    _request.headers['Authorization'] = _bearerHeader(token);
    return this;
  }

  RaygunMultipartRequestBuilder addFile(String field, String filePath) {
    final file = requireInputFile(filePath);
    _request.files.add(
      MultipartFile(
        field,
        file.openRead(),
        file.lengthSync(),
        filename: p.basename(filePath),
      ),
    );

    return this;
  }

  RaygunMultipartRequestBuilder addField(String field, String value) {
    _request.fields[field] = value;
    return this;
  }

  RaygunMultipartRequest build() {
    return _request;
  }
}

class RaygunPostRequestBuilder {
  late final RaygunPostRequest _request;

  RaygunPostRequestBuilder(String url) {
    _request = RaygunPostRequest('POST', Uri.parse(url))
      ..followRedirects = false;
  }

  RaygunPostRequestBuilder addBearerToken(String token) {
    _request.headers['Authorization'] = _bearerHeader(token);
    return this;
  }

  RaygunPostRequestBuilder addJsonBody(Map<String, dynamic> body) {
    _request.body = jsonEncode(body);
    _request.headers['Content-Type'] = 'application/json';
    return this;
  }

  RaygunPostRequest build() {
    return _request;
  }
}
