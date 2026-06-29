import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// A request captured by a [FakeHttpClient].
class RecordedRequest {
  /// Creates a recorded request.
  RecordedRequest(this.method, this.url, this.headers, this.body);

  /// The HTTP method (e.g. `GET`).
  final String method;

  /// The fully-resolved request URL.
  final Uri url;

  /// The request headers (lower-cased keys).
  final Map<String, String> headers;

  /// The request body, or an empty string if there was none.
  final String body;

  /// The `authorization` header, if present.
  String? get authorization => headers['authorization'];
}

/// A scripted HTTP response returned by a [FakeHttpClient].
class FakeResponse {
  /// Creates a response with [statusCode] and an optional [body]/[headers].
  FakeResponse(this.statusCode, {this.body = '', this.headers = const {}});

  /// Creates a `application/json` response by encoding [data].
  factory FakeResponse.json(int statusCode, {Object? data}) {
    return FakeResponse(
      statusCode,
      body: jsonEncode(data),
      headers: const {'content-type': 'application/json'},
    );
  }

  /// The HTTP status code.
  final int statusCode;

  /// The response body.
  final String body;

  /// The response headers.
  final Map<String, String> headers;
}

/// Computes a [FakeResponse] for a [RecordedRequest].
typedef FakeHandler = FutureOr<FakeResponse> Function(RecordedRequest request);

/// An in-memory [http.Client] for tests.
///
/// Use [FakeHttpClient.queue] to replay a fixed list of responses in order, or
/// [FakeHttpClient.handler] to compute each response from the request. Every
/// request is recorded in [requests] for assertions.
class FakeHttpClient extends http.BaseClient {
  /// Creates a client that delegates each request to [_handler].
  FakeHttpClient.handler(this._handler);

  /// Creates a client that returns [responses] in order, throwing once the
  /// queue is exhausted.
  factory FakeHttpClient.queue(List<FakeResponse> responses) {
    final queue = List<FakeResponse>.from(responses);
    return FakeHttpClient.handler((_) {
      if (queue.isEmpty) {
        throw StateError('FakeHttpClient response queue is exhausted');
      }
      return queue.removeAt(0);
    });
  }

  final FakeHandler _handler;

  /// Every request received, in order.
  final List<RecordedRequest> requests = <RecordedRequest>[];

  /// The number of requests received.
  int get requestCount => requests.length;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = request is http.Request ? request.body : '';
    final recorded = RecordedRequest(
      request.method,
      request.url,
      Map<String, String>.from(request.headers),
      body,
    );
    requests.add(recorded);
    final response = await _handler(recorded);
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(response.body)),
      response.statusCode,
      headers: response.headers,
      request: request,
    );
  }
}
