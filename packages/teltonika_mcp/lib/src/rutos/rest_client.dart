import 'package:mcp_core/mcp_core.dart';

/// A typed client over the RutOS REST API (firmware 7.x) for the TCR100.
///
/// Wraps mcp_core's [JsonHttpClient] + [TokenSession]: authenticates via
/// `POST /api/login`, caches the bearer token (~5 min expiry), refreshes ~30 s
/// before expiry and transparently re-authenticates once on a `401`. Functional
/// endpoints are reached under the `/api/<version>` prefix (default `v1`); the
/// login/logout endpoints live directly under `/api`.
///
/// Design reference: docs/teltonika-mcp-design.md §3. Many functional endpoint
/// paths are still **(verify)** against a live device; this client owns only
/// transport + auth, so callers pass the (verify) paths.
class RutosRestClient {
  /// Creates a client for [config].
  ///
  /// [httpClient] is primarily for tests; in production it is built from
  /// [config] (base URL + self-signed-TLS policy). The same client is used for
  /// both the login call and functional calls.
  RutosRestClient({required this.config, JsonHttpClient? httpClient})
      : _http = httpClient ??
            JsonHttpClient(
              baseUrl: config.baseUrl,
              timeout: const Duration(seconds: 30),
              insecureTls: config.insecureTls,
            ) {
    _session = TokenSession(_login, refreshWindow: const Duration(seconds: 30));
  }

  /// The connection settings (host, credentials, TLS, api-version).
  final ServerConfig config;

  final JsonHttpClient _http;
  late final TokenSession _session;

  /// The pinned API version segment (e.g. `v1`).
  String get apiVersion => config.apiVersion ?? 'v1';

  /// Candidate RutOS system-log endpoint, used by the `system-log` operation.
  ///
  /// TODO(verify): confirm the real path on a live TCR100. RutOS 7.x firmwares
  /// have been observed to expose the system log under `system/logs`
  /// (resolved here to `/api/<version>/system/logs`); other candidates are
  /// `/api/log` and `/api/system/system/logs`. The payload is parsed
  /// tolerantly by `LogEntry`/`LogPage`.
  static const String systemLogPath = 'system/logs';

  String _apiPath(String path) {
    final clean = path.startsWith('/') ? path.substring(1) : path;
    return '/api/$apiVersion/$clean';
  }

  /// Authenticates via `POST /api/login` and returns the token + its expiry.
  Future<AuthResult> _login() async {
    final Map<String, dynamic> response;
    try {
      response = await _http.postJson('/api/login', body: <String, String>{
        'username': config.username,
        'password': config.password,
      });
    } on HttpFailure catch (failure) {
      throw AuthFailure(
        'Login failed (HTTP ${failure.statusCode}). Check the username and '
        'password (TELTONIKA_USERNAME / TELTONIKA_PASSWORD) and whether the '
        'account is locked after repeated failures.',
      );
    }
    final data = response['data'];
    final token = (data is Map ? data['token'] : null) ?? response['token'];
    if (token is! String || token.isEmpty) {
      throw AuthFailure('The login response did not include a token.');
    }
    final expiresRaw =
        (data is Map ? data['expires'] : null) ?? response['expires'];
    final ttlSeconds = expiresRaw is num ? expiresRaw.toInt() : 300;
    return AuthResult.withTtl(token, Duration(seconds: ttlSeconds));
  }

  Future<Map<String, dynamic>> _authed(
    Future<Map<String, dynamic>> Function(Map<String, String> headers) call,
  ) async {
    final token = await _session.token();
    try {
      return await call(<String, String>{'authorization': 'Bearer $token'});
    } on AuthFailure {
      // The short-lived token likely expired between refresh and use; the
      // JsonHttpClient surfaced the 401 as an AuthFailure. Re-auth once.
      final fresh = await _session.token(forceRefresh: true);
      return await call(<String, String>{'authorization': 'Bearer $fresh'});
    }
  }

  /// `GET`s a functional endpoint under `/api/<version>`.
  Future<Map<String, dynamic>> getJson(String path) =>
      _authed((headers) => _http.getJson(_apiPath(path), headers: headers));

  /// `GET`s a functional endpoint under `/api/<version>` with optional query
  /// [params].
  ///
  /// Null or empty values are dropped and the remaining pairs are URL-encoded
  /// onto the path. Auth, the single re-auth retry and the `/api/<version>`
  /// prefix are all handled by [getJson].
  Future<Map<String, dynamic>> getJsonWithQuery(
    String path, {
    Map<String, String?> params = const {},
  }) {
    final query = <String>[];
    params.forEach((key, value) {
      if (value != null && value.isNotEmpty) {
        query.add('${Uri.encodeQueryComponent(key)}='
            '${Uri.encodeQueryComponent(value)}');
      }
    });
    final fullPath = query.isEmpty ? path : '$path?${query.join('&')}';
    return getJson(fullPath);
  }

  /// `POST`s to a functional endpoint under `/api/<version>`.
  Future<Map<String, dynamic>> postJson(String path, {Object? body}) => _authed(
        (headers) =>
            _http.postJson(_apiPath(path), body: body, headers: headers),
      );

  /// `PUT`s to a functional endpoint under `/api/<version>`.
  Future<Map<String, dynamic>> putJson(String path, {Object? body}) => _authed(
        (headers) =>
            _http.putJson(_apiPath(path), body: body, headers: headers),
      );

  /// `GET`s the full UCI configuration for a backup [section].
  ///
  /// Resolves to `GET /api/<version>/<section>/config`, reusing the same auth,
  /// single re-auth retry and `/api/<version>` prefix as [getJson]. Used by
  /// `save-state` to capture each section.
  ///
  /// TODO(verify): the `<section>/config` resources are not yet confirmed
  /// against a live TCR100 — see `backup/config_sections.dart` and design §3.
  Future<Map<String, dynamic>> getConfig(String section) =>
      getJson('$section/config');

  /// `PUT`s [body] as the full UCI configuration for a backup [section].
  ///
  /// Resolves to `PUT /api/<version>/<section>/config`, reusing the same auth
  /// and prefix as [putJson]. Used by `restore-state` to re-apply each section.
  ///
  /// TODO(verify): the `<section>/config` resources are not yet confirmed
  /// against a live TCR100 — see `backup/config_sections.dart` and design §3.
  Future<Map<String, dynamic>> putConfig(String section, Object body) =>
      putJson('$section/config', body: body);

  /// Whether a valid session token is currently cached.
  bool get isAuthenticated => _session.hasValidToken;

  /// Closes the underlying HTTP client.
  void close() => _http.close();
}
