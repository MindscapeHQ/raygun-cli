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

/// Bounds the connection, upload and wait for headers. The CLI closes the
/// transport in its finally block, including when a request times out.
Future<StreamedResponse> sendRaygunRequest(Client client, BaseRequest request) {
  final uploading = request is MultipartRequest && request.files.isNotEmpty;
  return client
      .send(request)
      .timeout(
        uploading ? _uploadTimeout : _httpTimeout,
        onTimeout: () =>
            throw TimeoutException('Request timed out waiting for Raygun'),
      );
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

/// Checks the nonempty text fields required to confirm a Raygun result.
void requireResponseFields(Object? result, List<String> fields) {
  if (result is! Map<String, dynamic>) {
    throw const FormatException('Expected a JSON object from Raygun');
  }
  for (final field in fields) {
    final value = result[field];
    if (value is! String || value.trim().isEmpty) {
      throw FormatException('Missing or invalid $field in Raygun response');
    }
  }
}

/// Decodes a Raygun response that must be a JSON object.
Map<String, dynamic> decodeResponseObject(String body) {
  final result = jsonDecode(body);
  if (result is! Map<String, dynamic>) {
    throw const FormatException('Expected a JSON object from Raygun');
  }
  return result;
}

class RaygunMultipartRequestBuilder {
  late final MultipartRequest _request;

  RaygunMultipartRequestBuilder(String url, String requestType) {
    _request = MultipartRequest(requestType, Uri.parse(url))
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

  MultipartRequest build() {
    return _request;
  }
}

class RaygunPostRequestBuilder {
  late final Request _request;

  RaygunPostRequestBuilder(String url) {
    _request = Request('POST', Uri.parse(url))..followRedirects = false;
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

  Request build() {
    return _request;
  }
}
