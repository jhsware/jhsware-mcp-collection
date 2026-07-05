import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' as io_client;

/// Base class for failures raised by [JsonHttpClient].
sealed class HttpClientException implements Exception {
  /// Creates an exception carrying [message].
  HttpClientException(this.message);

  /// A human-readable description of the failure.
  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// Authentication failed (e.g. a 401 that survived a re-auth retry).
class AuthFailure extends HttpClientException {
  /// Creates an [AuthFailure].
  AuthFailure(super.message);
}

/// The server returned a non-success status code.
class HttpFailure extends HttpClientException {
  /// Creates an [HttpFailure] for [statusCode] carrying the response [body].
  HttpFailure(this.statusCode, this.body, {String? message})
    : super(message ?? 'HTTP $statusCode');

  /// The HTTP status code.
  final int statusCode;

  /// The raw response body.
  final String body;
}

/// A network-level failure (connection refused, TLS handshake, etc.).
class ConnectionFailure extends HttpClientException {
  /// Creates a [ConnectionFailure].
  ConnectionFailure(super.message);
}

/// Supplies a bearer token, optionally forcing a refresh.
typedef TokenProvider = FutureOr<String> Function({bool forceRefresh});

/// A small JSON-over-HTTP client.
///
/// Provides JSON GET/POST/PUT/DELETE with bearer-token injection, a single
/// re-auth retry on HTTP 401, optional self-signed TLS, a request timeout and
/// consistent error mapping onto [HttpClientException]s.
class JsonHttpClient {
  /// Creates a client rooted at [baseUrl].
  ///
  /// [tokenProvider], when supplied, injects a bearer token and is re-invoked
  /// with `forceRefresh: true` once if a request returns 401. Set
  /// [insecureTls] to accept self-signed certificates (ignored when a
  /// [httpClient] is injected). [httpClient] is primarily for testing.
  JsonHttpClient({
    required String baseUrl,
    this.tokenProvider,
    this.timeout = const Duration(seconds: 30),
    bool insecureTls = false,
    http.Client? httpClient,
  }) : _baseUrl = baseUrl.endsWith('/')
           ? baseUrl.substring(0, baseUrl.length - 1)
           : baseUrl,
       _client = httpClient ?? _defaultClient(insecureTls),
       _ownsClient = httpClient == null;

  final String _baseUrl;

  /// Supplies the bearer token, if authentication is required.
  final TokenProvider? tokenProvider;

  /// The per-request timeout.
  final Duration timeout;

  final http.Client _client;
  final bool _ownsClient;

  static http.Client _defaultClient(bool insecureTls) {
    if (!insecureTls) return http.Client();
    final inner = HttpClient()
      ..badCertificateCallback = (cert, host, port) => true;
    return io_client.IOClient(inner);
  }

  /// Performs a JSON `GET` against [path].
  Future<Map<String, dynamic>> getJson(
    String path, {
    Map<String, String>? headers,
  }) => _send('GET', path, headers: headers);

  /// Performs a JSON `POST` against [path].
  Future<Map<String, dynamic>> postJson(
    String path, {
    Object? body,
    Map<String, String>? headers,
  }) => _send('POST', path, body: body, headers: headers);

  /// Performs a JSON `PUT` against [path].
  Future<Map<String, dynamic>> putJson(
    String path, {
    Object? body,
    Map<String, String>? headers,
  }) => _send('PUT', path, body: body, headers: headers);

  /// Performs a JSON `DELETE` against [path].
  Future<Map<String, dynamic>> deleteJson(
    String path, {
    Object? body,
    Map<String, String>? headers,
  }) => _send('DELETE', path, body: body, headers: headers);

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Object? body,
    Map<String, String>? headers,
    bool isRetry = false,
  }) async {
    final request = http.Request(method, _resolve(path));
    request.headers['accept'] = 'application/json';
    if (body != null) {
      request.headers['content-type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    if (headers != null) request.headers.addAll(headers);

    final provider = tokenProvider;
    if (provider != null) {
      final token = await provider(forceRefresh: isRetry);
      request.headers['authorization'] = 'Bearer $token';
    }

    // A single timeout window must cover the whole exchange: sending the
    // request AND reading the response body. Guarding only `_client.send`
    // leaves a stalled body stream able to hang forever.
    Future<http.Response> doSend() async {
      final streamed = await _client.send(request);
      return http.Response.fromStream(streamed);
    }

    http.Response response;
    try {
      response = await doSend().timeout(timeout);
    } on TimeoutException {
      throw ConnectionFailure(
        'request timed out after ${timeout.inSeconds}s',
      );
    } on TlsException catch (e) {
      // HandshakeException / CertificateException: typically a self-signed
      // device certificate rejected during the TLS handshake. Without this
      // clause the raw exception would escape the ConnectionFailure mapping.
      final os = e.osError;
      final detail = os == null ? e.message : '${e.message} (${os.message})';
      throw ConnectionFailure(
        'TLS handshake failed: $detail. If the device uses a self-signed '
        'certificate and you trust this host, retry with --insecure-tls '
        '(or the *_INSECURE_TLS environment fallback); otherwise install a '
        'trusted certificate on the device.',
      );
    } on SocketException catch (e) {
      throw ConnectionFailure(e.message);
    } on http.ClientException catch (e) {
      throw ConnectionFailure(e.message);
    }

    if (response.statusCode == 401 && provider != null && !isRetry) {
      return _send(method, path, body: body, headers: headers, isRetry: true);
    }
    if (response.statusCode == 401) {
      throw AuthFailure('Authentication failed (HTTP 401).');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpFailure(response.statusCode, response.body);
    }
    return _decode(response.body);
  }

  Uri _resolve(String path) {
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return Uri.parse(path);
    }
    final normalized = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$_baseUrl$normalized');
  }

  Map<String, dynamic> _decode(String body) {
    if (body.isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(body);
    if (decoded is Map<String, dynamic>) return decoded;
    return <String, dynamic>{'data': decoded};
  }

  /// Closes the underlying HTTP client if this instance created it.
  void close() {
    if (_ownsClient) _client.close();
  }
}
